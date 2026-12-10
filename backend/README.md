# Backend Pembayaran Midtrans - WICARA+ Web

Backend mandiri berbasis **Node.js + Express + Firebase Admin + Midtrans Snap SDK** untuk memproses pembayaran langganan WICARA+ Pro versi Web (**Rp 149.000,00 / bulan**).

---

## 🌟 Fitur Utama
1. **Midtrans Snap Integration:** Mendukung QRIS (GoPay, ShopeePay, OVO, Dana), Virtual Account Bank (BCA, Mandiri, BNI, BRI, Permata), dan Kartu Kredit.
2. **Keamanan Signature Hash SHA-512:** Mencegah pemalsuan data pembayaran dari pihak ketiga.
3. **Cross-Platform Sync ke Firebase Firestore:**
   - Setelah pembayaran sukses, otomatis mengupdate dokumen `users/{userId}`:
     - `isPremium = true`
     - `subscriptionType = "midtrans_monthly"`
     - `subscriptionExpiry = now + 30 days`
   - Pengguna yang membayar di Web otomatis aktif juga di aplikasi ponsel Android dan iOS saat login dengan akun yang sama.
4. **Catatan Transaksi:** Menyimpan riwayat order di koleksi `orders` Firestore.

---

## 🚀 Cara Menjalankan Backend Secara Lokal

### 1. Masuk ke Direktori Backend
```bash
cd backend
```

### 2. Atur Variabel Lingkungan (`.env`)
Salin file `.env.example` ke `.env`:
```bash
cp .env.example .env
```
Isi kredensial dari [Dashboard Midtrans](https://dashboard.midtrans.com) (menu **Settings > Access Keys**):
```env
PORT=5001
MIDTRANS_SERVER_KEY=SB-Mid-server-YOUR_ACTUAL_SERVER_KEY
MIDTRANS_CLIENT_KEY=SB-Mid-client-YOUR_ACTUAL_CLIENT_KEY
MIDTRANS_IS_PRODUCTION=false
FRONTEND_WEB_URL=http://localhost:8080
SUBSCRIPTION_PRICE=149000
```

### 3. Jalankan Server
```bash
npm start
```
Atau mode pengembangan (auto-reload):
```bash
npm run dev
```
Server akan aktif di `http://localhost:5001`.

---

## 🔗 Endpoint API

| Method | Endpoint | Keterangan |
|---|---|---|
| `GET` | `/` | Cek status & versi backend |
| `GET` | `/health` | Healthcheck server |
| `POST` | `/api/payment/create-transaction` | Membuat transaksi Snap token & URL checkout |
| `POST` | `/api/payment/webhook` | Menerima notifikasi otomatis dari Midtrans |
| `GET` | `/api/payment/status/:orderId` | Cek status order berdasarkan ID |

### Contoh Request `POST /api/payment/create-transaction`:
```json
{
  "userId": "firebase_uid_12345",
  "userEmail": "orangtua@gmail.com",
  "userName": "Budi Santoso"
}
```
**Response:**
```json
{
  "success": true,
  "orderId": "WICARA-1700000000-123",
  "amount": 149000,
  "snapToken": "xxxx-xxxx-xxxx",
  "redirectUrl": "https://app.sandbox.midtrans.com/snap/v2/vtweb/xxxx"
}
```

---

## 📡 Menguji Webhook Notifikasi Midtrans secara Lokal

Untuk menguji pembayaran simulasi Midtrans Sandbox di komputer lokal:
1. Pasang alat tunnel seperti **ngrok** atau **localtunnel**:
   ```bash
   npx localtunnel --port 5001
   ```
   Atau dengan ngrok:
   ```bash
   ngrok http 5001
   ```
2. Salin URL publik yang diberikan (contoh: `https://wicara-api.loca.lt`).
3. Masuk ke **Dashboard Midtrans > Settings > Configuration**:
   - Isi **Payment Notification URL**: `https://wicara-api.loca.lt/api/payment/webhook`
   - Simpan.
4. Setiap transaksi simulasi di Midtrans Simulator otomatis memicu webhook lokal dan mengaktifkan status premium di Firestore!

---

## ☁️ Opsi Deploy ke Production
Backend ini siap dideploy ke:
1. **Google Cloud Run / Firebase App Hosting** (Recommended & menyatu dengan ekosistem Firebase).
2. **VPS (Ubuntu / Nginx + PM2)**.
3. **Railway / Render / Fly.io**.
