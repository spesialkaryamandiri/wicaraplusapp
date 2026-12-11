import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:wicaraplusapp/login_page.dart';
import 'package:wicaraplusapp/subscription_service.dart';
import 'package:wicaraplusapp/midtrans_payment_service.dart';

class PaywallPage extends StatefulWidget {
  const PaywallPage({super.key});

  @override
  State<PaywallPage> createState() => _PaywallPageState();
}

class _PaywallPageState extends State<PaywallPage> {
  final SubscriptionService _subscriptionService = SubscriptionService();
  bool _isLoading = false;
  String _selectedPlan = 'annual'; // default: 'annual' (lebih hemat)

  bool get _isSignedIn {
    if (Firebase.apps.isEmpty) return false;
    try {
      return FirebaseAuth.instance.currentUser != null;
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    // Pada mobile otomatis buka native paywall hanya jika sudah masuk akun
    if (!kIsWeb && _isSignedIn) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showNativePaywall();
      });
    }
  }

  Future<void> _handlePayment() async {
    if (!_isSignedIn) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const LoginPage()),
      );
      if (mounted) {
        setState(() {});
      }
      return;
    }

    setState(() => _isLoading = true);

    if (kIsWeb) {
      // Pembayaran Web via Midtrans sesuai pilihan paket
      final success = await MidtransPaymentService.startWebSubscription(
        context,
        planType: _selectedPlan,
      );
      if (mounted) {
        setState(() => _isLoading = false);
        if (success) {
          // Beri waktu user untuk checkout, lalu periksa status
          _checkPremiumStatus();
        }
      }
    } else {
      // Pembayaran Mobile via RevenueCat
      await _showNativePaywall();
    }
  }

  Future<void> _showNativePaywall() async {
    setState(() => _isLoading = true);
    await _subscriptionService.presentPaywall();

    if (mounted) {
      setState(() => _isLoading = false);
      _checkPremiumStatus();
    }
  }

  Future<void> _checkPremiumStatus() async {
    final bool isPremium = await _subscriptionService.isPremium();
    if (!mounted) return;
    if (isPremium) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🎉 Selamat! Akun Anda kini berstatus WICARA+ Pro!'),
          backgroundColor: Colors.green,
        ),
      );
      Navigator.of(context).pop(true);
    }
  }

  Widget _buildPlanOption({
    required String id,
    required String title,
    required String price,
    required String period,
    required String badgeText,
    required bool isSelected,
    String? subtitle,
  }) {
    return InkWell(
      onTap: () {
        setState(() {
          _selectedPlan = id;
        });
      },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF4ECDC4).withValues(alpha: 0.1)
              : Colors.grey.shade50,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? const Color(0xFF2A9D8F) : Colors.grey.shade300,
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? const Color(0xFF2A9D8F) : Colors.grey.shade400,
                  width: 2,
                ),
              ),
              child: isSelected
                  ? Center(
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF2A9D8F),
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Colors.black87,
                        ),
                      ),
                      if (badgeText.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2A9D8F),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            badgeText,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ],
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  price,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF2A9D8F),
                  ),
                ),
                Text(
                  period,
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeatureItem(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        children: [
          const Icon(Icons.check_circle_rounded, color: Color(0xFF4ECDC4), size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 15, color: Colors.black87),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Langganan WICARA+ Pro', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
              elevation: 4,
              child: Padding(
                padding: const EdgeInsets.all(28.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade100,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.workspace_premium_rounded, size: 64, color: Colors.amber),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'WICARA+ Pro',
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: Colors.black87),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Akses Tanpa Batas Seluruh Fitur Terapi',
                      style: TextStyle(fontSize: 14, color: Colors.grey),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 18),
                    // Pilihan Paket Langganan
                    _buildPlanOption(
                      id: 'annual',
                      title: 'Paket Tahunan (365 Hari)',
                      price: 'Rp 1.499.000',
                      period: 'per tahun',
                      badgeText: 'HEMAT ~16%',
                      subtitle: 'Rp 124.916 / bulan • Akses 1 Tahun Penuh',
                      isSelected: _selectedPlan == 'annual',
                    ),
                    const SizedBox(height: 10),
                    _buildPlanOption(
                      id: 'monthly',
                      title: 'Paket Bulanan (30 Hari)',
                      price: 'Rp 149.000',
                      period: 'per bulan',
                      badgeText: '',
                      subtitle: 'Akses 30 hari penuh',
                      isSelected: _selectedPlan == 'monthly',
                    ),
                    const SizedBox(height: 20),
                    const Divider(),
                    const SizedBox(height: 12),
                    _buildFeatureItem('Materi Terapi Wicara & Pengenalan Huruf Lengkap'),
                    _buildFeatureItem('Stimulasi Motorik & Terapi Bermain'),
                    _buildFeatureItem('e-Rapor & Riwayat Perkembangan Anak'),
                    _buildFeatureItem('Peta & Navigasi Ahli/Terapis Terdekat (Google Maps)'),
                    _buildFeatureItem('Akses Lintas Platform (Web, Android & iOS)'),
                    _buildFeatureItem('Bebas Iklan & Dukungan Prioritas'),
                    const SizedBox(height: 28),
                    if (!_isSignedIn) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Colors.teal.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.teal.shade200),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline, color: Colors.teal.shade800),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Anda sedang dalam Mode Tamu. Masuk atau daftar akun terlebih dahulu untuk berlangganan WICARA+ Pro.',
                                style: TextStyle(fontSize: 12.5, color: Colors.black87),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_isLoading)
                      const CircularProgressIndicator()
                    else
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton.icon(
                          onPressed: _handlePayment,
                          icon: Icon(
                            !_isSignedIn
                                ? Icons.login_rounded
                                : (kIsWeb ? Icons.payment : Icons.credit_card),
                          ),
                          label: Text(
                            !_isSignedIn
                                ? 'Masuk / Daftar untuk Berlangganan'
                                : (kIsWeb
                                    ? (_selectedPlan == 'annual'
                                        ? 'Bayar Rp 1.499.000 (Paket 1 Tahun)'
                                        : 'Bayar Rp 149.000 (Paket 1 Bulan)')
                                    : 'Buka Penawaran Langganan'),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4ECDC4),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            elevation: 2,
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    TextButton.icon(
                      onPressed: _checkPremiumStatus,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Sudah Bayar? Cek Status Langganan'),
                    ),
                    if (!kIsWeb)
                      TextButton(
                        onPressed: () => _subscriptionService.presentCustomerCenter(),
                        child: const Text('Kelola Langganan (Store)'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
