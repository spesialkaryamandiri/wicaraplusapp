import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:wicaraplusapp/about.dart';
import 'package:wicaraplusapp/app_version_config.dart';
import 'package:wicaraplusapp/connectivity_service.dart';
import 'package:wicaraplusapp/e_rapor_page.dart';
import 'package:wicaraplusapp/speech_therapy.dart';
import 'package:wicaraplusapp/play_therapy.dart';
import 'package:wicaraplusapp/splash_screen.dart';
import 'package:wicaraplusapp/paywall_page.dart';
import 'package:wicaraplusapp/login_page.dart';
import 'package:wicaraplusapp/subscription_service.dart';
import 'package:wicaraplusapp/ad_helper.dart';
import 'package:wicaraplusapp/find_expert_page.dart';
import 'package:wicaraplusapp/therapy_progress_service.dart';
import 'firebase_options.dart';

Future<void> _initializeAppServices() async {
  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (error, stackTrace) {
    debugPrint('Firebase initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
    rethrow;
  }

  if (!kIsWeb) {
    unawaited(_initializeOptionalServices());
  }
}

Future<void> _initializeOptionalServices() async {
  try {
    await MobileAds.instance.initialize();
  } catch (error, stackTrace) {
    debugPrint('Google Mobile Ads initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }

  try {
    await SubscriptionService().initPlatformState();
  } catch (error, stackTrace) {
    debugPrint('RevenueCat initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, this.initializeServices});

  final Future<void> Function()? initializeServices;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'WICARA+ ${AppVersionConfig.flavorLabel}',
      theme: ThemeData(
        primarySwatch: Colors.blue,
        scaffoldBackgroundColor: Colors.white,
      ),
      home: _AppStartupGate(
        initializeServices: initializeServices ?? _initializeAppServices,
      ),
      debugShowCheckedModeBanner: false,
    );
  }
}

class _AppStartupGate extends StatefulWidget {
  const _AppStartupGate({required this.initializeServices});

  final Future<void> Function() initializeServices;

  @override
  State<_AppStartupGate> createState() => _AppStartupGateState();
}

class _AppStartupGateState extends State<_AppStartupGate> {
  late Future<void> _initialization;
  bool _continueOffline = false;

  @override
  void initState() {
    super.initState();
    _initialization = _initialize();
  }

  Future<void> _initialize() => widget.initializeServices();

  void _retryInitialization() {
    setState(() {
      _continueOffline = false;
      _initialization = _initialize();
    });
  }

  void _enterOfflineMode() {
    ConnectivityService.instance.reportOffline();
    setState(() {
      _continueOffline = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_continueOffline) {
      return const HomePage(isOfflineMode: true);
    }

    return FutureBuilder<void>(
      future: _initialization,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.cloud_off_rounded,
                      size: 52,
                      color: Colors.orange,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Aplikasi belum dapat memulai layanan daring. '
                      'Periksa koneksi internet untuk coba lagi, atau lanjutkan dalam Mode Luring.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _retryInitialization,
                      child: const Text('Coba lagi'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _enterOfflineMode,
                      icon: const Icon(Icons.offline_bolt_rounded),
                      label: const Text('Masuk Mode Luring'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        return const SplashScreen();
      },
    );
  }
}

// ------------------- Home Page -------------------
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.isOfflineMode = false,
    this.monitorConnectivity = true,
  });

  final bool isOfflineMode;
  final bool monitorConnectivity;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final ConnectivityService _connectivity = ConnectivityService.instance;
  BannerAd? _bannerAd;
  bool _isBannerAdReady = false;
  bool _shouldShowAds = false;
  bool _wasOnline = true;
  bool _isSyncing = false;
  int _unsyncedCount = 0;

  User? get _safeCurrentUser {
    if (Firebase.apps.isEmpty) return null;
    try {
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.isOfflineMode) {
      _connectivity.reportOffline();
    }
    _wasOnline = _connectivity.isOnline;
    _connectivity.addListener(_onConnectivityChanged);
    if (widget.monitorConnectivity) {
      _connectivity.startMonitoring();
    }
    _checkSubscriptionStatus();
    unawaited(_refreshUnsyncedCount());
  }

  void _onConnectivityChanged() {
    if (!mounted) return;
    final nowOnline = _connectivity.isOnline;
    if (nowOnline && !_wasOnline && _safeCurrentUser != null) {
      unawaited(_syncNow(silent: true));
    }
    _wasOnline = nowOnline;
    setState(() {});
  }

  Future<void> _refreshUnsyncedCount() async {
    if (Firebase.apps.isEmpty) return;
    try {
      final count = await TherapyProgressService().getUnsyncedCount(
        _safeCurrentUser?.uid,
      );
      if (!mounted) return;
      setState(() {
        _unsyncedCount = count;
      });
    } catch (e) {
      debugPrint('Failed to read unsynced count: $e');
    }
  }

  Future<void> _syncNow({bool silent = false}) async {
    final user = _safeCurrentUser;
    if (user == null || _isSyncing) return;

    setState(() {
      _isSyncing = true;
    });
    try {
      final synced = await TherapyProgressService().syncAttempts(user.uid);
      await _refreshUnsyncedCount();
      if (!mounted || silent) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            synced > 0
                ? 'Berhasil menyinkronkan $synced data ke cloud.'
                : 'Semua data terapi sudah tersinkronisasi.',
          ),
          backgroundColor: Colors.teal,
        ),
      );
    } catch (e) {
      if (!mounted || silent) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sinkronisasi ditunda (mode luring): $e'),
          backgroundColor: Colors.orange.shade800,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isSyncing = false;
        });
      }
    }
  }

  Future<void> _checkSubscriptionStatus() async {
    try {
      final subscriptionService = SubscriptionService();
      final showAds = await subscriptionService.shouldShowAds();
      if (!mounted) return;
      setState(() {
        _shouldShowAds = showAds;
      });

      if (showAds && !kIsWeb) {
        _loadBannerAd();
      }
    } catch (error, stackTrace) {
      debugPrint('Failed to check subscription status: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  void _loadBannerAd() {
    _bannerAd = BannerAd(
      adUnitId: AdHelper.bannerAdUnitId,
      request: const AdRequest(),
      size: AdSize.banner,
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted) {
            ad.dispose();
            return;
          }
          setState(() {
            _isBannerAdReady = true;
          });
        },
        onAdFailedToLoad: (ad, err) {
          debugPrint('Failed to load a banner ad: ${err.message}');
          ad.dispose();
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    _connectivity.removeListener(_onConnectivityChanged);
    if (widget.monitorConnectivity) {
      _connectivity.stopMonitoring();
    }
    _bannerAd?.dispose();
    super.dispose();
  }

  Widget _buildModeStatusBanner(User? user) {
    final isOnline = _connectivity.isOnline;
    final isChecking = _connectivity.isChecking;
    final isGuest = user == null;

    final Color bgColor;
    final Color borderColor;
    final Color accentColor;
    final IconData icon;
    final String title;
    final String subtitle;

    if (!isOnline) {
      bgColor = Colors.orange.shade50;
      borderColor = Colors.orange.shade300;
      accentColor = Colors.orange.shade900;
      icon = Icons.cloud_off_rounded;
      title = 'Mode Luring (Tanpa Internet)';
      subtitle = isGuest
          ? 'Mode Tamu (Fitur Terbatas): Terapi dasar & E-Rapor lokal tetap aktif.'
          : (_unsyncedCount > 0
                ? '$_unsyncedCount latihan tersimpan aman di perangkat. Akan sinkron saat daring.'
                : 'Terapi Bermain, Terapi Wicara & E-Rapor tetap aktif.');
    } else if (isGuest) {
      bgColor = Colors.teal.shade50;
      borderColor = Colors.teal.shade300;
      accentColor = Colors.teal.shade900;
      icon = Icons.lock_open_rounded;
      title = 'Mode Tamu • Fitur Terbatas';
      subtitle =
          'Terapi dasar & E-Rapor lokal aktif. Masuk akun untuk materi lengkap, peta ahli & sinkronisasi cloud.';
    } else if (_unsyncedCount > 0) {
      bgColor = Colors.amber.shade50;
      borderColor = Colors.amber.shade300;
      accentColor = Colors.amber.shade900;
      icon = Icons.cloud_upload_rounded;
      title = 'Mode Daring • Sinkronisasi Tertunda';
      subtitle = '$_unsyncedCount latihan lokal siap diunggah ke cloud.';
    } else {
      bgColor = Colors.green.shade50;
      borderColor = Colors.green.shade300;
      accentColor = Colors.green.shade800;
      icon = Icons.cloud_done_rounded;
      title = 'Mode Daring Aktif';
      subtitle = 'Terhubung ke cloud • Data terapi tersinkronisasi.';
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor, width: 1.2),
      ),
      child: Row(
        children: [
          Icon(icon, color: accentColor, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: accentColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 11.5, color: Colors.black87),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (!isOnline)
            TextButton(
              onPressed: isChecking ? null : () => _connectivity.checkNow(),
              style: TextButton.styleFrom(
                foregroundColor: accentColor,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(isChecking ? 'Cek...' : 'Cek Ulang'),
            )
          else if (isGuest)
            TextButton(
              onPressed: _openLoginPage,
              style: TextButton.styleFrom(
                foregroundColor: accentColor,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Masuk'),
            )
          else if (_unsyncedCount > 0)
            FilledButton(
              onPressed: _isSyncing ? null : () => _syncNow(),
              style: FilledButton.styleFrom(
                backgroundColor: accentColor,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                _isSyncing ? '...' : 'Sinkron',
                style: const TextStyle(fontSize: 12),
              ),
            )
          else
            IconButton(
              tooltip: 'Periksa koneksi',
              onPressed: isChecking ? null : () => _connectivity.checkNow(),
              icon: isChecking
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: accentColor,
                      ),
                    )
                  : Icon(Icons.refresh_rounded, color: accentColor, size: 20),
            ),
        ],
      ),
    );
  }

  Widget _buildToyButton({
    required String text,
    required Color color,
    required Color shadowColor,
    required IconData icon,
    required VoidCallback onPressed,
    String? modeBadge,
    Color? badgeColor,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 40, vertical: 10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Colors.white, width: 4),
        boxShadow: [
          BoxShadow(
            color: shadowColor,
            offset: const Offset(0, 6),
            blurRadius: 0,
          ),
          const BoxShadow(
            color: Colors.black12,
            offset: Offset(0, 8),
            blurRadius: 10,
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(30),
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 32, color: Colors.white),
                const SizedBox(width: 12),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        text,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      if (modeBadge != null) ...[
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: badgeColor ?? Colors.black.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            modeBadge,
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _navigateAndRefresh(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    unawaited(_checkSubscriptionStatus());
    unawaited(_refreshUnsyncedCount());
    setState(() {});
  }

  Future<void> _openLoginPage() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const LoginPage()),
    );
    if (!mounted) return;
    unawaited(_checkSubscriptionStatus());
    unawaited(_refreshUnsyncedCount());
    setState(() {});
  }

  void _showGuestLoginPrompt({
    required String title,
    required String message,
  }) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Nanti'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              _openLoginPage();
            },
            child: const Text('Masuk / Daftar'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _safeCurrentUser;
    final isOnline = _connectivity.isOnline;

    return Scaffold(
      backgroundColor: const Color(0xFFF2F9FF), // Light playful background
      body: SafeArea(
        child: Column(
          children: [
            _buildModeStatusBanner(user),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const SizedBox(height: 12),
                      Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.white.withValues(alpha: 0.8),
                              blurRadius: 30,
                              spreadRadius: 10,
                            ),
                          ],
                        ),
                        child: Image.asset(
                          "assets/image/Logo_WICARAplus_trans.png",
                          width: 200,
                        ),
                      ),
                      const SizedBox(height: 22),
                      _buildToyButton(
                        text: "Terapi Bermain",
                        color: const Color(0xFFFF6B6B), // Coral Red
                        shadowColor: const Color(0xFFC92A2A),
                        icon: Icons.toys_rounded,
                        modeBadge: user == null
                            ? "Terbatas (4/11 Materi)"
                            : "Luring OK",
                        onPressed: () => _navigateAndRefresh(const PlayTherapyPage()),
                      ),
                      _buildToyButton(
                        text: "Terapi Wicara",
                        color: const Color(0xFF4ECDC4), // Teal
                        shadowColor: const Color(0xFF0CA69E),
                        icon: Icons.record_voice_over_rounded,
                        modeBadge: user == null
                            ? "Terbatas (Materi Dasar)"
                            : "Luring OK",
                        onPressed: () => _navigateAndRefresh(const SpeechTherapyPage()),
                      ),
                      _buildToyButton(
                        text: "E-Rapor Terapi",
                        color: const Color(0xFF06D6A0),
                        shadowColor: const Color(0xFF059669),
                        icon: Icons.insights_rounded,
                        modeBadge: user == null
                            ? (_unsyncedCount > 0
                                  ? "Lokal Saja • $_unsyncedCount catatan"
                                  : "Luring OK • Lokal Saja")
                            : (_unsyncedCount > 0
                                  ? "Luring OK • $_unsyncedCount belum sinkron"
                                  : "Luring OK • Riwayat Lokal & Cloud"),
                        onPressed: () => _navigateAndRefresh(const ERaporPage()),
                      ),
                      _buildToyButton(
                        text: "Cari Ahli",
                        color: const Color(0xFF3A86FF), // Blue
                        shadowColor: const Color(0xFF2563EB),
                        icon: Icons.person_search_rounded,
                        modeBadge: user == null
                            ? "Terbatas • Info Layanan"
                            : (isOnline
                                  ? "Mode Daring • Data Ahli Langsung"
                                  : "Mode Luring • Daftar Klinik Tersimpan"),
                        onPressed: () => _navigateAndRefresh(const FindExpertPage()),
                      ),
                      _buildToyButton(
                        text: "Tentang",
                        color: const Color(0xFFFFD166), // Yellow
                        shadowColor: const Color(0xFFE0A800),
                        icon: Icons.info_rounded,
                        modeBadge: "Luring OK",
                        onPressed: () => _navigateAndRefresh(const AboutPage()),
                      ),
                      const SizedBox(height: 10),
                      _buildToyButton(
                        text: "Coba Premium",
                        color: const Color(0xFF9D4EDD), // Purple
                        shadowColor: const Color(0xFF5A189A),
                        icon: Icons.workspace_premium_rounded,
                        modeBadge: user == null
                            ? "Butuh Masuk Akun"
                            : (isOnline ? "Mode Daring" : "Butuh Koneksi Daring"),
                        badgeColor: (user == null || !isOnline)
                            ? Colors.red.shade900.withValues(alpha: 0.45)
                            : Colors.black.withValues(alpha: 0.2),
                        onPressed: () {
                          if (user == null) {
                            _showGuestLoginPrompt(
                              title: 'Masuk untuk Akses Premium',
                              message:
                                  'Silakan masuk atau daftar akun terlebih dahulu untuk melihat paket langganan WICARA+ Pro.',
                            );
                            return;
                          }
                          if (!isOnline) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Mode Luring aktif. Hubungkan ke internet untuk mengakses paket Premium.',
                                ),
                              ),
                            );
                            return;
                          }
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const PaywallPage(),
                            ),
                          );
                        },
                      ),
                      _buildToyButton(
                        text: user == null ? "Masuk / Daftar" : "Keluar",
                        color: const Color(0xFFCED4DA), // Gray
                        shadowColor: const Color(0xFF868E96),
                        icon: user == null ? Icons.login_rounded : Icons.logout_rounded,
                        modeBadge: user == null ? "Buka Semua Fitur" : null,
                        onPressed: () async {
                          if (user == null) {
                            await _openLoginPage();
                            return;
                          }
                          await FirebaseAuth.instance.signOut();
                          if (!context.mounted) return;
                          Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const LoginPage(),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
            ),
            if (_shouldShowAds && _isBannerAdReady)
              SizedBox(
                width: _bannerAd!.size.width.toDouble(),
                height: _bannerAd!.size.height.toDouble(),
                child: AdWidget(ad: _bannerAd!),
              ),
          ],
        ),
      ),
    );
  }
}
