import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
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
}
