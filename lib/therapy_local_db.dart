import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

class TherapyAttempt {
  const TherapyAttempt({
    required this.id,
    required this.userId,
    required this.therapyType,
    required this.category,
    required this.activity,
    required this.isCorrect,
    required this.recordedAt,
    this.isSynced = false,
  });

  final String id;
  final String userId;
  final String therapyType;
  final String category;
  final String activity;
  final bool isCorrect;
  final DateTime recordedAt;
  final bool isSynced;

  TherapyAttempt copyWith({
    String? id,
    String? userId,
    String? therapyType,
    String? category,
    String? activity,
    bool? isCorrect,
    DateTime? recordedAt,
    bool? isSynced,
  }) {
    return TherapyAttempt(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      therapyType: therapyType ?? this.therapyType,
      category: category ?? this.category,
      activity: activity ?? this.activity,
      isCorrect: isCorrect ?? this.isCorrect,
      recordedAt: recordedAt ?? this.recordedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'userId': userId,
      'therapyType': therapyType,
      'category': category,
      'activity': activity,
      'isCorrect': isCorrect ? 1 : 0,
      'recordedAt': recordedAt.toIso8601String(),
      'isSynced': isSynced ? 1 : 0,
    };
  }

  factory TherapyAttempt.fromMap(Map<String, dynamic> map) {
    DateTime parsedDate;
    final rawDate = map['recordedAt'];
    if (rawDate is String) {
      parsedDate = DateTime.tryParse(rawDate) ?? DateTime.now();
    } else if (rawDate is int) {
      parsedDate = DateTime.fromMillisecondsSinceEpoch(rawDate);
    } else {
      parsedDate = DateTime.now();
    }

    return TherapyAttempt(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? 'local_offline',
      therapyType: map['therapyType']?.toString() ?? 'Terapi',
      category: map['category']?.toString() ?? 'Lainnya',
      activity: map['activity']?.toString() ?? 'Latihan',
      isCorrect: map['isCorrect'] == 1 || map['isCorrect'] == true,
      recordedAt: parsedDate,
      isSynced: map['isSynced'] == 1 || map['isSynced'] == true,
    );
  }
}

class TherapyDatabase {
  TherapyDatabase._();
  static final TherapyDatabase instance = TherapyDatabase._();

  static const String _tableName = 'therapy_attempts';
  static const String _prefsWebKey = 'wicara_therapy_attempts_web';

  Database? _db;

  Future<Database?> get _database async {
    if (kIsWeb) return null;
    if (_db != null) return _db;
    try {
      final dbPath = await getDatabasesPath();
      final path = p.join(dbPath, 'wicara_therapy_progress.db');
      _db = await openDatabase(
        path,
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE $_tableName (
              id TEXT PRIMARY KEY,
              userId TEXT NOT NULL,
              therapyType TEXT NOT NULL,
              category TEXT NOT NULL,
              activity TEXT NOT NULL,
              isCorrect INTEGER NOT NULL,
              recordedAt TEXT NOT NULL,
              isSynced INTEGER NOT NULL DEFAULT 0
            )
          ''');
          await db.execute(
            'CREATE INDEX idx_user_recorded ON $_tableName (userId, recordedAt DESC)',
          );
        },
      );
      return _db;
    } catch (e) {
      debugPrint('Error initializing SQLite database: $e');
      return null;
    }
  }

  Future<void> insertOrUpdateAttempt(TherapyAttempt attempt) async {
    if (kIsWeb) {
      await _insertWebAttempt(attempt);
      return;
    }

    final db = await _database;
    if (db == null) {
      await _insertWebAttempt(attempt);
      return;
    }

    await db.insert(
      _tableName,
      attempt.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<TherapyAttempt>> getAttempts({
    String? userId,
    int limit = 500,
  }) async {
    if (kIsWeb) {
      return _getWebAttempts(userId: userId, limit: limit);
    }

    final db = await _database;
    if (db == null) {
      return _getWebAttempts(userId: userId, limit: limit);
    }

    List<Map<String, dynamic>> results;
    if (userId == null || userId.isEmpty) {
      results = await db.query(
        _tableName,
        orderBy: 'recordedAt DESC',
        limit: limit,
      );
    } else {
      // Include both user-specific records and any local guest records
      results = await db.query(
        _tableName,
        where: 'userId = ? OR userId = ?',
        whereArgs: [userId, 'local_offline'],
        orderBy: 'recordedAt DESC',
        limit: limit,
      );
    }

    return results.map((row) => TherapyAttempt.fromMap(row)).toList();
  }

  Future<List<TherapyAttempt>> getUnsyncedAttempts({String? userId}) async {
    if (kIsWeb) {
      final all = await _getWebAttempts(userId: userId);
      return all.where((a) => !a.isSynced).toList();
    }

    final db = await _database;
    if (db == null) {
      final all = await _getWebAttempts(userId: userId);
      return all.where((a) => !a.isSynced).toList();
    }

    List<Map<String, dynamic>> results;
    if (userId == null || userId.isEmpty) {
      results = await db.query(
        _tableName,
        where: 'isSynced = 0',
        orderBy: 'recordedAt ASC',
      );
    } else {
      results = await db.query(
        _tableName,
        where: 'isSynced = 0 AND (userId = ? OR userId = ?)',
        whereArgs: [userId, 'local_offline'],
        orderBy: 'recordedAt ASC',
      );
    }

    return results.map((row) => TherapyAttempt.fromMap(row)).toList();
  }

  Future<void> markAttemptAsSynced(String id) async {
    if (kIsWeb) {
      await _markWebAttemptSynced(id);
      return;
    }

    final db = await _database;
    if (db == null) {
      await _markWebAttemptSynced(id);
      return;
    }

    await db.update(
      _tableName,
      {'isSynced': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> linkOfflineAttemptsToUser(String userId) async {
    if (kIsWeb) {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsWebKey);
      if (raw == null) return;
      final list = (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
      for (final item in list) {
        if (item['userId'] == 'local_offline') {
          item['userId'] = userId;
        }
      }
      await prefs.setString(_prefsWebKey, jsonEncode(list));
      return;
    }

    final db = await _database;
    if (db == null) return;

    await db.update(
      _tableName,
      {'userId': userId},
      where: 'userId = ?',
      whereArgs: ['local_offline'],
    );
  }

  Future<void> saveRemoteAttempts(List<TherapyAttempt> remoteAttempts) async {
    if (kIsWeb) {
      for (final attempt in remoteAttempts) {
        await _insertWebAttempt(attempt);
      }
      return;
    }

    final db = await _database;
    if (db == null) {
      for (final attempt in remoteAttempts) {
        await _insertWebAttempt(attempt);
      }
      return;
    }

    final batch = db.batch();
    for (final attempt in remoteAttempts) {
      batch.insert(
        _tableName,
        attempt.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  // --- Web / SharedPreferences fallback helpers ---

  Future<void> _insertWebAttempt(TherapyAttempt attempt) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsWebKey);
    List<Map<String, dynamic>> list = [];
    if (raw != null) {
      try {
        list = (jsonDecode(raw) as List<dynamic>)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      } catch (_) {}
    }

    final index = list.indexWhere((e) => e['id'] == attempt.id);
    if (index >= 0) {
      list[index] = attempt.toMap();
    } else {
      list.add(attempt.toMap());
    }

    await prefs.setString(_prefsWebKey, jsonEncode(list));
  }

  Future<List<TherapyAttempt>> _getWebAttempts({
    String? userId,
    int limit = 500,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsWebKey);
    if (raw == null) return [];

    try {
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => TherapyAttempt.fromMap(Map<String, dynamic>.from(e as Map)))
          .where((a) {
            if (userId == null || userId.isEmpty) return true;
            return a.userId == userId || a.userId == 'local_offline';
          })
          .toList()
        ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));

      if (list.length > limit) {
        return list.sublist(0, limit);
      }
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> _markWebAttemptSynced(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsWebKey);
    if (raw == null) return;

    try {
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      for (final item in list) {
        if (item['id'] == id) {
          item['isSynced'] = 1;
        }
      }
      await prefs.setString(_prefsWebKey, jsonEncode(list));
    } catch (_) {}
  }
}
