import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';

/// Tracker grup: kegagalan tidak boleh berubah menjadi grup kosong dengan
/// statistik nol (audit 4a093f8 poin 3).
void main() {
  TravelApi apiWith(MockClient mock) => TravelApi(
        ApiClient(httpClient: mock, baseUrl: 'https://test.local/api/v1'),
      );

  test('200 dengan data -> ok dan anggota terbaca', () async {
    final mock = MockClient((req) async => http.Response(
          jsonEncode({
            'data': {
              'members': [
                {'identity': {'id': 3, 'name': 'Zara'}},
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        ));
    final r = await apiWith(mock).getDepartureGroupTrackerStrict(1);
    expect(r.isOk, isTrue);
    expect((r.data['members'] as List).length, 1);
  });

  test('200 tanpa anggota -> ok dengan daftar kosong (kosong yang sah)', () async {
    final mock = MockClient((req) async => http.Response(
          jsonEncode({'data': {'members': []}}),
          200,
          headers: {'content-type': 'application/json'},
        ));
    final r = await apiWith(mock).getDepartureGroupTrackerStrict(1);
    expect(r.isOk, isTrue);
    expect((r.data['members'] as List), isEmpty);
  });

  for (final code in [401, 403]) {
    test('$code -> unauthorized, bukan sukses kosong', () async {
      final mock = MockClient((req) async => http.Response(
            jsonEncode({'message': 'Tidak berhak'}),
            code,
            headers: {'content-type': 'application/json'},
          ));
      final r = await apiWith(mock).getDepartureGroupTrackerStrict(1);
      expect(r.isOk, isFalse);
      expect(r.status, TrackerFetchStatus.unauthorized);
      expect(r.failureLabel, contains('Tidak berhak'));
    });
  }

  test('500 -> server, bukan sukses kosong', () async {
    final mock = MockClient((req) async => http.Response(
          jsonEncode({'message': 'Server Error'}),
          500,
          headers: {'content-type': 'application/json'},
        ));
    final r = await apiWith(mock).getDepartureGroupTrackerStrict(1);
    expect(r.isOk, isFalse);
    expect(r.status, TrackerFetchStatus.server);
    expect(r.failureLabel, contains('Server gagal'));
  });

  test('timeout -> network', () async {
    final mock = MockClient((req) async {
      throw const SocketExceptionLike();
    });
    final r = await apiWith(mock).getDepartureGroupTrackerStrict(1);
    expect(r.isOk, isFalse);
    expect(r.status, TrackerFetchStatus.network);
  });
}

/// Exception sederhana untuk meniru kegagalan jaringan tanpa dart:io.
class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
  @override
  String toString() => 'SocketException: gagal koneksi';
}
