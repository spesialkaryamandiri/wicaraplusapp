import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:wicaraplusapp/connectivity_service.dart';
import 'package:wicaraplusapp/login_page.dart';
import 'package:wicaraplusapp/therapy_local_db.dart';
import 'package:wicaraplusapp/therapy_progress_service.dart';

class ERaporPage extends StatefulWidget {
  const ERaporPage({super.key});

  @override
  State<ERaporPage> createState() => _ERaporPageState();
}

class _ERaporPageState extends State<ERaporPage> {
  final TherapyProgressService progressService = TherapyProgressService();
  final ConnectivityService _connectivity = ConnectivityService.instance;
  bool isSyncing = false;

  @override
  void initState() {
    super.initState();
    _connectivity.addListener(_onConnectivityChanged);
    _connectivity.startMonitoring();
  }

  @override
  void dispose() {
    _connectivity.removeListener(_onConnectivityChanged);
    _connectivity.stopMonitoring();
    super.dispose();
  }

  void _onConnectivityChanged() {
    if (mounted) setState(() {});
  }

  User? get _safeCurrentUser {
    if (Firebase.apps.isEmpty) return null;
    try {
      return FirebaseAuth.instance.currentUser;
    } catch (_) {
      return null;
    }
  }

  Future<void> handleManualSync() async {
    final user = _safeCurrentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Mode Tamu (Lokal): Masuk ke akun Anda terlebih dahulu untuk menyinkronkan data ke cloud.',
          ),
          duration: Duration(seconds: 3),
        ),
      );
      return;
    }

    setState(() {
      isSyncing = true;
    });

    try {
      final count = await progressService.syncAttempts(user.uid);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count > 0
                ? 'Sinkronisasi berhasil! $count latihan diunggah ke cloud.'
                : 'Data E-Rapor sudah mutakhir.',
          ),
          backgroundColor: Colors.teal,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Sinkronisasi ditunda (mode luring): $e'),
          backgroundColor: Colors.blueGrey,
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          isSyncing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _safeCurrentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('E-Rapor Terapi'),
        actions: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(right: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _connectivity.isOnline
                    ? Colors.green.shade600
                    : Colors.orange.shade700,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                _connectivity.isOnline ? 'Daring' : 'Luring',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
          if (isSyncing)
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.sync_rounded),
              tooltip: 'Sinkronkan data ke cloud',
              onPressed: handleManualSync,
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: handleManualSync,
        child: StreamBuilder<List<TherapyAttempt>>(
          stream: progressService.watchAttempts(user?.uid),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final allAttempts = snapshot.data ?? [];
            final cutoff = DateTime.now().subtract(const Duration(days: 30));
            final attempts = allAttempts
                .where((attempt) => !attempt.recordedAt.isBefore(cutoff))
                .toList();

            return _ReportContent(
              attempts: attempts,
              isGuest: user == null,
              isOnline: _connectivity.isOnline,
              onRetryConnection: () => _connectivity.checkNow(),
              onSignInPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const LoginPage()),
                );
                setState(() {});
              },
              onSyncPressed: handleManualSync,
            );
          },
        ),
      ),
    );
  }
}

class _ReportContent extends StatelessWidget {
  const _ReportContent({
    required this.attempts,
    required this.isGuest,
    required this.isOnline,
    required this.onRetryConnection,
    required this.onSignInPressed,
    required this.onSyncPressed,
  });

  final List<TherapyAttempt> attempts;
  final bool isGuest;
  final bool isOnline;
  final VoidCallback onRetryConnection;
  final VoidCallback onSignInPressed;
  final VoidCallback onSyncPressed;

  @override
  Widget build(BuildContext context) {
    final correctCount = attempts.where((attempt) => attempt.isCorrect).length;
    final accuracy = attempts.isEmpty ? 0.0 : correctCount / attempts.length;
    final categoryCounts = <String, List<TherapyAttempt>>{};
    for (final attempt in attempts) {
      categoryCounts.putIfAbsent(attempt.category, () => []).add(attempt);
    }
    final sortedCategories = categoryCounts.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));

    final unsyncedCount = attempts.where((a) => !a.isSynced).length;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        // Banner Status Mode Daring / Luring
        if (!isOnline)
          _DeviceOfflineBanner(
            unsyncedCount: unsyncedCount,
            onRetryPressed: onRetryConnection,
          )
        else if (isGuest)
          _GuestOfflineBanner(onSignInPressed: onSignInPressed)
        else if (unsyncedCount > 0)
          _UnsyncedBanner(
            unsyncedCount: unsyncedCount,
            onSyncPressed: onSyncPressed,
          )
        else
          _OnlineSyncedBanner(),

        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.blue.shade50,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: Colors.blue),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Ringkasan ini berdasarkan jawaban latihan di aplikasi selama 30 hari terakhir. '
                  'Hasilnya bukan diagnosis atau penilaian klinis.',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _SummaryCard(
                title: 'Jawaban latihan',
                value: '${attempts.length}',
                icon: Icons.assignment_turned_in_outlined,
                color: Colors.blue,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _SummaryCard(
                title: 'Ketepatan',
                value: attempts.isEmpty ? '-' : '${(accuracy * 100).round()}%',
                icon: Icons.track_changes,
                color: Colors.teal,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _SummaryCard(
                title: 'Kategori dilatih',
                value: '${categoryCounts.length}',
                icon: Icons.category_outlined,
                color: Colors.deepPurple,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _SummaryCard(
                title: 'Hari latihan',
                value: '${activeDays(attempts)}',
                icon: Icons.calendar_month_outlined,
                color: Colors.orange,
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        const Text(
          'Aktivitas 7 hari terakhir',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        _WeeklyActivityChart(attempts: attempts),
        const SizedBox(height: 24),
        const Text(
          'Perkembangan per kategori',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (sortedCategories.isEmpty)
          const _EmptyReportMessage()
        else
          ...sortedCategories.map((entry) {
            final total = entry.value.length;
            final correct = entry.value
                .where((attempt) => attempt.isCorrect)
                .length;
            final rate = total == 0 ? 0.0 : correct / total;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry.key,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text('$correct/$total benar'),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: rate,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Riwayat latihan',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            if (attempts.isNotEmpty)
              Text(
                '${attempts.length} catatan',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
          ],
        ),
        SizedBox(height: 8),
        if (attempts.isEmpty)
          const _EmptyReportMessage()
        else
          ...attempts.take(30).map(
                (attempt) => Card(
                  elevation: 0.5,
                  margin: const EdgeInsets.only(bottom: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: ListTile(
                    leading: Icon(
                      attempt.isCorrect
                          ? Icons.check_circle
                          : Icons.replay_circle_filled,
                      color: attempt.isCorrect ? Colors.green : Colors.orange,
                    ),
                    title: Text(attempt.activity),
                    subtitle: Text(
                      '${attempt.therapyType} • ${attempt.category} • '
                      '${_formatDate(attempt.recordedAt)}',
                    ),
                    trailing: Text(attempt.isCorrect ? 'Benar' : 'Coba lagi'),
                  ),
                ),
              ),
      ],
    );
  }

  int activeDays(List<TherapyAttempt> attempts) {
    return attempts
        .map((attempt) {
          final date = attempt.recordedAt;
          return DateTime(date.year, date.month, date.day);
        })
        .toSet()
        .length;
  }
}

class _GuestOfflineBanner extends StatelessWidget {
  const _GuestOfflineBanner({required this.onSignInPressed});

  final VoidCallback onSignInPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.shade200),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, color: Colors.orange.shade800),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mode Tamu • Penyimpanan Lokal',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Colors.orange.shade900,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Hasil latihan tersimpan di perangkat ini. Masuk akun untuk mencadangkan & sinkronisasi ke cloud.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onSignInPressed,
            style: TextButton.styleFrom(
              foregroundColor: Colors.orange.shade900,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: const Text('Masuk'),
          ),
        ],
      ),
    );
  }
}

class _UnsyncedBanner extends StatelessWidget {
  const _UnsyncedBanner({
    required this.unsyncedCount,
    required this.onSyncPressed,
  });

  final int unsyncedCount;
  final VoidCallback onSyncPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber.shade300),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_upload_outlined, color: Colors.amber.shade900),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Data Tersimpan Luring',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Colors.amber.shade900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$unsyncedCount latihan belum disinkronkan ke cloud.',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: onSyncPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.amber.shade700,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Sinkron', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _OnlineSyncedBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.green.shade200),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_done_rounded, color: Colors.green.shade700, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Mode Daring Aktif • Data tersimpan lokal & cloud tersinkronisasi.',
              style: TextStyle(
                fontSize: 12,
                color: Colors.green.shade800,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceOfflineBanner extends StatelessWidget {
  const _DeviceOfflineBanner({
    required this.unsyncedCount,
    required this.onRetryPressed,
  });

  final int unsyncedCount;
  final VoidCallback onRetryPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange.shade200),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, color: Colors.orange.shade800),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mode Luring (Tanpa Internet)',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Colors.orange.shade900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  unsyncedCount > 0
                      ? '$unsyncedCount latihan tersimpan aman di perangkat dan akan disinkronkan otomatis saat daring.'
                      : 'Seluruh progres terapi tersimpan aman di perangkat ini.',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onRetryPressed,
            style: TextButton.styleFrom(
              foregroundColor: Colors.orange.shade900,
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: const Text('Cek'),
          ),
        ],
      ),
    );
  }
}

class _WeeklyActivityChart extends StatelessWidget {
  const _WeeklyActivityChart({required this.attempts});

  final List<TherapyAttempt> attempts;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final days = List.generate(
      7,
      (index) => DateTime(
        today.year,
        today.month,
        today.day,
      ).subtract(Duration(days: 6 - index)),
    );

    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: days.map((day) {
          final count = attempts.where((attempt) {
            final date = attempt.recordedAt;
            return date.year == day.year &&
                date.month == day.month &&
                date.day == day.day;
          }).length;
          final maxCount = days
              .map(
                (candidate) => attempts.where((attempt) {
                  final date = attempt.recordedAt;
                  return date.year == candidate.year &&
                      date.month == candidate.month &&
                      date.day == candidate.day;
                }).length,
              )
              .fold<int>(0, (max, value) => value > max ? value : max);
          final barHeight = maxCount == 0 ? 0.0 : 90.0 * count / maxCount;

          return Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text('$count', style: const TextStyle(fontSize: 11)),
                const SizedBox(height: 4),
                Container(
                  height: barHeight == 0 ? 4 : barHeight,
                  width: 20,
                  decoration: BoxDecoration(
                    color: Colors.teal,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${day.day}/${day.month}',
                  style: const TextStyle(fontSize: 10),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 8),
            Text(
              value,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            Text(title, style: const TextStyle(color: Colors.black54)),
          ],
        ),
      ),
    );
  }
}

class _EmptyReportMessage extends StatelessWidget {
  const _EmptyReportMessage();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Row(
        children: [
          Icon(Icons.notes_rounded, color: Colors.grey),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Belum ada hasil latihan dalam 30 hari terakhir. Latihan di Terapi Wicara atau Terapi Bermain akan otomatis tercatat di sini, bahkan saat luring (tanpa internet).',
              style: TextStyle(fontSize: 13, color: Colors.black87),
            ),
          ),
        ],
      ),
    );
  }
}

String _formatDate(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '$day/$month/${date.year} $hour:$minute';
}
