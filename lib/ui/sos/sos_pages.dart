import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../models/admin_tracking_models.dart';
import '../../services/travel_api.dart';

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

/// Daftar laporan SOS untuk petugas/admin. Server yang menyaring menurut role;
/// kegagalan request TIDAK berubah menjadi daftar kosong.
class SosListPage extends StatefulWidget {
  const SosListPage({super.key, required this.api, this.title = 'Laporan SOS'});

  final TravelApi api;
  final String title;

  @override
  State<SosListPage> createState() => _SosListPageState();
}

class _SosListPageState extends State<SosListPage> {
  bool _loading = true;
  String? _error;
  List<AdminSosAlert> _reports = const [];
  int _page = 1;
  bool _hasMore = true;
  bool _loadingMore = false;
  String? _pageError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool reset = true}) async {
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
      final raw = await widget.api.getSosReportsStrict(page: reset ? 1 : _page + 1, perPage: 20);
      if (!mounted) return;
      final incoming = raw.map((e) => AdminSosAlert.fromJson(e)).toList();
      setState(() {
        if (reset) {
          _reports = incoming;
          _page = 1;
        } else {
          final ids = _reports.map((r) => r.id).toSet();
          _reports = [..._reports, ...incoming.where((r) => !ids.contains(r.id))];
          _page = _page + 1;
        }
        _hasMore = incoming.length >= 20;
        _loading = false;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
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
      if (!mounted) return;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: _buildBody(),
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
      return const Center(child: Text('Belum ada laporan SOS.'));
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
              r.status == 'resolved' ? Icons.check_circle : Icons.sos,
              color: r.status == 'resolved' ? Colors.green : Colors.red,
            ),
            title: Text('${r.jemaahName} · ${r.groupName}'),
            subtitle: Text(
              '${r.timeAgo} · ${sosStatusLabel(r.status)}'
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
      await widget.api.handleSosReport(
        widget.report.id,
        action: action,
        expectedStatus: expected,
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = action == 'acknowledge' ? 'acknowledged' : 'resolved';
      });
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _conflict = e.statusCode == 409;
        _error = e.statusCode == 409
            ? 'Laporan sudah diubah petugas lain. Data akan dimuat ulang.'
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
            Text(sosStatusLabel(_status),
                style: Theme.of(context).textTheme.titleMedium),
            Text(sosStatusExplanation(_status),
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
  const SosHandlingActions({super.key, required this.api, required this.report});

  final TravelApi api;
  final AdminSosAlert report;

  @override
  State<SosHandlingActions> createState() => _SosHandlingActionsState();
}

class _SosHandlingActionsState extends State<SosHandlingActions> {
  bool _busy = false;
  String? _error;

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
      await widget.api.handleSosReport(
        widget.report.id,
        action: action,
        expectedStatus: expected,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(action == 'acknowledge' ? 'Laporan ditandai ditanggapi.' : 'Laporan ditandai selesai.')),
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
    final received = widget.report.status == 'received';
    final acknowledged = widget.report.status == 'acknowledged';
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
