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
