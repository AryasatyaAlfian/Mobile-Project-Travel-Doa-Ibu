import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';

/// Ubah sandi harus fail-closed: kegagalan server tidak boleh dilaporkan
/// sebagai "Password berhasil diubah." (dulu 5xx/koneksi putus dianggap sukses).
void main() {
  setUp(() {
    AppStorage.instance.clear();
    TravelApi.currentUser = null;
  });

  test('2xx mengembalikan pesan server', () async {
    final api = TravelApi(
      ApiClient(
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({'message': 'Password berhasil diubah.'}),
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      ),
    );

    expect(
      await api.changePassword(
        currentPassword: 'lama-123456',
        password: 'baru-123456',
        passwordConfirmation: 'baru-123456',
      ),
      'Password berhasil diubah.',
    );
  });

  test('422 validasi diteruskan dengan pesan backend', () async {
    final api = TravelApi(
      ApiClient(
        httpClient: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'message': 'Password saat ini salah.',
              'errors': {
                'current_password': ['Password saat ini salah.'],
              },
            }),
            422,
            headers: {'content-type': 'application/json'},
          ),
        ),
      ),
    );

    await expectLater(
      api.changePassword(
        currentPassword: 'salah',
        password: 'baru-123456',
        passwordConfirmation: 'baru-123456',
      ),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statusCode', 422)
            .having((e) => e.message, 'message', 'Password saat ini salah.'),
      ),
    );
  });

  test('5xx tidak pernah dilaporkan sebagai sukses', () async {
    final api = TravelApi(
      ApiClient(
        httpClient: MockClient(
          (_) async => http.Response('{"message":"Server Error"}', 500),
        ),
      ),
    );

    await expectLater(
      api.changePassword(
        currentPassword: 'lama-123456',
        password: 'baru-123456',
        passwordConfirmation: 'baru-123456',
      ),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 500)),
    );
  });

  test('koneksi putus tidak pernah dilaporkan sebagai sukses', () async {
    final api = TravelApi(
      ApiClient(
        httpClient: MockClient((_) async {
          throw http.ClientException('test-only-network-down');
        }),
      ),
    );

    await expectLater(
      api.changePassword(
        currentPassword: 'lama-123456',
        password: 'baru-123456',
        passwordConfirmation: 'baru-123456',
      ),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', isNull)),
    );
  });

  test('payload PUT memakai nama field yang divalidasi backend', () async {
    late Map<String, dynamic> sent;
    final api = TravelApi(
      ApiClient(
        httpClient: MockClient((request) async {
          expect(request.method, 'PUT');
          expect(request.url.path, endsWith('/me/password'));
          sent = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response('{"message":"Password berhasil diubah."}', 200);
        }),
      ),
    );

    await api.changePassword(
      currentPassword: 'lama-123456',
      password: 'baru-123456',
      passwordConfirmation: 'baru-123456',
    );

    expect(sent, {
      'current_password': 'lama-123456',
      'password': 'baru-123456',
      'password_confirmation': 'baru-123456',
    });
  });
}
