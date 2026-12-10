import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

class MidtransPaymentService {
  // Ganti dengan URL backend produksi saat live (misal https://api.wicaraplus.com)
  static const String backendBaseUrl = 'http://localhost:5001';

  /// Memulai alur pembayaran langganan (bulanan Rp149.000 atau tahunan Rp1.499.000) via Midtrans
  static Future<bool> startWebSubscription(
    BuildContext context, {
    String planType = 'monthly',
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Silakan login terlebih dahulu untuk berlangganan.'),
          backgroundColor: Colors.red,
        ),
      );
      return false;
    }

    try {
      final Uri url = Uri.parse('$backendBaseUrl/api/payment/create-transaction');
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'userId': user.uid,
          'userEmail': user.email ?? 'user@wicaraplus.com',
          'userName': user.displayName ?? 'Pengguna WICARA+',
          'planType': planType,
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final String redirectUrl = data['redirectUrl'] ?? '';

        if (redirectUrl.isNotEmpty) {
          final uri = Uri.parse(redirectUrl);
          if (await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Halaman pembayaran Midtrans dibuka. Selesaikan pembayaran Anda.'),
                  backgroundColor: Color(0xFF4ECDC4),
                ),
              );
            }
            return true;
          }
        }
      }

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal memulai transaksi: ${response.body}'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return false;
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Terjadi kesalahan koneksi backend: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return false;
    }
  }
}
