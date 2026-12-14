import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/location_tracking_service.dart';

/// Ambang batas status "Live": fix lokasi hanya dianggap live bila umurnya
/// kurang dari 60 detik. Data yang lebih tua harus terbaca sebagai
/// "Lokasi terakhir · X" agar label live tidak bertentangan dengan usia data.
const Duration kLiveFixThreshold = Duration(seconds: 60);

/// Label umur fix lokasi dari payload `last_location.updated_at`.
String formatFixAge(Duration age) {
  if (age.inSeconds < 60) return 'baru saja';
  if (age.inMinutes < 60) return '${age.inMinutes} menit lalu';
  if (age.inHours < 24) return '${age.inHours} jam lalu';
  return '${age.inDays} hari lalu';
}

bool isLiveFix({
  required bool hasLocation,
  required DateTime? fixAt,
  DateTime? now,
}) {
  if (!hasLocation || fixAt == null) return false;
  return (now ?? DateTime.now()).difference(fixAt) < kLiveFixThreshold;
}

/// Label status di sisi kanan kartu alamat.
String liveStatusLabel({
  required bool live,
  required DateTime? fixAt,
  DateTime? now,
}) {
  if (live) return 'Live Tracking';
  if (fixAt == null) return 'Menunggu lokasi';
  return 'Lokasi terakhir · ${formatFixAge((now ?? DateTime.now()).difference(fixAt))}';
}

/// Umur maksimum status server agar masih boleh mengalahkan observasi lokal.
const Duration kServerStateMaxAge = Duration(minutes: 2);

/// Menerjemahkan status layanan lokal dan `location_status.state` dari server
/// menjadi pesan gangguan.
///
/// Aturan (audit 4a093f8 / F-3):
/// - Observasi perangkat sendiri yang spesifik SELALU menang: layanan mati,
///   izin dicabut, gagal baca, atau sedang mencari fix tidak boleh dilaporkan
///   sebagai "GPS nonaktif" hanya karena server menyimpan status lama.
/// - Status server dipakai bila lokal tidak spesifik DAN statusnya masih segar
///   ([serverStateAt] dalam [serverStateMaxAge]). Tanpa timestamp, status
///   server tidak boleh menimpa observasi lokal.
String? locationIssueLabel({
  String? serverState,
  DateTime? serverStateAt,
  LocationTrackingState? deviceState,
  bool forSelf = false,
  DateTime? now,
}) {
  // Anggota lain: tidak ada observasi lokal, status server adalah satu-satunya
  // sumber (tetap ditampilkan walau sudah lama, karena itu keadaan terakhir
  // yang diketahui tentang perangkat mereka).
  if (!forSelf && serverState != null) {
    switch (serverState) {
      case 'gps_disabled':
        return 'GPS nonaktif';
      case 'acquisition_failed':
        return 'Lokasi gagal dibaca';
      case 'permission_denied':
        return 'Izin lokasi ditolak';
      case 'send_failed':
        return 'Lokasi belum terkirim ke server';
      default:
        return null;
    }
  }

  switch (deviceState) {
    case LocationTrackingState.gpsDisabled:
      return 'GPS nonaktif';
    case LocationTrackingState.permissionDenied:
      return 'Izin lokasi ditolak';
    case LocationTrackingState.failed:
      return 'Lokasi gagal dibaca';
    case LocationTrackingState.acquiring:
      // Sedang mencari fix: bukan gangguan, dan status server lama tidak
      // boleh menimpanya.
      return null;
    default:
      break;
  }

  final at = serverStateAt;
  final fresh = at != null &&
      (now ?? DateTime.now()).difference(at) < kServerStateMaxAge;
  // Tanpa timestamp kita tidak punya dasar menyebutnya basi; yang dilarang
  // adalah status yang JELAS lama mengalahkan observasi lokal yang lebih baru.
  if (at != null && !fresh) return null;

  switch (serverState) {
    case 'gps_disabled':
      return 'GPS nonaktif';
    case 'acquisition_failed':
      return 'Lokasi gagal dibaca';
    case 'permission_denied':
      return 'Izin lokasi ditolak';
    case 'send_failed':
      return 'Lokasi belum terkirim ke server';
    default:
      return null;
  }
}

/// Headline kartu alamat. Gangguan GPS selalu menang atas status lain supaya
/// UI berubah begitu GPS dimatikan, walau layanan lokal masih `running`.
///
/// Usia data TIDAK diulang di sini: label umur ada di [liveStatusLabel] agar
/// tidak muncul dua teks identik berdampingan.
String locationHeadline({
  required String? issue,
  required LocationTrackingState deviceState,
  required bool hasLocation,
  required bool live,
  required String address,
}) {
  if (issue != null) return issue;
  if (!hasLocation) {
    if (deviceState == LocationTrackingState.acquiring) return 'Mencari lokasi…';
    if (deviceState == LocationTrackingState.running) {
      return 'Menunggu lokasi diterima server';
    }
    return address.isEmpty ? 'Lokasi belum diketahui' : address;
  }
  if (live) return address.isEmpty ? 'Lokasi terbaru diterima' : address;
  return address.isEmpty ? 'Lokasi terakhir diterima' : address;
}

/// Membangun ulang subtree-nya tiap [interval] agar label umur lokasi ikut
/// menua tanpa me-rebuild seluruh halaman peta.
class PresenceTicker extends StatefulWidget {
  const PresenceTicker({
    super.key,
    required this.builder,
    this.interval = const Duration(seconds: 1),
    this.clock,
  });

  final Widget Function(BuildContext context, DateTime now) builder;
  final Duration interval;

  /// Sumber waktu yang bisa diganti pada test.
  final DateTime Function()? clock;

  @override
  State<PresenceTicker> createState() => _PresenceTickerState();
}

class _PresenceTickerState extends State<PresenceTicker> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _now = widget.clock?.call() ?? DateTime.now();
    _timer = Timer.periodic(widget.interval, (_) {
      if (!mounted) return;
      setState(() => _now = widget.clock?.call() ?? DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _now);
}
