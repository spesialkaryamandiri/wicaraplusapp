const midtransClient = require('midtrans-client');
const crypto = require('crypto');
const config = require('./config');

// Inisialisasi Midtrans Snap API
const snap = new midtransClient.Snap({
  isProduction: config.isProduction,
  serverKey: config.midtransServerKey,
  clientKey: config.midtransClientKey,
});

/**
 * Memvalidasi keaslian webhook notifikasi dari Midtrans menggunakan SHA-512.
 * Rumus resmi Midtrans: SHA512(order_id + status_code + gross_amount + ServerKey)
 */
function verifySignature(orderId, statusCode, grossAmount, incomingSignature) {
  const hashString = `${orderId}${statusCode}${grossAmount}${config.midtransServerKey}`;
  const computedHash = crypto.createHash('sha512').update(hashString).digest('hex');
  return computedHash === incomingSignature;
}

module.exports = {
  snap,
  verifySignature,
};
