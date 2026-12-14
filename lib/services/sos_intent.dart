import 'dart:convert';

import '../core/api_client.dart';
import '../core/storage/app_storage.dart';
import 'travel_api.dart';

/// Satu niat SOS yang sudah dikirim (atau sedang dikirim) dan belum dipastikan
/// diterima server. Payload disimpan APA ADANYA supaya retry identik walau GPS
/// sudah berubah.
class SosIntent {
  const SosIntent({
    required this.key,
    required this.payload,
    required this.userId,
    required this.createdAt,
  });

  final String key;
  final Map<String, dynamic> payload;
  final int userId;
  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
        'key': key,
        'payload': payload,
        'userId': userId,
        'createdAt': createdAt.toUtc().toIso8601String(),
      };

  static SosIntent? fromJson(Map<String, dynamic> json) {
    final key = json['key'];
    final payload = json['payload'];
    final userId = json['userId'];
    if (key is! String || key.isEmpty) return null;
    if (payload is! Map) return null;
    if (userId is! int) return null;
    return SosIntent(
      key: key,
      payload: payload.cast<String, dynamic>(),
      userId: userId,
      createdAt: DateTime.tryParse('${json['createdAt']}') ?? DateTime.now().toUtc(),
    );
  }
}

/// Penyimpanan pending intent, terikat ke user id agar laporan milik akun A
/// tidak pernah terkirim atas nama akun B.
class SosIntentStore {
  SosIntentStore([AppStorage? storage]) : _storage = storage ?? AppStorage.instance;

  final AppStorage _storage;

  static const String _prefix = 'sos_pending_intent_v1';

  String _keyFor(int userId) => '$_prefix.$userId';

  SosIntent? load(int userId) {
    final raw = _storage.get(_keyFor(userId));
    if (raw == null || raw.isEmpty) return null;
    try {
      return SosIntent.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  void save(SosIntent intent) {
    _storage.set(_keyFor(intent.userId), jsonEncode(intent.toJson()));
  }

  void clear(int userId) => _storage.remove(_keyFor(userId));
}

enum SosSendStatus {
  sent,
  replayed,
  failed,
  conflict,
  rejected,
  expired,
  requiresConfirmation,
}

/// Kebijakan pengiriman ulang intent SOS.
///
/// SOS adalah keadaan darurat: intent lama TIDAK boleh terkirim diam-diam saat
/// aplikasi dibuka. Batas 15 menit dipilih karena:
/// - konteks darurat berumur > 15 menit sudah basi; lokasi dan pesan lama bisa
///   menyesatkan petugas yang menindaklanjuti;
/// - laporan lama semestinya sudah ditangani atau situasinya sudah berubah;
/// - pengguna tetap bisa mengirim laporan BARU dengan lokasi terkini.
///
/// Batas dapat dikonfigurasi lewat [maxResumeAge] agar bisa diuji atau
/// disesuaikan tanpa mengubah UI.
enum SosPendingDecision { none, needsConfirmation, stale }

class SosPendingPolicy {
  const SosPendingPolicy({this.maxResumeAge = defaultMaxResumeAge});

  static const Duration defaultMaxResumeAge = Duration(minutes: 15);

  final Duration maxResumeAge;

  SosPendingDecision decide(SosIntent? intent, {DateTime? now}) {
    if (intent == null) return SosPendingDecision.none;
    final age =
        (now ?? DateTime.now()).toUtc().difference(intent.createdAt.toUtc());
    // Jam perangkat mundur bukan alasan membuang laporan; tetap minta konfirmasi.
    if (age.isNegative) return SosPendingDecision.needsConfirmation;
    return age <= maxResumeAge
        ? SosPendingDecision.needsConfirmation
        : SosPendingDecision.stale;
  }
}

class SosSendOutcome {
  const SosSendOutcome(this.status, {this.key, this.message, this.report});
  final SosSendStatus status;
  final String? key;
  final String? message;
  final Map<String, dynamic>? report;

  bool get isSuccess =>
      status == SosSendStatus.sent || status == SosSendStatus.replayed;
}

/// Pengirim SOS dengan idempotensi lintas restart:
/// intent dipersistenkan sebelum request, retry memakai key+payload identik,
/// dan baru dihapus setelah server memberi kepastian (201/200).
class SosSender {
  SosSender(this._api, {SosIntentStore? store}) : _store = store ?? SosIntentStore();

  final TravelApi _api;
  final SosIntentStore _store;

  static String newKey() =>
      'sos-${DateTime.now().toUtc().microsecondsSinceEpoch}-${DateTime.now().microsecond}';

  /// Intent yang belum terkonfirmasi terkirim untuk [userId], bila ada.
  SosIntent? pendingFor(int userId) => _store.load(userId);

  /// Buang intent tertunda. Dipanggil hanya setelah pengguna memilih
  /// "Abaikan" atau saat intent terbukti basi.
  void discardPending(int userId) => _store.clear(userId);

  /// Lanjutkan intent yang tertunda (bila ada) tanpa mengambil posisi baru.
  ///
  /// Metode ini TIDAK boleh dipanggil otomatis saat aplikasi dibuka: UI wajib
  /// menampilkan konfirmasi lebih dulu. Sebagai pengaman lapis kedua, intent
  /// yang lebih tua dari [SosPendingPolicy.maxResumeAge] tidak dikirim dan
  /// dikembalikan sebagai [SosSendStatus.expired].
  Future<SosSendOutcome?> resumePending(
    int userId, {
    bool userConfirmed = false,
    SosPendingPolicy policy = const SosPendingPolicy(),
    DateTime? now,
  }) async {
    final pending = _store.load(userId);
    if (pending == null) return null;
    if (!userConfirmed) {
      // Pengaman lapis kedua: tanpa persetujuan eksplisit, tidak ada request.
      return SosSendOutcome(
        SosSendStatus.requiresConfirmation,
        key: pending.key,
        message:
            'Konfirmasi pengguna diperlukan sebelum mengirim ulang SOS lama.',
      );
    }
    if (policy.decide(pending, now: now) == SosPendingDecision.stale) {
      return SosSendOutcome(
        SosSendStatus.expired,
        key: pending.key,
        message:
            'SOS lama tidak dikirim ulang otomatis. Kirim laporan baru bila masih darurat.',
      );
    }
    return _send(pending);
  }

  Future<SosSendOutcome> send({
    required int userId,
    required String message,
    double? latitude,
    double? longitude,
    double? accuracyM,
    DateTime? locationRecordedAt,
    String? unavailableReason,
    SosPendingPolicy policy = const SosPendingPolicy(),
    DateTime? now,
  }) async {
    final pending = _store.load(userId);
    if (pending != null) {
      // Menekan tombol SOS adalah konfirmasi eksplisit: retry harus memakai
      // key+payload identik agar server tidak membuat laporan ganda.
      if (policy.decide(pending, now: now) ==
          SosPendingDecision.needsConfirmation) {
        return _send(pending);
      }
      // Intent basi tidak boleh dikirim diam-diam. Pengguna sedang menekan SOS
      // sekarang, jadi buat laporan baru dengan lokasi terkini.
      _store.clear(userId);
    }

    final hasFix = latitude != null &&
        longitude != null &&
        !(latitude == 0 && longitude == 0);
    final payload = <String, dynamic>{
      if (message.trim().isNotEmpty) 'message': message.trim(),
      if (hasFix)
        'location': <String, dynamic>{
          'latitude': latitude,
          'longitude': longitude,
          if (accuracyM != null && accuracyM >= 0) 'accuracy_m': accuracyM,
          'recorded_at': (locationRecordedAt ?? DateTime.now())
              .toUtc()
              .toIso8601String(),
        }
      else
        'location_unavailable_reason': unavailableReason ?? 'unavailable',
    };
    final intent = SosIntent(
      key: newKey(),
      payload: payload,
      userId: userId,
      createdAt: DateTime.now().toUtc(),
    );
    _store.save(intent);
    return _send(intent);
  }

  Future<SosSendOutcome> _send(SosIntent intent) async {
    try {
      final data = await _api.sendSosPayload(
        idempotencyKey: intent.key,
        payload: intent.payload,
      );
      _store.clear(intent.userId);
      final replayed = data['replayed'] == true;
      return SosSendOutcome(
        replayed ? SosSendStatus.replayed : SosSendStatus.sent,
        key: intent.key,
        report: data,
        message: data['status'] as String?,
      );
    } on ApiException catch (e) {
      switch (e.statusCode) {
        case 200:
          _store.clear(intent.userId);
          return SosSendOutcome(SosSendStatus.replayed, key: intent.key);
        case 201:
          _store.clear(intent.userId);
          return SosSendOutcome(SosSendStatus.sent, key: intent.key);
        case 409:
          // Konflik tidak membuktikan laporan tersimpan; pertahankan intent
          // supaya retry tetap memakai key+payload yang sama.
          return SosSendOutcome(SosSendStatus.conflict,
              key: intent.key, message: e.message);
        case 422:
          _store.clear(intent.userId); // payload tidak akan pernah valid
          return SosSendOutcome(SosSendStatus.rejected,
              key: intent.key, message: e.message);
        case 401:
          // Sesi habis: intent tetap ada agar bisa dikirim ulang setelah login.
          return SosSendOutcome(SosSendStatus.failed,
              key: intent.key,
              message: 'Sesi berakhir. Masuk ulang lalu kirim ulang SOS.');
        case 403:
          // Role tidak berhak mengirim SOS; retry dengan key yang sama tidak
          // akan pernah berhasil, jadi jangan tinggalkan intent hantu.
          _store.clear(intent.userId);
          return SosSendOutcome(SosSendStatus.failed,
              key: intent.key,
              message: 'Akun ini tidak berhak mengirim SOS.');
        default:
          final retry = e.retryAfterSeconds;
          return SosSendOutcome(SosSendStatus.failed,
              key: intent.key,
              message: retry == null
                  ? e.message
                  : '${e.message} Coba lagi dalam $retry detik.');
      }
    } catch (_) {
      // jaringan/timeout: intent tetap tersimpan untuk retry identik
      return SosSendOutcome(SosSendStatus.failed,
          key: intent.key,
          message:
              'SOS tersimpan di perangkat dan belum terkonfirmasi terkirim. Ketuk SOS lagi untuk mengirim ulang laporan yang sama.');
    }
  }
}
