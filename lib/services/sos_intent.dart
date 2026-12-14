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

enum SosSendStatus { sent, replayed, failed, conflict, rejected }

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

  /// Lanjutkan intent yang tertunda (bila ada) tanpa mengambil posisi baru.
  Future<SosSendOutcome?> resumePending(int userId) async {
    final pending = _store.load(userId);
    if (pending == null) return null;
    return _send(pending);
  }

  Future<SosSendOutcome> send({
    required int userId,
    required String message,
    double? latitude,
    double? longitude,
    String? unavailableReason,
  }) async {
    final pending = _store.load(userId);
    if (pending != null) return _send(pending); // jangan buat intent baru

    final hasFix = latitude != null &&
        longitude != null &&
        !(latitude == 0 && longitude == 0);
    final payload = <String, dynamic>{
      if (message.trim().isNotEmpty) 'message': message.trim(),
      if (hasFix)
        'location': <String, dynamic>{
          'latitude': latitude,
          'longitude': longitude,
          'recorded_at': DateTime.now().toUtc().toIso8601String(),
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
      return SosSendOutcome(SosSendStatus.sent,
          key: intent.key, report: data, message: data['status'] as String?);
    } on ApiException catch (e) {
      switch (e.statusCode) {
        case 200:
          _store.clear(intent.userId);
          return SosSendOutcome(SosSendStatus.replayed, key: intent.key);
        case 201:
          _store.clear(intent.userId);
          return SosSendOutcome(SosSendStatus.sent, key: intent.key);
        case 409:
          return SosSendOutcome(SosSendStatus.conflict,
              key: intent.key, message: e.message);
        case 422:
          _store.clear(intent.userId); // payload tidak akan pernah valid
          return SosSendOutcome(SosSendStatus.rejected,
              key: intent.key, message: e.message);
        case 401:
        case 403:
          return SosSendOutcome(SosSendStatus.failed,
              key: intent.key, message: 'Sesi berakhir. Masuk ulang lalu coba lagi.');
        default:
          return SosSendOutcome(SosSendStatus.failed,
              key: intent.key, message: e.message);
      }
    } catch (_) {
      // jaringan/timeout: intent tetap tersimpan untuk retry identik
      return SosSendOutcome(SosSendStatus.failed,
          key: intent.key,
          message: 'SOS belum terkirim. Coba lagi dengan laporan yang sama.');
    }
  }
}
