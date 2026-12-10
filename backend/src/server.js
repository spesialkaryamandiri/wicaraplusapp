const express = require('express');
const cors = require('cors');
const config = require('./config');
const paymentRoutes = require('./routes/payment');

const app = express();

// Middleware
app.use(cors({ origin: true }));
app.use(express.json());
app.use(express.urlencoded({ extended: true }));

// Health Check
app.get('/', (req, res) => {
  res.status(200).json({
    status: 'online',
    service: 'WICARA+ Web Payment Backend',
    version: '1.0.0',
    midtransEnvironment: config.isProduction ? 'Production' : 'Sandbox',
    monthlyPrice: config.plans.monthly.price,
    annualPrice: config.plans.annual.price,
  });
});

app.get('/health', (req, res) => {
  res.status(200).json({ status: 'healthy', timestamp: new Date().toISOString() });
});

// Routes API Pembayaran
app.use('/api/payment', paymentRoutes);

// Jalankan server
const server = app.listen(config.port, () => {
  console.log('========================================================');
  console.log(`🚀 WICARA+ Web Backend berjalan pada port: ${config.port}`);
  console.log(`🌐 Lingkungan Midtrans: ${config.isProduction ? 'PRODUCTION' : 'SANDBOX'}`);
  console.log(`💳 Paket Bulanan: Rp ${config.plans.monthly.price.toLocaleString('id-ID')}/bulan`);
  console.log(`💳 Paket Tahunan: Rp ${config.plans.annual.price.toLocaleString('id-ID')}/tahun (365 hari)`);
  console.log('========================================================');
});

module.exports = { app, server };
