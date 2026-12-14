import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';

/// Pagination dan klasifikasi error pada endpoint yang dipakai penemuan grup.
///
/// Penemuan grup tidak boleh berhenti di halaman pertama dan tidak boleh
/// menyamakan 403/500 dengan daftar kosong.
void main() {
  TravelApi apiWith(MockClient mock) => TravelApi(
        ApiClient(httpClient: mock, baseUrl: 'https://test.local/api/v1'),
      );

  test('getMuthawwifJemaahStrict mengambil seluruh halaman', () async {
    final calls = <String>[];
    final mock = MockClient((req) async {
      calls.add(req.url.toString());
      final page = int.parse(req.url.queryParameters['page'] ?? '1');
      final data = page == 1
          ? [
              {
                'id': 3,
                'departure_group': {'id': 1, 'departure_date': '2026-11-07'},
              }
            ]
          : [
              {
                'id': 9,
                'departure_group': {'id': 7, 'departure_date': '2026-11-21'},
              }
            ];
      return http.Response(
        jsonEncode({
          'data': data,
          'meta': {'current_page': page, 'last_page': 2, 'total': 2},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final rows = await apiWith(mock).getMuthawwifJemaahStrict();

    expect(rows.length, 2);
    expect(rows.map((r) => r['id']), [3, 9]);
    expect(calls.length, 2);
    expect(calls[0], contains('page=1'));
    expect(calls[1], contains('page=2'));
  });

  test('getMuthawwifJemaahStrict berhenti di halaman terakhir', () async {
    var n = 0;
    final mock = MockClient((req) async {
      n++;
      return http.Response(
        jsonEncode({
          'data': [
            {'id': 3}
          ],
          'meta': {'current_page': 1, 'last_page': 1, 'total': 1},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final rows = await apiWith(mock).getMuthawwifJemaahStrict();

    expect(rows.length, 1);
    expect(n, 1);
  });

  test('getMuthawwifJemaahStrict melempar pada 403 (bukan daftar kosong)',
      () async {
    final mock = MockClient((req) async => http.Response(
          jsonEncode({'message': 'Anda tidak memiliki akses ke fitur ini.'}),
          403,
          headers: {'content-type': 'application/json'},
        ));

    expect(
      () => apiWith(mock).getMuthawwifJemaahStrict(),
      throwsA(isA<ApiException>()
          .having((e) => e.statusCode, 'statusCode', 403)),
    );
  });

  test('getMuthawwifJemaahStrict melempar pada 500', () async {
    final mock = MockClient((req) async => http.Response(
          jsonEncode({'message': 'Server Error'}),
          500,
          headers: {'content-type': 'application/json'},
        ));

    expect(
      () => apiWith(mock).getMuthawwifJemaahStrict(),
      throwsA(isA<ApiException>()
          .having((e) => e.statusCode, 'statusCode', 500)),
    );
  });

  test('getDeparturesStrict mempertahankan param month di setiap halaman',
      () async {
    final calls = <String>[];
    final mock = MockClient((req) async {
      calls.add(req.url.toString());
      final page = int.parse(req.url.queryParameters['page'] ?? '1');
      return http.Response(
        jsonEncode({
          'data': [
            {'id': page, 'name': 'Grup $page'}
          ],
          'meta': {'current_page': page, 'last_page': 2, 'total': 2},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final rows = await apiWith(mock).getDeparturesStrict(month: '2026-11');

    expect(rows.length, 2);
    expect(calls.length, 2);
    expect(calls.every((c) => c.contains('month=2026-11')), isTrue);
    expect(calls[1], contains('page=2'));
  });

  test('getDeparturesStrict tanpa month tidak menambahkan param month',
      () async {
    final calls = <String>[];
    final mock = MockClient((req) async {
      calls.add(req.url.toString());
      return http.Response(
        jsonEncode({'data': [], 'meta': {'current_page': 1, 'last_page': 1}}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final rows = await apiWith(mock).getDeparturesStrict();

    expect(rows, isEmpty);
    expect(calls.single.contains('month='), isFalse);
  });

  test('getDeparturesStrict melempar pada 500', () async {
    final mock = MockClient((req) async => http.Response(
          jsonEncode({'message': 'Server Error'}),
          500,
          headers: {'content-type': 'application/json'},
        ));

    expect(
      () => apiWith(mock).getDeparturesStrict(),
      throwsA(isA<ApiException>()
          .having((e) => e.statusCode, 'statusCode', 500)),
    );
  });
}
