import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../models/admin_tracking_models.dart';
import '../../services/sos_intent.dart';
import '../../services/travel_api.dart';

/// Status SOS yang sah menurut backend (`SosReport::STATUSES`).
const Set<String> kSosStatuses = {'received', 'acknowledged', 'resolved'};

String sosStatusLabel(String status) {
  switch (status) {
    case 'received':
      return 'Diterima server';
    case 'acknowledged':
      return 'Ditanggapi petugas';
    case 'resolved':
      return 'Selesai';
    default:
      return 'Status tidak dikenal';
  }
}

String sosStatusExplanation(String status) {
  switch (status) {
    case 'received':
      return 'Laporan sudah masuk ke server. Petugas belum tentu sudah menanggapi.';
    case 'acknowledged':
      return 'Petugas sudah menanggapi laporan ini.';
    case 'resolved':
      return 'Laporan sudah diselesaikan petugas.';
    default:
      return 'Status dari server belum dikenali aplikasi ini.';
  }
}

/// Label status SOS yang sadar konteks pembatalan.
///
/// `status == resolved` saja TIDAK berarti dibatalkan: petugas bisa
/// menyelesaikannya. Pembatalan dikenali dari `handling.updates[]`
/// (`action == "cancel"` oleh aktor jemaah) dan dicek bersama
/// `acknowledged_at` agar tidak mengklaim petugas merespons bila jemaah
/// membatalkan sebelum acknowledge.
String sosReportStatusLabel(AdminSosAlert report) {
  if (report.cancelledByReporter) {
    return report.acknowledgedByOfficer
        ? 'Ditanggapi petugas, lalu dibatalkan oleh jemaah'
        : 'Dibatalkan oleh jemaah';
  }
  return sosStatusLabel(report.status);
}

String sosReportStatusExplanation(AdminSosAlert report) {
  if (report.cancelledByReporter) {
    return report.acknowledgedByOfficer
        ? 'Petugas sempat menanggapi, lalu jemaah membatalkan laporannya sendiri.'
        : 'Jemaah membatalkan laporannya sendiri. Petugas belum menanggapi.';
  }
  return sosStatusExplanation(report.status);
}

IconData sosReportStatusIcon(AdminSosAlert report) {
  if (report.cancelledByReporter) return Icons.cancel_outlined;
  return sosStatusIcon(report.status);
}

Color sosReportStatusColor(AdminSosAlert report) {
  if (report.cancelledByReporter) return const Color(0xFF64748B);
  return sosStatusColor(report.status);
}

/// Ikon yang membedakan "baru diterima server" dari "sudah ditanggapi" dan
/// "selesai". Jangan memakai satu ikon merah untuk ketiga keadaan.
IconData sosStatusIcon(String status) {
  switch (status) {
    case 'received':
      return Icons.mark_email_unread_outlined;
    case 'acknowledged':
      return Icons.support_agent;
    case 'resolved':
      return Icons.check_circle;
    default:
      return Icons.help_outline;
  }
}

Color sosStatusColor(String status) {
  switch (status) {
    case 'received':
      return const Color(0xFFB45309); // amber tua: belum ditanggapi
    case 'acknowledged':
      return const Color(0xFF1D4ED8); // biru: sedang ditangani
    case 'resolved':
      return const Color(0xFF15803D); // hijau: selesai
    default:
      return const Color(0xFF64748B);
  }
}

/// Daftar laporan SOS untuk petugas/admin. Server yang menyaring menurut role;
/// kegagalan request TIDAK berubah menjadi daftar kosong.
class SosListPage extends StatefulWidget {
  const SosListPage({
    super.key,
    required this.api,
    this.title = 'Laporan SOS',
    this.initialStatusFilter,
    this.pollInterval,
  });

  final TravelApi api;
  final String title;

  /// Filter awal (mis. `received`). Null berarti semua status.
  final String? initialStatusFilter;

  /// Interval polling status dari server untuk petugas. Null berarti tidak
  /// polling (dipakai test yang tidak membutuhkan timer); pemanggil produksi
  /// mengirim interval (mis. 10 detik). Polling tidak pernah mengarang state:
  /// data yang ditampilkan selalu hasil `GET /sos` terakhir.
  final Duration? pollInterval;

  @override
  State<SosListPage> createState() => _SosListPageState();
}

class _SosListPageState extends State<SosListPage> {
  static const int _perPage = 20;

  bool _loading = true;
  String? _error;
  List<AdminSosAlert> _reports = const [];
  int _page = 1;
  bool _hasMore = true;
  bool _loadingMore = false;
  String? _pageError;
  String? _statusFilter;
  int _requestSeq = 0;
  Timer? _pollTimer;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    _statusFilter = widget.initialStatusFilter;
    _load();
    _startPolling();
  }

  @override
  void didUpdateWidget(covariant SosListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pollInterval != widget.pollInterval) {
      _startPolling();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    final interval = widget.pollInterval;
    if (interval == null) return;
    _pollTimer = Timer.periodic(interval, (_) => _pollFromServer());
  }

  /// Sinkronisasi status petugas dari server tanpa spinner penuh. Kegagalan
  /// jaringan tidak mengosongkan daftar dan tidak mengubah status apa pun.
  Future<void> _pollFromServer() async {
    if (_polling || _loading || _loadingMore) return;
    _polling = true;
    final seq = _requestSeq;
    final filter = _statusFilter;
    try {
      final raw = await widget.api.getSosReportsStrict(
        status: filter,
        page: 1,
        perPage: _perPage,
      );
      if (!mounted || seq != _requestSeq || filter != _statusFilter) return;
      final incoming = raw.map((e) => AdminSosAlert.fromJson(e)).toList();
      setState(() {
        _reports = incoming;
        _page = 1;
        _hasMore = incoming.length >= _perPage;
        _pageError = null;
      });
    } catch (_) {
      // Data terakhir yang sah dari server tetap ditampilkan; poll berikutnya
      // akan mencoba lagi. Jangan pernah menampilkan daftar kosong palsu.
    } finally {
      _polling = false;
    }
  }

  Future<void> _load({bool reset = true}) async {
    final seq = ++_requestSeq;
    setState(() {
      if (reset) {
        _loading = true;
        _error = null;
        _page = 1;
        _hasMore = true;
        _pageError = null;
      } else {
        _loadingMore = true;
        _pageError = null;
      }
    });
    try {
      final raw = await widget.api.getSosReportsStrict(
        status: _statusFilter,
        page: reset ? 1 : _page + 1,
        perPage: _perPage,
      );
      if (!mounted || seq != _requestSeq) return;
      final incoming = raw.map((e) => AdminSosAlert.fromJson(e)).toList();
      setState(() {
        if (reset) {
          _reports = incoming;
          _page = 1;
        } else {
          final ids = _reports.map((r) => r.id).toSet();
          _reports = [
            ..._reports,
            ...incoming.where((r) => !ids.contains(r.id)),
          ];
          _page = _page + 1;
        }
        _hasMore = incoming.length >= _perPage;
        _loading = false;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted || seq != _requestSeq) return;
      final msg = e.statusCode == 401 || e.statusCode == 403
          ? 'Anda tidak punya akses ke laporan SOS ini.'
          : 'Laporan SOS gagal dimuat (${e.statusCode ?? 'jaringan'}).';
      setState(() {
        if (reset) {
          _loading = false;
          _error = msg;
        } else {
          _loadingMore = false;
          _pageError = msg; // data lama tetap tampil
        }
      });
    } catch (_) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        if (reset) {
          _loading = false;
          _error = 'Laporan SOS gagal dimuat. Periksa koneksi lalu coba lagi.';
        } else {
          _loadingMore = false;
          _pageError = 'Halaman berikutnya gagal dimuat.';
        }
      });
    }
  }

  void _setFilter(String? status) {
    if (_statusFilter == status) return;
    setState(() => _statusFilter = status);
    // Filter baru selalu mulai dari halaman 1 dan tidak boleh mencampur hasil
    // filter lama dengan halaman berikutnya.
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          _buildFilterBar(),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    const filters = <(String?, String)>[
      (null, 'Semua'),
      ('received', 'Diterima'),
      ('acknowledged', 'Ditanggapi'),
      ('resolved', 'Selesai'),
    ];
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          for (final (value, label) in filters)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(label),
                selected: _statusFilter == value,
                onSelected: (_) => _setFilter(value),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 40),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Coba lagi')),
            ],
          ),
        ),
      );
    }
    if (_reports.isEmpty) {
      return Center(
        child: Text(
          _statusFilter == null
              ? 'Belum ada laporan SOS.'
              : 'Tidak ada laporan SOS dengan status ini.',
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        itemCount: _reports.length + ((_hasMore || _pageError != null) ? 1 : 0),
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, i) {
          if (i == _reports.length) {
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  if (_pageError != null) ...[
                    Text(_pageError!, style: const TextStyle(color: Colors.red)),
                    const SizedBox(height: 8),
                  ],
                  if (_loadingMore)
                    const CircularProgressIndicator()
                  else if (_hasMore)
                    OutlinedButton(
                      onPressed: () => _load(reset: false),
                      child: const Text('Muat lebih banyak'),
                    ),
                ],
              ),
            );
          }
          final r = _reports[i];
          return ListTile(
            leading: Icon(
              sosReportStatusIcon(r),
              color: sosReportStatusColor(r),
            ),
            title: Text('${r.jemaahName} · ${r.groupName}'),
            subtitle: Text(
              '${r.timeAgo} · ${sosReportStatusLabel(r)}'
              '${r.latitude == null ? ' · lokasi tidak tersedia' : ''}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final changed = await showSosHandlingSheet(
                context,
                api: widget.api,
                report: r,
              );
              if (changed == true) _load();
            },
          );
        },
      ),
    );
  }
}

/// Lembar penanganan satu laporan. Hanya status yang benar-benar di-ACK server
/// yang ditampilkan sebagai berubah; 409 memicu muat ulang, bukan paksaan lokal.
Future<bool?> showSosHandlingSheet(
  BuildContext context, {
  required TravelApi api,
  required AdminSosAlert report,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _SosHandlingSheet(api: api, report: report),
  );
}

class _SosHandlingSheet extends StatefulWidget {
  const _SosHandlingSheet({required this.api, required this.report});

  final TravelApi api;
  final AdminSosAlert report;

  @override
  State<_SosHandlingSheet> createState() => _SosHandlingSheetState();
}

class _SosHandlingSheetState extends State<_SosHandlingSheet> {
  late String _status = widget.report.status;
  bool _busy = false;
  bool _conflict = false;
  String? _error;

  Future<void> _act(String action, String expected) async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(action == 'acknowledge' ? 'Tangani laporan?' : 'Selesaikan laporan?'),
        content: Text(action == 'acknowledge'
            ? 'Laporan akan ditandai sudah ditanggapi petugas.'
            : 'Laporan akan ditandai selesai.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ya')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.handleSosReport(
        widget.report.id,
        action: action,
        expectedStatus: expected,
      );
      if (!mounted) return;
      final serverStatus = result['status'];
      if (serverStatus is! String || !kSosStatuses.contains(serverStatus)) {
        setState(() {
          _busy = false;
          _error = 'Respons server tidak memuat status terbaru. '
              'Muat ulang untuk melihat keadaan sebenarnya.';
        });
        return;
      }
      setState(() {
        _busy = false;
        _status = serverStatus;
      });
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _conflict = e.statusCode == 409;
        _error = e.statusCode == 409
            ? 'Laporan sudah diubah petugas lain. Muat ulang untuk melihat status terbaru.'
            : e.statusCode == 401 || e.statusCode == 403
                ? 'Anda tidak berhak mengubah laporan ini.'
                : 'Perubahan gagal disimpan (${e.statusCode ?? 'jaringan'}).';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Perubahan gagal disimpan. Periksa koneksi lalu coba lagi.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    final canAck = _status == 'received';
    final canResolve = _status == 'acknowledged';
    final label = _status == widget.report.status
        ? sosReportStatusLabel(widget.report)
        : sosStatusLabel(_status);
    final explanation = _status == widget.report.status
        ? sosReportStatusExplanation(widget.report)
        : sosStatusExplanation(_status);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('SOS · ${r.jemaahName}',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text('${r.groupName} · ${r.timeAgo}'),
            const SizedBox(height: 8),
            Text('Lokasi: ${r.latitude == null ? 'tidak tersedia' : r.locationText}'),
            const SizedBox(height: 8),
            Text(label,
                style: Theme.of(context).textTheme.titleMedium),
            Text(explanation,
                style: Theme.of(context).textTheme.bodySmall),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.red)),
              if (_conflict)
                TextButton(
                  onPressed: _busy ? null : () => Navigator.pop(context, true),
                  child: const Text('Muat ulang data'),
                ),
            ],
            const SizedBox(height: 16),
            if (canAck || canResolve)
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy
                          ? null
                          : () => canAck
                              ? _act('acknowledge', 'received')
                              : _act('resolve', 'acknowledged'),
                      child: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(canAck ? 'Tangani' : 'Selesaikan'),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}


/// Tombol aksi cepat di dalam popup SOS petugas. Hanya status yang di-ACK
/// server yang ditampilkan berubah; 409 menampilkan konflik.
class SosHandlingActions extends StatefulWidget {
  const SosHandlingActions({
    super.key,
    required this.api,
    required this.report,
    this.onConflict,
    this.onUpdated,
  });

  final TravelApi api;
  final AdminSosAlert report;

  /// Dipanggil saat server menjawab 409 agar pemanggil memuat ulang data.
  final VoidCallback? onConflict;

  /// Dipanggil setelah server mengonfirmasi status baru (bukan sebelum), agar
  /// pemanggil me-refresh daftar/alert dari server.
  final VoidCallback? onUpdated;

  @override
  State<SosHandlingActions> createState() => _SosHandlingActionsState();
}

class _SosHandlingActionsState extends State<SosHandlingActions> {
  bool _busy = false;
  String? _error;
  String? _serverStatus;

  Future<void> _run(String action, String expected) async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(action == 'acknowledge' ? 'Tangani laporan?' : 'Selesaikan laporan?'),
        content: const Text('Status laporan akan diperbarui sesuai respons server.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ya')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.handleSosReport(
        widget.report.id,
        action: action,
        expectedStatus: expected,
      );
      if (!mounted) return;
      final serverStatus = result['status'];
      if (serverStatus is! String || !kSosStatuses.contains(serverStatus)) {
        setState(() {
          _busy = false;
          _error = 'Respons server tidak memuat status terbaru. '
              'Muat ulang daftar untuk melihat keadaan sebenarnya.';
        });
        widget.onConflict?.call();
        return;
      }
      setState(() {
        _busy = false;
        _serverStatus = serverStatus;
      });
      widget.onUpdated?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Status laporan diperbarui server: ${sosStatusLabel(serverStatus)}.',
          ),
        ),
      );
      Navigator.of(context, rootNavigator: true).maybePop();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.statusCode == 409
            ? 'Laporan sudah diubah petugas lain. Muat ulang daftar.'
            : e.statusCode == 401 || e.statusCode == 403
                ? 'Anda tidak berhak mengubah laporan ini.'
                : 'Gagal menyimpan (${e.statusCode ?? 'jaringan'}).';
      });
      if (e.statusCode == 409) widget.onConflict?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Gagal menyimpan. Periksa koneksi lalu coba lagi.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _serverStatus ?? widget.report.status;
    final received = status == 'received';
    final acknowledged = status == 'acknowledged';
    if (!received && !acknowledged) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        SizedBox(
          height: 46,
          child: FilledButton(
            onPressed: _busy
                ? null
                : () => received
                    ? _run('acknowledge', 'received')
                    : _run('resolve', 'acknowledged'),
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(received ? 'Tangani Laporan' : 'Selesaikan Laporan'),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
        ],
      ],
    );
  }
}

/// Umur laporan SOS yang belum terkonfirmasi, dalam bahasa manusia.
String sosIntentAgeLabel(SosIntent intent, {DateTime? now}) {
  final age = (now ?? DateTime.now()).toUtc().difference(intent.createdAt.toUtc());
  if (age.isNegative || age.inMinutes < 1) return 'kurang dari 1 menit lalu';
  if (age.inMinutes < 60) return '${age.inMinutes} menit lalu';
  if (age.inHours < 24) return '${age.inHours} jam lalu';
  return '${age.inDays} hari lalu';
}

/// Tampilkan konfirmasi sebelum intent SOS lama dikirim ulang.
///
/// Hasil: `true` = pengguna memilih kirim ulang, `false` = pilih Abaikan,
/// `null` = sheet ditutup tanpa memilih (intent dibiarkan, bukan dikirim).
Future<bool?> confirmResumeSos(
  BuildContext context,
  SosIntent intent, {
  DateTime? now,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => SosResumeConfirmationSheet(intent: intent, now: now),
  );
}

/// Sheet konfirmasi eksplisit: tidak ada pengiriman SOS lama tanpa tap
/// "Kirim ulang SOS" dari pengguna.
class SosResumeConfirmationSheet extends StatelessWidget {
  const SosResumeConfirmationSheet({
    super.key,
    required this.intent,
    this.now,
  });

  final SosIntent intent;
  final DateTime? now;

  bool get _hasLocation {
    final location = intent.payload['location'];
    return location is Map &&
        location['latitude'] is num &&
        location['longitude'] is num;
  }

  @override
  Widget build(BuildContext context) {
    final reason = intent.payload['location_unavailable_reason'];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: Color(0xFFB3261E)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'SOS belum terkonfirmasi terkirim',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Ada laporan SOS yang dibuat ${sosIntentAgeLabel(intent, now: now)} '
              'dan belum dipastikan diterima server. Laporan TIDAK dikirim '
              'otomatis.',
            ),
            const SizedBox(height: 8),
            Text(
              _hasLocation
                  ? 'Lokasi GPS tercatat saat SOS dibuat.'
                  : 'Lokasi tidak tersedia saat SOS dibuat'
                      '${reason is String && reason.isNotEmpty ? ' ($reason)' : ''}.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            const Text(
              'Kirim ulang hanya jika keadaan darurat masih berlangsung. '
              'Jika sudah aman, pilih Abaikan.',
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Abaikan'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFB3261E),
                    ),
                    child: const Text('Kirim ulang SOS'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// A07 — Status SOS milik jemaah (MFE-024)
// ---------------------------------------------------------------------------

String sosDateTimeLabel(DateTime? dt) {
  if (dt == null) return 'waktu belum tersedia';
  final local = dt.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(local.day)}/${two(local.month)}/${local.year} '
      '${two(local.hour)}:${two(local.minute)}';
}

String sosLocationReasonLabel(String? reason) {
  switch (reason) {
    case 'permission_denied':
      return 'izin lokasi ditolak';
    case 'gps_disabled':
      return 'GPS tidak aktif';
    case 'timeout':
      return 'waktu mengambil lokasi habis';
    case 'unavailable':
      return 'lokasi tidak tersedia';
    default:
      return 'lokasi tidak tersedia';
  }
}

Map<String, dynamic> _sosMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, val) => MapEntry(key.toString(), val));
  }
  return const {};
}

DateTime? _sosParseTime(dynamic value) =>
    value is String ? DateTime.tryParse(value) : null;

/// Satu catatan perubahan penanganan petugas dari `handling.updates[]`.
class JemaahSosUpdate {
  const JemaahSosUpdate({
    required this.action,
    this.note,
    this.createdAt,
    this.actorName,
  });

  final String action;
  final String? note;
  final DateTime? createdAt;
  final String? actorName;

  bool get hasNote => note != null && note!.trim().isNotEmpty;

  String get actionLabel {
    switch (action) {
      case 'acknowledge':
        return 'Ditanggapi petugas';
      case 'resolve':
        return 'Diselesaikan petugas';
      default:
        return 'Pembaruan petugas';
    }
  }

  factory JemaahSosUpdate.fromJson(Map<String, dynamic> json) {
    final actor = _sosMap(json['actor']);
    final rawNote = json['note'];
    return JemaahSosUpdate(
      action: (json['action'] ?? '').toString(),
      note: rawNote is String && rawNote.trim().isNotEmpty
          ? rawNote.trim()
          : null,
      createdAt: _sosParseTime(json['created_at']),
      actorName: actor['name'] is String && (actor['name'] as String).isNotEmpty
          ? actor['name'] as String
          : null,
    );
  }
}

/// Laporan SOS milik jemaah dari `GET /sos` (kontrak `SosReportResource`).
///
/// Hanya field yang benar-benar dikirim server yang dibaca: `delivery`,
/// `handling` (waktu + catatan petugas), dan `location`/`group`. Tidak ada
/// status atau catatan yang dikarang saat field-nya kosong.
class JemaahSosReport {
  const JemaahSosReport({
    required this.id,
    required this.status,
    required this.message,
    required this.receivedAt,
    required this.acknowledgedAt,
    required this.resolvedAt,
    required this.locationAvailable,
    required this.locationUnavailableReason,
    required this.groupName,
    required this.updates,
  });

  final int id;
  final String status;
  final String message;
  final DateTime? receivedAt;
  final DateTime? acknowledgedAt;
  final DateTime? resolvedAt;
  final bool locationAvailable;
  final String? locationUnavailableReason;
  final String? groupName;
  final List<JemaahSosUpdate> updates;

  String get statusLabel => sosStatusLabel(status);
  String get statusExplanation => sosStatusExplanation(status);

  String get locationSummary {
    if (locationAvailable) return 'Lokasi terkirim';
    final reason = locationUnavailableReason;
    if (reason == null || reason.isEmpty) return 'Lokasi tidak tersedia';
    return 'Lokasi tidak tersedia (${sosLocationReasonLabel(reason)})';
  }

  List<JemaahSosUpdate> get notes =>
      updates.where((u) => u.hasNote).toList(growable: false);

  factory JemaahSosReport.fromJson(Map<String, dynamic> json) {
    final delivery = _sosMap(json['delivery']);
    final handling = _sosMap(json['handling']);
    final location = _sosMap(json['location']);
    final group = _sosMap(json['group']);
    final rawUpdates = handling['updates'];
    final updates = <JemaahSosUpdate>[];
    if (rawUpdates is List) {
      for (final raw in rawUpdates) {
        if (raw is Map) {
          final parsed = JemaahSosUpdate.fromJson(_sosMap(raw));
          if (parsed.action.isNotEmpty || parsed.hasNote) updates.add(parsed);
        }
      }
    }
    final rawGroupName =
        group['group_name'] ?? group['departure_group'] ?? group['package'];
    final groupName = rawGroupName is String ? rawGroupName.trim() : '';
    return JemaahSosReport(
      id: (json['id'] as num?)?.toInt() ?? 0,
      status: (json['status'] ?? 'received').toString(),
      message: (json['message'] ?? '').toString().trim(),
      receivedAt: _sosParseTime(delivery['received_at']),
      acknowledgedAt: _sosParseTime(handling['acknowledged_at']),
      resolvedAt: _sosParseTime(handling['resolved_at']),
      locationAvailable: location['available'] == true,
      locationUnavailableReason: location['unavailable_reason'] is String
          ? location['unavailable_reason'] as String
          : null,
      groupName: groupName.isEmpty ? null : groupName,
      updates: List.unmodifiable(updates),
    );
  }
}

/// Parse satu baris `GET /sos` sebagai laporan jemaah.
///
/// Server sudah menyaring laporan milik pelapor; sebagai pengaman tambahan,
/// baris yang membawa `reporter.id` milik akun lain dibuang.
JemaahSosReport? parseJemaahSosReport(
  Map<String, dynamic> json, {
  int? currentUserId,
}) {
  final reporter = _sosMap(json['reporter']);
  final reporterId = (reporter['id'] as num?)?.toInt();
  if (reporterId != null &&
      currentUserId != null &&
      reporterId != currentUserId) {
    return null;
  }
  return JemaahSosReport.fromJson(json);
}

/// Halaman status laporan SOS untuk jemaah: daftar laporan milik sendiri
/// (server menyaring menurut role) dengan status received/acknowledged/resolved,
/// waktu, catatan petugas bila ada, tombol muat ulang, serta empty/error state.
class SosStatusPage extends StatefulWidget {
  const SosStatusPage({super.key, required this.api});

  final TravelApi api;

  @override
  State<SosStatusPage> createState() => _SosStatusPageState();
}

class _SosStatusPageState extends State<SosStatusPage> {
  static const int _perPage = 20;

  bool _loading = true;
  String? _error;
  List<JemaahSosReport> _reports = const [];
  int _requestSeq = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final seq = ++_requestSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = <Map<String, dynamic>>[];
      var page = 1;
      while (true) {
        final incoming = await widget.api.getSosReports(
          page: page,
          perPage: _perPage,
        );
        rows.addAll(incoming);
        if (incoming.length < _perPage || page >= 20) break;
        page++;
      }
      if (!mounted || seq != _requestSeq) return;
      final currentUserId = TravelApi.currentUser?.id;
      final parsed = <JemaahSosReport>[];
      for (final raw in rows) {
        final report = parseJemaahSosReport(raw, currentUserId: currentUserId);
        if (report != null) parsed.add(report);
      }
      setState(() {
        _reports = parsed;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted || seq != _requestSeq) return;
      final msg = e.statusCode == 401 || e.statusCode == 403
          ? 'Anda tidak punya akses ke laporan SOS ini.'
          : 'Status SOS gagal dimuat (${e.statusCode ?? 'jaringan'}).';
      setState(() {
        _loading = false;
        _error = msg;
      });
    } catch (_) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _loading = false;
        _error =
            'Status SOS gagal dimuat. Periksa koneksi lalu coba lagi.';
      });
    }
  }

  void _showDetail(JemaahSosReport report) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _JemaahSosDetailSheet(report: report),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Status SOS Saya'),
        actions: [
          IconButton(
            key: const Key('sos-status-refresh'),
            tooltip: 'Muat ulang status',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading && _reports.isEmpty && _error == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final children = <Widget>[];
    if (_loading) {
      children.add(const Padding(
        padding: EdgeInsets.only(bottom: 8),
        child: LinearProgressIndicator(),
      ));
    }
    if (_error != null) {
      children.add(_buildError());
    }
    if (_reports.isEmpty && _error == null) {
      children.add(_buildEmpty());
    } else {
      children.addAll(_reports.map(_buildReportCard));
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: children,
    );
  }

  Widget _buildError() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          const Icon(Icons.cloud_off, size: 40, color: Color(0xFF94A3B8)),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('sos-status-retry'),
            onPressed: _loading ? null : _load,
            child: const Text('Coba lagi'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 64, horizontal: 16),
      child: Column(
        children: [
          Icon(Icons.inbox_outlined, size: 46, color: Color(0xFF94A3B8)),
          SizedBox(height: 12),
          Text(
            'Belum ada laporan SOS.',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          SizedBox(height: 4),
          Text(
            'Laporan darurat yang Anda kirim akan muncul di sini.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }

  Widget _buildReportCard(JemaahSosReport report) {
    final color = sosStatusColor(report.status);
    return Card(
      key: Key('sos-status-card-${report.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _showDetail(report),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(sosStatusIcon(report.status), color: color),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      report.statusLabel,
                      style: TextStyle(fontWeight: FontWeight.w700, color: color),
                    ),
                  ),
                  Text(
                    '#${report.id}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                report.statusExplanation,
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 8),
              _SosInfoRow(
                label: 'Dilaporkan',
                value: sosDateTimeLabel(report.receivedAt),
              ),
              if (report.acknowledgedAt != null)
                _SosInfoRow(
                  label: 'Ditanggapi',
                  value: sosDateTimeLabel(report.acknowledgedAt),
                ),
              if (report.resolvedAt != null)
                _SosInfoRow(
                  label: 'Selesai',
                  value: sosDateTimeLabel(report.resolvedAt),
                ),
              for (final note in report.notes) _SosNoteBlock(update: note),
              const SizedBox(height: 4),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'Lihat detail',
                  style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SosInfoRow extends StatelessWidget {
  const _SosInfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 86,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _SosNoteBlock extends StatelessWidget {
  const _SosNoteBlock({required this.update});

  final JemaahSosUpdate update;

  @override
  Widget build(BuildContext context) {
    final meta = <String>[
      if (update.actorName != null) update.actorName!,
      sosDateTimeLabel(update.createdAt),
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Catatan petugas',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Color(0xFF475569),
            ),
          ),
          const SizedBox(height: 4),
          Text(update.note ?? '', style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 4),
          Text(
            meta,
            style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
          ),
        ],
      ),
    );
  }
}

class _JemaahSosDetailSheet extends StatelessWidget {
  const _JemaahSosDetailSheet({required this.report});

  final JemaahSosReport report;

  @override
  Widget build(BuildContext context) {
    final color = sosStatusColor(report.status);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Detail Laporan SOS #${report.id}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(sosStatusIcon(report.status), color: color),
                  const SizedBox(width: 8),
                  Text(
                    report.statusLabel,
                    style: TextStyle(fontWeight: FontWeight.w700, color: color),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                report.statusExplanation,
                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 10),
              _SosInfoRow(
                label: 'Dilaporkan',
                value: sosDateTimeLabel(report.receivedAt),
              ),
              if (report.acknowledgedAt != null)
                _SosInfoRow(
                  label: 'Ditanggapi',
                  value: sosDateTimeLabel(report.acknowledgedAt),
                ),
              if (report.resolvedAt != null)
                _SosInfoRow(
                  label: 'Selesai',
                  value: sosDateTimeLabel(report.resolvedAt),
                ),
              _SosInfoRow(label: 'Lokasi', value: report.locationSummary),
              if (report.groupName != null)
                _SosInfoRow(label: 'Rombongan', value: report.groupName!),
              if (report.message.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'Pesan',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 4),
                Text(report.message),
              ],
              if (report.updates.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text(
                  'Riwayat penanganan',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF475569),
                  ),
                ),
                for (final update in report.updates)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          update.actionLabel,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          [
                            if (update.actorName != null) update.actorName!,
                            sosDateTimeLabel(update.createdAt),
                          ].join(' · '),
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              for (final note in report.notes) _SosNoteBlock(update: note),
            ],
          ),
        ),
      ),
    );
  }
}
