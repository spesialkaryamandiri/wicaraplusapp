const express = require('express');
const router = express.Router();
const config = require('../config');
const { snap, verifySignature } = require('../midtrans');

/**
 * POST /api/payment/create-transaction
 * Membuat sesi pembayaran baru via Midtrans Snap untuk langganan bulanan atau tahunan
 */
router.post('/create-transaction', async (req, res) => {
  try {
    const { userId, userEmail, userName, planType = 'monthly' } = req.body;

    if (!userId) {
      return res.status(400).json({
        success: false,
        message: 'userId wajib disertakan.',
      });
    }

    const selectedPlan = config.plans[planType] || config.plans.monthly;
    const orderId = `WICARA-${Date.now()}-${Math.floor(Math.random() * 1000)}`;
    const amount = selectedPlan.price;

    // Parameter transaksi Midtrans Snap
    const parameter = {
      transaction_details: {
        order_id: orderId,
        gross_amount: amount,
      },
      item_details: [
        {
          id: selectedPlan.id,
          price: amount,
          quantity: 1,
          name: selectedPlan.name,
        },
      ],
      customer_details: {
        first_name: userName || 'Pengguna WICARA+',
        email: userEmail || 'user@wicaraplus.com',
        notes: userId, // Identitas user untuk verifikasi webhook
      },
      callbacks: {
        finish: config.frontendWebUrl,
      },
    };

    // Panggil Midtrans Snap API
    const transaction = await snap.createTransaction(parameter);

    // Simpan order sementara ke Firestore
    const orderData = {
      orderId,
      userId,
      userEmail: userEmail || null,
      userName: userName || null,
      planType: planType === 'annual' ? 'annual' : 'monthly',
      durationDays: selectedPlan.durationDays,
      amount,
      status: 'PENDING',
      snapToken: transaction.token,
      redirectUrl: transaction.redirect_url,
      createdAt: config.admin.firestore.FieldValue.serverTimestamp(),
    };

    await config.db.collection('orders').doc(orderId).set(orderData);

    return res.status(200).json({
      success: true,
      message: 'Transaksi berhasil dibuat',
      orderId,
      planType: orderData.planType,
      amount,
      snapToken: transaction.token,
      redirectUrl: transaction.redirect_url,
    });
  } catch (error) {
    console.error('Error create-transaction:', error);
    return res.status(500).json({
      success: false,
      message: error.message || 'Gagal membuat transaksi Midtrans.',
    });
  }
});

/**
 * POST /api/payment/webhook
 * Menerima notifikasi HTTP POST otomatis dari Midtrans saat status pembayaran berubah
 */
router.post('/webhook', async (req, res) => {
  try {
    const notification = req.body;
    const {
      order_id: orderId,
      status_code: statusCode,
      gross_amount: grossAmount,
      signature_key: incomingSignature,
      transaction_status: transactionStatus,
      fraud_status: fraudStatus,
    } = notification;

    console.log(`📩 Menerima Webhook Midtrans untuk Order: ${orderId}, Status: ${transactionStatus}`);

    // 1. Verifikasi keamanan Signature Midtrans
    const isValidSignature = verifySignature(orderId, statusCode, grossAmount, incomingSignature);
    if (!isValidSignature) {
      console.warn(`🚨 Signature key tidak valid untuk order ${orderId}! Permintaan ditolak.`);
      return res.status(403).json({ success: false, message: 'Invalid signature key' });
    }

    // 2. Ambil data order dari Firestore
    const orderRef = config.db.collection('orders').doc(orderId);
    const orderDoc = await orderRef.get();

    let userId = null;
    if (orderDoc.exists) {
      userId = orderDoc.data().userId;
    } else if (notification.customer_details && notification.customer_details.notes) {
      userId = notification.customer_details.notes;
    }

    // 3. Tentukan apakah pembayaran berhasil
    const isPaid =
      transactionStatus === 'settlement' ||
      (transactionStatus === 'capture' && fraudStatus === 'accept');

    const isFailed =
      transactionStatus === 'cancel' ||
      transactionStatus === 'deny' ||
      transactionStatus === 'expire';

    if (isPaid) {
      console.log(`✅ Pembayaran Order ${orderId} LUNAS untuk User ${userId}!`);

      // Update Order
      await orderRef.set(
        {
          status: 'PAID',
          paymentType: notification.payment_type || 'midtrans',
          paidAt: config.admin.firestore.FieldValue.serverTimestamp(),
          rawNotification: notification,
        },
        { merge: true }
      );

      // Update User di Firestore -> Akses Premium Aktif sesuai paket (30 hari / 365 hari)
      if (userId) {
        const orderInfo = orderDoc.exists ? orderDoc.data() : null;
        const planType = orderInfo?.planType || (grossAmount >= 1000000 ? 'annual' : 'monthly');
        const durationDays = orderInfo?.durationDays || (planType === 'annual' ? 365 : 30);
        const selectedPlan = config.plans[planType] || config.plans.monthly;

        const now = new Date();
        const expiryDate = new Date();
        expiryDate.setDate(now.getDate() + durationDays);

        await config.db.collection('users').doc(userId).set(
          {
            isPremium: true,
            subscriptionType: `midtrans_${planType}`,
            subscriptionPlan: planType,
            subscriptionDurationDays: durationDays,
            subscriptionPrice: orderInfo?.amount || selectedPlan.price,
            subscriptionStartDate: config.admin.firestore.Timestamp.fromDate(now),
            subscriptionExpiry: config.admin.firestore.Timestamp.fromDate(expiryDate),
            lastPaymentOrderId: orderId,
            updatedAt: config.admin.firestore.FieldValue.serverTimestamp(),
          },
          { merge: true }
        );
        console.log(`🎉 Status user ${userId} telah di-upgrade ke Premium (${planType.toUpperCase()} - ${durationDays} hari) sampai ${expiryDate.toISOString()}`);
      }
    } else if (isFailed) {
      console.log(`❌ Order ${orderId} GAGAL/KEDALUWARSA: ${transactionStatus}`);
      await orderRef.set(
        {
          status: transactionStatus.toUpperCase(),
          rawNotification: notification,
          failedAt: config.admin.firestore.FieldValue.serverTimestamp(),
        },
        { merge: true }
      );
    }

    return res.status(200).json({ status: 'OK' });
  } catch (error) {
    console.error('Error webhook:', error);
    return res.status(500).json({ success: false, message: error.message });
  }
});

/**
 * GET /api/payment/status/:orderId
 * Cek status transaksi langsung ke Firestore atau Midtrans
 */
router.get('/status/:orderId', async (req, res) => {
  try {
    const { orderId } = req.params;
    const doc = await config.db.collection('orders').doc(orderId).get();

    if (!doc.exists) {
      return res.status(404).json({ success: false, message: 'Order tidak ditemukan' });
    }

    return res.status(200).json({
      success: true,
      order: doc.data(),
    });
  } catch (error) {
    return res.status(500).json({ success: false, message: error.message });
  }
});

module.exports = router;
