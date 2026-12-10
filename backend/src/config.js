const dotenv = require('dotenv');
const admin = require('firebase-admin');
const path = require('path');
const fs = require('fs');

dotenv.config();

// Inisialisasi Firebase Admin
const serviceAccountPath = path.resolve(__dirname, '../../wicaraplusapp-0ba2613c6410.json');

if (fs.existsSync(serviceAccountPath)) {
  try {
    const serviceAccount = require(serviceAccountPath);
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount),
      projectId: 'wicaraplusapp',
    });
    console.log('✅ Firebase Admin diinisialisasi dengan Service Account Key.');
  } catch (err) {
    console.warn('⚠️ Gagal memuat service account JSON, inisialisasi default:', err.message);
    admin.initializeApp({ projectId: 'wicaraplusapp' });
  }
} else {
  admin.initializeApp({ projectId: 'wicaraplusapp' });
  console.log('✅ Firebase Admin diinisialisasi dengan default project ID wicaraplusapp.');
}

const db = admin.firestore();

module.exports = {
  port: process.env.PORT || 5001,
  midtransServerKey: process.env.MIDTRANS_SERVER_KEY || 'SB-Mid-server-PLACEHOLDER',
  midtransClientKey: process.env.MIDTRANS_CLIENT_KEY || 'SB-Mid-client-PLACEHOLDER',
  isProduction: process.env.MIDTRANS_IS_PRODUCTION === 'true',
  frontendWebUrl: process.env.FRONTEND_WEB_URL || 'http://localhost:8080',
  subscriptionPrice: parseInt(process.env.SUBSCRIPTION_PRICE || '149000', 10),
  annualSubscriptionPrice: parseInt(process.env.ANNUAL_SUBSCRIPTION_PRICE || '1499000', 10),
  plans: {
    monthly: {
      id: 'wicara_pro_monthly',
      name: 'WICARA+ Langganan Pro (1 Bulan)',
      price: parseInt(process.env.SUBSCRIPTION_PRICE || '149000', 10),
      durationDays: 30,
    },
    annual: {
      id: 'wicara_pro_annual',
      name: 'WICARA+ Langganan Pro (1 Tahun)',
      price: parseInt(process.env.ANNUAL_SUBSCRIPTION_PRICE || '1499000', 10),
      durationDays: 365,
    },
  },
  db,
  admin,
};
