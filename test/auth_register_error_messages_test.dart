import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/services/register_error_messages.dart';

/// QA A-19 (Sprint 1): pesan penolakan registrasi harus mengikuti penyebab
/// nyata dari respons, bukan satu teks global.
void main() {
  test('422 email sudah terdaftar -> pesan duplikat', () {
    final e = ApiException(
      'The email has already been taken.',
      statusCode: 422,
      errors: const {
        'email': ['The email has already been taken.'],
      },
    );
    final r = describeRegisterError(e);
    expect(r.kind, RegisterFailureKind.duplicate);
    expect(r.message, kDuplicateRegisterMessage);
  });

  test('422 nomor sudah terdaftar -> pesan duplikat', () {
    final e = ApiException(
      'Validasi gagal.',
      statusCode: 422,
      errors: const {
        'phone': ['Nomor telepon sudah terdaftar.'],
      },
    );
    expect(describeRegisterError(e).kind, RegisterFailureKind.duplicate);
  });

  test('429 -> pesan percobaan, bukan duplikat', () {
    final e = ApiException('Too Many Attempts.', statusCode: 429);
    final r = describeRegisterError(e);
    expect(r.kind, RegisterFailureKind.rateLimited);
    expect(r.message, kRateLimitedRegisterMessage);
    expect(r.message, isNot(contains('sudah terdaftar')));
  });

  test('429 dengan Retry-After memakai durasi server', () {
    final e = ApiException(
      'Too Many Attempts.',
      statusCode: 429,
      retryAfterSeconds: 42,
    );
    final r = describeRegisterError(e);
    expect(r.message, contains('42 detik'));
  });

  test('429 dengan Retry-After besar memakai menit (dibulatkan ke atas)', () {
    final r = describeRegisterError(
      ApiException('Too Many Attempts.', statusCode: 429, retryAfterSeconds: 587),
    );
    expect(r.message, contains('10 menit'));
  });

  test('429 tanpa Retry-After tidak mengarang durasi', () {
    final r = describeRegisterError(ApiException('Too Many', statusCode: 429));
    expect(r.message.contains('detik'), isFalse);
  });

  test('422 non-duplikat memakai pesan field, bukan duplikat', () {
    final e = ApiException(
      'Validasi gagal.',
      statusCode: 422,
      errors: const {
        'password': ['Password minimal 8 karakter.'],
      },
    );
    final r = describeRegisterError(e);
    expect(r.kind, RegisterFailureKind.validation);
    expect(r.message, isNot(contains('sudah terdaftar')));
  });

  test('500 tidak pernah dilaporkan sebagai akun terdaftar', () {
    final r = describeRegisterError(ApiException('Server Error', statusCode: 500));
    expect(r.kind, RegisterFailureKind.server);
    expect(r.message, kServerRegisterMessage);
  });

  test('kegagalan jaringan -> pesan koneksi', () {
    final r = describeRegisterError(
      ApiException('Tidak dapat terhubung ke server.'),
    );
    expect(r.kind, RegisterFailureKind.network);
    expect(r.message, kNetworkRegisterMessage);
  });

  test('pesan tidak memuat identitas pemilik akun', () {
    for (final e in [
      ApiException('Zara Anselma sudah terdaftar', statusCode: 422,
          errors: const {'email': ['sudah terdaftar']}),
      ApiException('Too Many Attempts.', statusCode: 429),
      ApiException('Server Error', statusCode: 500),
    ]) {
      final msg = describeRegisterError(e).message;
      expect(msg.contains('Zara'), isFalse);
      expect(msg.contains('@'), isFalse);
    }
  });
}
