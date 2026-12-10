import 'dart:async';
import 'package:flutter/foundation.dart';
import 'connectivity_probe_stub.dart'
    if (dart.library.io) 'connectivity_probe_io.dart' as probe;

/// Memantau status konektivitas perangkat (Daring / Luring) untuk UI dan sinkronisasi.
class ConnectivityService extends ChangeNotifier {
  ConnectivityService({
    Future<bool> Function()? customProbe,
    bool initialOnline = true,
  })  : _probe = customProbe ?? probe.probeInternetConnection,
        _isOnline = initialOnline;

  static final ConnectivityService instance = ConnectivityService();

  final Future<bool> Function() _probe;

  bool _isOnline;
  bool _isChecking = false;
  bool _hasCheckedOnce = false;
  DateTime? _lastCheckedAt;
  Timer? _timer;
  int _listenerDepth = 0;

  bool get isOnline => _isOnline;
  bool get isChecking => _isChecking;
  bool get hasCheckedOnce => _hasCheckedOnce;
  DateTime? get lastCheckedAt => _lastCheckedAt;

  /// Memeriksa koneksi secara langsung dan memberi tahu pendengar jika status berubah.
  Future<bool> checkNow() async {
    if (_isChecking) return _isOnline;
    _isChecking = true;
    notifyListeners();

    bool result = _isOnline;
    try {
      result = await _probe();
    } catch (_) {
      result = false;
    } finally {
      _isOnline = result;
      _hasCheckedOnce = true;
      _lastCheckedAt = DateTime.now();
      _isChecking = false;
      notifyListeners();
    }
    return result;
  }

  /// Menandai status luring segera ketika permintaan jaringan gagal.
  void reportOffline() {
    if (_isOnline || !_hasCheckedOnce) {
      _isOnline = false;
      _hasCheckedOnce = true;
      _lastCheckedAt = DateTime.now();
      notifyListeners();
    }
  }

  /// Menandai status daring segera ketika permintaan jaringan berhasil.
  void reportOnline() {
    if (!_isOnline || !_hasCheckedOnce) {
      _isOnline = true;
      _hasCheckedOnce = true;
      _lastCheckedAt = DateTime.now();
      notifyListeners();
    }
  }

  /// Mengaktifkan pemantauan berkala selama layar aktif menggunakannya.
  void startMonitoring({Duration interval = const Duration(seconds: 20)}) {
    _listenerDepth++;
    if (_timer != null) return;
    unawaited(checkNow());
    _timer = Timer.periodic(interval, (_) {
      unawaited(checkNow());
    });
  }

  /// Menghentikan pemantauan berkala ketika layar tidak lagi aktif.
  void stopMonitoring() {
    if (_listenerDepth > 0) {
      _listenerDepth--;
    }
    if (_listenerDepth == 0) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
