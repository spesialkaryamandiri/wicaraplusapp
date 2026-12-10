import 'dart:async';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:wicaraplusapp/connectivity_service.dart';
import 'package:wicaraplusapp/therapy_local_db.dart';

class TherapyProgressService {
  factory TherapyProgressService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    TherapyDatabase? localDb,
  }) {
    if (auth != null || firestore != null || localDb != null) {
      return TherapyProgressService._internal(
        auth: auth,
        firestore: firestore,
        localDb: localDb,
      );
    }
    return _instance;
  }

  TherapyProgressService._internal({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    TherapyDatabase? localDb,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _localDb = localDb ?? TherapyDatabase.instance;

  static final TherapyProgressService _instance =
      TherapyProgressService._internal();

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final TherapyDatabase _localDb;

  final _updateStreamController = StreamController<String?>.broadcast();

  /// Menyimpan hasil latihan terapi ke basis data lokal secara instan (offline-first),
  /// lalu mencoba menyinkronkan ke Cloud Firestore jika pengguna telah masuk dan online.
  Future<void> recordAttempt({
    required String therapyType,
    required String category,
    required String activity,
    required bool isCorrect,
  }) async {
    final user = _auth.currentUser;
    final userId = user?.uid ?? 'local_offline';

    final id =
        '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(99999).toString().padLeft(5, '0')}';
    final attempt = TherapyAttempt(
      id: id,
      userId: userId,
      therapyType: therapyType,
      category: category,
      activity: activity,
      isCorrect: isCorrect,
      recordedAt: DateTime.now(),
      isSynced: false,
    );

    // 1. Simpan ke database lokal terlebih dahulu (cepat & 100% offline-ready)
    await _localDb.insertOrUpdateAttempt(attempt);
    _updateStreamController.add(userId);

    // 2. Jika akun login tersedia, coba sinkronisasi ke Cloud Firestore di latar belakang
    if (user != null) {
      unawaited(syncSingleAttempt(user.uid, attempt));
    }
  }

  Future<void> syncSingleAttempt(String uid, TherapyAttempt attempt) async {
    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('therapy_progress')
          .doc(attempt.id)
          .set({
            'therapyType': attempt.therapyType,
            'category': attempt.category,
            'activity': attempt.activity,
            'isCorrect': attempt.isCorrect,
            'recordedAt': Timestamp.fromDate(attempt.recordedAt),
          }, SetOptions(merge: true));

      await _localDb.markAttemptAsSynced(attempt.id);
      ConnectivityService.instance.reportOnline();
      _updateStreamController.add(uid);
    } catch (e) {
      ConnectivityService.instance.reportOffline();
      debugPrint('Sync attempt tertunda (mode luring/offline): $e');
    }
  }

  /// Sinkronisasi penuh antara basis data lokal dan Cloud Firestore
  Future<int> syncAttempts([String? uid]) async {
    final effectiveUid = uid ?? _auth.currentUser?.uid;
    if (effectiveUid == null) {
      return 0;
    }

    int syncedCount = 0;

    // Hubungkan catatan offline (sebelum login) ke akun pengguna saat ini
    await _localDb.linkOfflineAttemptsToUser(effectiveUid);

    // 1. Unggah catatan lokal yang belum disinkronkan ke Firestore
    try {
      final unsynced = await _localDb.getUnsyncedAttempts(userId: effectiveUid);
      for (final attempt in unsynced) {
        try {
          await _firestore
              .collection('users')
              .doc(effectiveUid)
              .collection('therapy_progress')
              .doc(attempt.id)
              .set({
                'therapyType': attempt.therapyType,
                'category': attempt.category,
                'activity': attempt.activity,
                'isCorrect': attempt.isCorrect,
                'recordedAt': Timestamp.fromDate(attempt.recordedAt),
              }, SetOptions(merge: true));

          await _localDb.markAttemptAsSynced(attempt.id);
          ConnectivityService.instance.reportOnline();
          syncedCount++;
        } catch (e) {
          ConnectivityService.instance.reportOffline();
          debugPrint('Gagal sync item ${attempt.id}: $e');
          break; // Berhenti jika ada kendala jaringan
        }
      }
    } catch (e) {
      debugPrint('Error membaca unsynced attempts: $e');
    }

    // 2. Unduh catatan terbaru dari Cloud Firestore ke penyimpanan lokal
    try {
      final snapshot = await _firestore
          .collection('users')
          .doc(effectiveUid)
          .collection('therapy_progress')
          .orderBy('recordedAt', descending: true)
          .limit(500)
          .get(const GetOptions(source: Source.serverAndCache));

      final remoteAttempts = <TherapyAttempt>[];
      for (final doc in snapshot.docs) {
        final data = doc.data();
        final timestamp = data['recordedAt'];
        DateTime date;
        if (timestamp is Timestamp) {
          date = timestamp.toDate();
        } else if (timestamp is String) {
          date = DateTime.tryParse(timestamp) ?? DateTime.now();
        } else {
          date = DateTime.now();
        }

        remoteAttempts.add(
          TherapyAttempt(
            id: doc.id,
            userId: effectiveUid,
            therapyType: data['therapyType'] as String? ?? 'Terapi',
            category: data['category'] as String? ?? 'Lainnya',
            activity: data['activity'] as String? ?? 'Latihan',
            isCorrect: data['isCorrect'] as bool? ?? false,
            recordedAt: date,
            isSynced: true,
          ),
        );
      }

      if (remoteAttempts.isNotEmpty) {
        await _localDb.saveRemoteAttempts(remoteAttempts);
      }
      ConnectivityService.instance.reportOnline();
    } catch (e) {
      ConnectivityService.instance.reportOffline();
      debugPrint('Mode luring atau gagal mengambil data cloud: $e');
    }

    _updateStreamController.add(effectiveUid);
    return syncedCount;
  }

  /// Memantau perubahan riwayat latihan secara realtime dan lokal-first
  Stream<List<TherapyAttempt>> watchAttempts([String? uid]) async* {
    final effectiveUid = uid ?? _auth.currentUser?.uid;

    // Emisi pertama: langsung kirim data dari SQLite lokal (cepat, tanpa jeda jaringan)
    yield await _localDb.getAttempts(userId: effectiveUid);

    // Picu sinkronisasi di latar belakang jika ada akun login
    if (effectiveUid != null) {
      unawaited(syncAttempts(effectiveUid));
    }

    // Dengarkan pembaruan data lokal berikutnya
    await for (final targetUid in _updateStreamController.stream) {
      if (targetUid == null ||
          effectiveUid == null ||
          targetUid == effectiveUid ||
          targetUid == 'local_offline') {
        yield await _localDb.getAttempts(userId: effectiveUid);
      }
    }
  }

  Future<List<TherapyAttempt>> getAttempts([String? uid]) async {
    final effectiveUid = uid ?? _auth.currentUser?.uid;
    return _localDb.getAttempts(userId: effectiveUid);
  }

  Future<int> getUnsyncedCount([String? uid]) async {
    final effectiveUid = uid ?? _auth.currentUser?.uid;
    final unsynced = await _localDb.getUnsyncedAttempts(userId: effectiveUid);
    return unsynced.length;
  }
}
