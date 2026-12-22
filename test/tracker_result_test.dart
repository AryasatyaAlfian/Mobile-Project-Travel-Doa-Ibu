import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';

TravelApi _apiWith(Future<http.Response> Function(http.Request) handler) {
  return TravelApi(
    ApiClient(
      baseUrl: 'http://test.local/api/v1',
      httpClient: MockClient(handler),
    ),
  );
}

http.Response _json(Object body, int statusCode) {
  return http.Response(
    jsonEncode(body),
    statusCode,
    headers: {'content-type': 'application/json'},
  );
}

const _validTracker = {
  'status': 'success',
  'data': {
    'identity': {'name': 'Zara Anselma'},
    'group': {'id': 1, 'code': 'AGR8598', 'name': 'Rombongan A'},
    'members': [
      {'identity': {'name': 'Budi'}},
    ],
    'last_location': {'latitude': 21.4225, 'longitude': 39.8262},
  },
};

void main() {
  group('getTracker — klasifikasi hasil', () {
    test('200 dengan grup dan anggota → ok', () async {
      final api = _apiWith((_) async => _json(_validTracker, 200));

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.ok);
      expect(result.isOk, isTrue);
      expect(result.canRetry, isFalse);
      expect(result.data['group']['code'], 'AGR8598');
      expect(result.data['members'], hasLength(1));
    });

    test('200 hanya anggota tanpa grup → empty (group.id null)', () async {
      final api = _apiWith(
        (_) async => _json({
          'status': 'success',
          'data': {
            'members': [
              {'identity': {'name': 'Budi'}},
            ],
          },
        }, 200),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.empty);
    });

    test('200 tanpa grup dan tanpa anggota → empty', () async {
      final api = _apiWith(
        (_) async => _json({
          'status': 'success',
          'data': {
            'identity': {'name': 'Zara Anselma'},
          },
        }, 200),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.empty);
      expect(result.isOk, isFalse);
      expect(result.canRetry, isFalse);
      expect(result.data['identity']['name'], 'Zara Anselma');
    });

    test('200 data kosong → empty', () async {
      final api = _apiWith(
        (_) async => _json({'status': 'success', 'data': <String, dynamic>{}}, 200),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.empty);
      expect(result.data, isEmpty);
    });

    test('group id null + members kosong → empty (kontrak backend nyata)', () async {
      final api = _apiWith(
        (_) async => _json({
          'status': 'success',
          'data': {
            'identity': {'id': 6, 'name': 'Bell Cone'},
            'group': {'id': null, 'name': null},
            'members': <Object>[],
            'last_location': null,
          },
        }, 200),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.empty);
      expect(result.isOk, isFalse);
      expect(result.data['group']['id'], isNull);
    });

    test('group valid tanpa members → ok (kontrak /me/tracker nyata)', () async {
      final api = _apiWith(
        (_) async => _json({
          'status': 'success',
          'data': {
            'identity': {'id': 6, 'name': 'Zara Anselma', 'phone': '081200000003'},
            'group': {'id': 1, 'name': 'Rombongan A'},
            'last_location': {'latitude': 21.4225, 'longitude': 39.8262, 'updated_at': '2026-12-22T10:00:00+00:00'},
            'location_status': {'state': 'available', 'reported_at': '2026-12-22T10:00:00+00:00'},
          },
        }, 200),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.ok);
      expect(result.isOk, isTrue);
      expect(result.data['group']['id'], 1);
      expect(result.data['last_location']['latitude'], 21.4225);
      expect(result.data['location_status']['state'], 'available');
      expect(result.data.containsKey('members'), isFalse);
    });

    test('getGroupTracker: group + members → ok, anggota terbaca', () async {
      final api = _apiWith((request) async {
        expect(request.url.path, endsWith('/me/group/tracker'));
        return _json({
          'status': 'success',
          'data': {
            'group': {'id': 1, 'name': 'Rombongan A', 'departure_date': '2027-01-05'},
            'members': [
              {'id': 6, 'name': 'Zara Anselma', 'is_me': true, 'last_location': null},
              {'id': 7, 'name': 'Budi', 'is_me': false, 'last_location': {'latitude': 21.4, 'longitude': 39.8}},
            ],
          },
        }, 200);
      });

      final result = await api.getGroupTracker();

      expect(result.status, TrackerStatus.ok);
      expect(result.data['members'], hasLength(2));
      expect(result.data['members'][1]['name'], 'Budi');
      // Bentuk datar backend dinormalkan agar UI (identity.name) menampilkan nama benar.
      expect(result.data['members'][1]['identity']['name'], 'Budi');
      expect(result.data['members'][1]['is_me'], isFalse);
    });

    test('getGroupTracker: 403 → unauthorized, bukan empty', () async {
      final api = _apiWith((_) async => _json({'message': 'Forbidden'}, 403));

      final result = await api.getGroupTracker();

      expect(result.status, TrackerStatus.unauthorized);
      expect(result.statusCode, 403);
      expect(result.isOk, isFalse);
    });

    test('403 → unauthorized (bukan empty)', () async {
      final api = _apiWith(
        (_) async => _json({'message': 'Forbidden'}, 403),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.unauthorized);
      expect(result.statusCode, 403);
      expect(result.canRetry, isFalse);
      expect(result.message, 'Forbidden');
      expect(result.data, isEmpty);
    });

    test('401 → unauthorized', () async {
      final api = _apiWith(
        (_) async => _json({'message': 'Unauthenticated.'}, 401),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.unauthorized);
      expect(result.statusCode, 401);
    });

    test('timeout → network', () async {
      final api = _apiWith((_) async => throw TimeoutException('timeout'));

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.network);
      expect(result.canRetry, isTrue);
      expect(result.statusCode, isNull);
    });

    test('soket gagal → network', () async {
      final api = _apiWith(
        (_) async => throw SocketException('no route to host'),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.network);
      expect(result.canRetry, isTrue);
    });

    test('500 → server dan boleh retry', () async {
      final api = _apiWith(
        (_) async => _json({'message': 'Boom'}, 500),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.server);
      expect(result.statusCode, 500);
      expect(result.canRetry, isTrue);
      expect(result.message, 'Boom');
    });

    test('503 → server', () async {
      final api = _apiWith((_) async => _json({'message': 'Down'}, 503));

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.server);
      expect(result.statusCode, 503);
    });

    test('404 (bukan otorisasi) → server, bukan unauthorized', () async {
      final api = _apiWith(
        (_) async => _json({'message': 'Not found'}, 404),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.server);
      expect(result.statusCode, 404);
    });

    test('body 200 bukan JSON → server, tidak melempar exception', () async {
      final api = _apiWith(
        (_) async => http.Response('<html>oops</html>', 200),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.server);
    });

    test('payload tanpa pembungkus data tetap terbaca', () async {
      final api = _apiWith(
        (_) async => _json({
          'group': {'id': 1, 'code': 'TOPLEVEL'},
          'members': [
            {'identity': {'name': 'Budi'}},
          ],
        }, 200),
      );

      final result = await api.getTracker();

      expect(result.status, TrackerStatus.ok);
      expect(result.data['group']['code'], 'TOPLEVEL');
    });
  });
}
