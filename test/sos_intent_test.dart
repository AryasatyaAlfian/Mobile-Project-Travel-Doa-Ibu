import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/core/uuid.dart';
import 'package:mobile_project_doa_ibu/services/sos_intent.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';

class MemoryStorage implements AppStorage {
  final Map<String, String> _data = {};
  @override
  void clear() => _data.clear();
  @override
  Future<void> flush() async {}
  @override
  String? get(String key) => _data[key];
  @override
  Future<void> init() async {}
  @override
  void remove(String key) => _data.remove(key);
  @override
  void set(String key, String value) => _data[key] = value;
}

TravelApi _api(Future<http.Response> Function(http.Request) handler) => TravelApi(
      ApiClient(httpClient: MockClient(handler), baseUrl: 'https://staging.test/api/v1'),
    );

http.Response _ok([int code = 201]) => http.Response(
      jsonEncode({'data': {'id': 11, 'status': 'received'}}),
      code,
      headers: {'content-type': 'application/json'},
    );

void main() {
  test('timeout menyimpan intent; restart retry memakai key+payload identik', () async {
    final storage = MemoryStorage();
    final keys = <String>[];
    final bodies = <String>[];
    var attempt = 0;

    final api = _api((req) async {
      keys.add(req.headers['Idempotency-Key'] ?? req.headers['idempotency-key'] ?? '');
      bodies.add(req.body);
      attempt++;
      if (attempt == 1) throw Exception('timeout');
      return _ok();
    });

    final sender1 = SosSender(api, store: SosIntentStore(storage));
    final first = await sender1.send(
      userId: 7,
      message: 'Tolong bantu',
      latitude: -6.2,
      longitude: 106.8,
    );
    expect(first.isSuccess, isFalse);

    // "restart": instance baru, GPS berubah
    final sender2 = SosSender(api, store: SosIntentStore(storage));
    final second = await sender2.send(
      userId: 7,
      message: 'Pesan berbeda tidak boleh dipakai',
      latitude: -6.9,
      longitude: 107.9,
    );
    expect(second.isSuccess, isTrue);
    expect(keys.length, 2);
    expect(keys[0], keys[1]);
    expect(bodies[0], bodies[1]); // payload lama, bukan GPS baru
  });

  test('sukses menghapus intent', () async {
    final storage = MemoryStorage();
    final api = _api((_) async => _ok());
    final sender = SosSender(api, store: SosIntentStore(storage));
    await sender.send(userId: 3, message: 'x', latitude: 1, longitude: 2);
    expect(SosIntentStore(storage).load(3), isNull);
  });

  test('dua intent baru memakai UUID v4 berbeda; retry memakai key+payload identik',
      () async {
    final storage = MemoryStorage();
    final keys = <String>[];
    final bodies = <String>[];
    var failNext = false;
    final api = _api((req) async {
      keys.add(req.headers['Idempotency-Key'] ?? '');
      bodies.add(req.body);
      if (failNext) {
        failNext = false;
        throw Exception('offline');
      }
      return _ok();
    });
    final sender = SosSender(api, store: SosIntentStore(storage));

    final first = await sender.send(
      userId: 7,
      message: 'A',
      latitude: 1,
      longitude: 2,
    );
    expect(first.isSuccess, isTrue);
    expect(keys.single, matches(uuidV4Pattern));

    failNext = true;
    final failed = await sender.send(
      userId: 7,
      message: 'B',
      latitude: 3,
      longitude: 4,
    );
    expect(failed.isSuccess, isFalse);
    final retried = await sender.send(
      userId: 7,
      message: 'pesan baru tidak boleh dipakai saat retry',
      latitude: 9,
      longitude: 9,
    );
    expect(retried.isSuccess, isTrue);
    expect(keys.length, 3);
    expect(keys[1], matches(uuidV4Pattern));
    expect(keys[1], keys[2]);
    expect(keys[0], isNot(keys[1]));
    expect(bodies[1], bodies[2]);
  });

  test('422 menghapus intent (payload tidak akan valid)', () async {
    final storage = MemoryStorage();
    final api = _api((_) async => http.Response('{"message":"invalid"}', 422,
        headers: {'content-type': 'application/json'}));
    final sender = SosSender(api, store: SosIntentStore(storage));
    final out = await sender.send(userId: 3, message: 'x', latitude: 1, longitude: 2);
    expect(out.status, SosSendStatus.rejected);
    expect(SosIntentStore(storage).load(3), isNull);
  });

  test('intent akun A tidak dipakai akun B', () async {
    final storage = MemoryStorage();
    var fail = true;
    final api = _api((req) async {
      if (fail) throw Exception('offline');
      return _ok();
    });
    final sender = SosSender(api, store: SosIntentStore(storage));
    await sender.send(userId: 1, message: 'A', latitude: 1, longitude: 2);
    expect(SosIntentStore(storage).load(2), isNull);

    fail = false;
    final b = await sender.send(userId: 2, message: 'B', latitude: 3, longitude: 4);
    expect(b.isSuccess, isTrue);
    expect(SosIntentStore(storage).load(1), isNotNull); // intent A tetap ada
  });

  test('pagination mengirim page dan per_page, filter status dipertahankan', () async {
    final urls = <Uri>[];
    final api = _api((req) async {
      urls.add(req.url);
      return http.Response(
        jsonEncode({'data': []}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    await api.getSosReports(status: 'received', page: 2, perPage: 20);
    expect(urls.single.queryParameters['page'], '2');
    expect(urls.single.queryParameters['per_page'], '20');
    expect(urls.single.queryParameters['status'], 'received');
  });

  group('kebijakan resume SOS', () {
    SosIntent intentAt(DateTime createdAt) => SosIntent(
          key: 'sos-policy-key',
          payload: const {'location_unavailable_reason': 'unavailable'},
          userId: 7,
          createdAt: createdAt,
        );

    test('intent tidak ada / masih segar / basi diklasifikasikan benar', () {
      const policy = SosPendingPolicy();
      final now = DateTime.utc(2026, 12, 14, 12, 0);
      expect(policy.decide(null, now: now), SosPendingDecision.none);
      expect(
        policy.decide(intentAt(now.subtract(const Duration(minutes: 14))),
            now: now),
        SosPendingDecision.needsConfirmation,
      );
      expect(
        policy.decide(intentAt(now.subtract(const Duration(minutes: 16))),
            now: now),
        SosPendingDecision.stale,
      );
      expect(
        policy.decide(
            intentAt(now.add(const Duration(minutes: 5))), // jam mundur
            now: now),
        SosPendingDecision.needsConfirmation,
      );
    });

    test('resumePending tanpa konfirmasi tidak mengirim; intent basi ditolak',
        () async {
      final storage = MemoryStorage();
      var requests = 0;
      final api = _api((_) async {
        requests++;
        return _ok();
      });
      final store = SosIntentStore(storage);
      final old = intentAt(DateTime.now().toUtc().subtract(
        const Duration(minutes: 30),
      ));
      store.save(old);
      final sender = SosSender(api, store: store);

      final unconfirmed = await sender.resumePending(7);
      expect(unconfirmed!.status, SosSendStatus.requiresConfirmation);
      expect(unconfirmed.isSuccess, isFalse);
      expect(requests, 0);

      final out = await sender.resumePending(7, userConfirmed: true);
      expect(out!.status, SosSendStatus.expired);
      expect(out.isSuccess, isFalse);
      expect(requests, 0);
      expect(store.load(7), isNotNull); // UI yang memutuskan membuang
    });

    test('menekan SOS dengan intent basi membuat laporan baru (key & GPS baru)',
        () async {
      final storage = MemoryStorage();
      final keys = <String>[];
      final bodies = <String>[];
      var attempt = 0;
      final api = _api((req) async {
        keys.add(req.headers['Idempotency-Key'] ?? '');
        bodies.add(req.body);
        attempt++;
        if (attempt == 1) throw Exception('offline');
        return _ok();
      });
      final store = SosIntentStore(storage);
      final sender = SosSender(api, store: store);

      await sender.send(
        userId: 7,
        message: 'SOS lama',
        latitude: -6.2,
        longitude: 106.8,
      );
      final pending = store.load(7)!;
      store.save(SosIntent(
        key: pending.key,
        payload: pending.payload,
        userId: pending.userId,
        createdAt:
            DateTime.now().toUtc().subtract(const Duration(minutes: 20)),
      ));

      final out = await sender.send(
        userId: 7,
        message: 'SOS baru',
        latitude: -6.9,
        longitude: 107.9,
      );
      expect(out.isSuccess, isTrue);
      expect(keys.length, 2);
      expect(keys[0], isNot(keys[1]));
      expect(bodies[1], contains('SOS baru'));
      expect(bodies[1], contains('-6.9'));
      expect(store.load(7), isNull);
    });

    test('pendingFor dan discardPending terikat ke user', () async {
      final storage = MemoryStorage();
      final store = SosIntentStore(storage);
      final sender = SosSender(
        _api((_) async => _ok()),
        store: store,
      );
      store.save(intentAt(DateTime.now().toUtc()));
      expect(sender.pendingFor(7), isNotNull);
      expect(sender.pendingFor(8), isNull);
      sender.discardPending(7);
      expect(sender.pendingFor(7), isNull);
    });
  });

  test('GPS tidak tersedia: alasan dikirim dan payload retry identik', () async {
    final storage = MemoryStorage();
    final bodies = <String>[];
    var attempt = 0;
    final api = _api((req) async {
      bodies.add(req.body);
      attempt++;
      if (attempt == 1) throw Exception('offline');
      return _ok();
    });
    final sender = SosSender(api, store: SosIntentStore(storage));
    final first = await sender.send(
      userId: 3,
      message: 'Tolong',
      unavailableReason: 'gps_disabled',
    );
    expect(first.isSuccess, isFalse);
    final second = await sender.send(
      userId: 3,
      message: 'Pesan berubah tidak boleh dipakai',
      unavailableReason: 'permission_denied',
    );
    expect(second.isSuccess, isTrue);
    expect(bodies.length, 2);
    expect(bodies[0], bodies[1]);
    final payload = jsonDecode(bodies[0]) as Map<String, dynamic>;
    expect(payload['location_unavailable_reason'], 'gps_disabled');
    expect(payload.containsKey('location'), isFalse);
  });

  test('waktu fix dan akurasi GPS ikut terkirim serta stabil saat retry',
      () async {
    final storage = MemoryStorage();
    final bodies = <String>[];
    var attempt = 0;
    final api = _api((req) async {
      bodies.add(req.body);
      attempt++;
      if (attempt == 1) throw Exception('offline');
      return _ok();
    });
    final fixAt = DateTime.utc(2026, 12, 14, 10, 30);
    final sender = SosSender(api, store: SosIntentStore(storage));

    await sender.send(
      userId: 3,
      message: 'x',
      latitude: -6.2,
      longitude: 106.8,
      accuracyM: 12.5,
      locationRecordedAt: fixAt,
    );
    await sender.send(userId: 3, message: 'y', latitude: 1, longitude: 2);

    expect(bodies[0], bodies[1]);
    final payload = jsonDecode(bodies[0]) as Map<String, dynamic>;
    final location = payload['location'] as Map<String, dynamic>;
    expect(location['recorded_at'], fixAt.toIso8601String());
    expect(location['accuracy_m'], 12.5);
  });

  test('401 menyimpan intent, 403 menghapus intent role yang tidak berhak',
      () async {
    final storage = MemoryStorage();

    final unauthorized = SosSender(
      _api((_) async => http.Response('{"message":"Unauthenticated."}', 401,
          headers: {'content-type': 'application/json'})),
      store: SosIntentStore(storage),
    );
    final out401 = await unauthorized.send(
      userId: 9,
      message: 'x',
      latitude: 1,
      longitude: 2,
    );
    expect(out401.isSuccess, isFalse);
    expect(SosIntentStore(storage).load(9), isNotNull);

    final forbidden = SosSender(
      _api((_) async => http.Response('{"message":"Forbidden"}', 403,
          headers: {'content-type': 'application/json'})),
      store: SosIntentStore(storage),
    );
    final out403 = await forbidden.send(
      userId: 10,
      message: 'x',
      latitude: 1,
      longitude: 2,
    );
    expect(out403.status, SosSendStatus.failed);
    expect(out403.message, contains('tidak berhak'));
    expect(SosIntentStore(storage).load(10), isNull);
  });

  test('respons 200 dengan replayed=true dilaporkan sebagai replay', () async {
    final storage = MemoryStorage();
    final api = _api((_) async => http.Response(
          jsonEncode({
            'data': {'id': 11, 'status': 'acknowledged'},
            'replayed': true,
          }),
          200,
          headers: {'content-type': 'application/json'},
        ));
    final sender = SosSender(api, store: SosIntentStore(storage));
    final out =
        await sender.send(userId: 3, message: 'x', latitude: 1, longitude: 2);
    expect(out.status, SosSendStatus.replayed);
    expect(out.isSuccess, isTrue);
    expect(SosIntentStore(storage).load(3), isNull);
  });

  test('409 mempertahankan intent; retry berikutnya memakai key yang sama',
      () async {
    final storage = MemoryStorage();
    final keys = <String>[];
    var conflict = true;
    final api = _api((req) async {
      keys.add(req.headers['Idempotency-Key'] ?? '');
      if (conflict) {
        return http.Response('{"message":"conflict"}', 409,
            headers: {'content-type': 'application/json'});
      }
      return _ok();
    });
    final sender = SosSender(api, store: SosIntentStore(storage));
    final first =
        await sender.send(userId: 3, message: 'x', latitude: 1, longitude: 2);
    expect(first.status, SosSendStatus.conflict);
    expect(SosIntentStore(storage).load(3), isNotNull);

    conflict = false;
    final second =
        await sender.send(userId: 3, message: 'y', latitude: 9, longitude: 9);
    expect(second.isSuccess, isTrue);
    expect(keys.length, 2);
    expect(keys[0], keys[1]);
  });
}
