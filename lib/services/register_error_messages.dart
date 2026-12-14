import '../core/api_client.dart';

/// Penyebab kegagalan registrasi yang bisa dibedakan dari respons backend.
enum RegisterFailureKind {
  duplicate,
  rateLimited,
  validation,
  network,
  server,
  unknown,
}

/// Pesan + jenis kegagalan registrasi.
class RegisterFailure {
  const RegisterFailure(this.kind, this.message);

  final RegisterFailureKind kind;
  final String message;

  /// True bila penyebabnya data sudah terdaftar (bukan rate limit/validasi).
  bool get isDuplicate => kind == RegisterFailureKind.duplicate;
}

const String kDuplicateRegisterMessage =
    'Email atau nomor telepon sudah terdaftar. Silakan masuk atau gunakan data lain.';
const String kRateLimitedRegisterMessage =
    'Terlalu banyak percobaan. Silakan coba lagi beberapa saat.';
const String kNetworkRegisterMessage =
    'Tidak dapat terhubung ke server. Periksa koneksi Anda lalu coba lagi.';
const String kServerRegisterMessage =
    'Server sedang bermasalah. Silakan coba lagi beberapa saat.';
const String kUnknownRegisterMessage =
    'Pendaftaran belum berhasil. Silakan coba lagi.';

/// Kata kunci pesan backend yang menandakan data sudah dipakai.
const List<String> _duplicateKeywords = <String>[
  'sudah terdaftar',
  'sudah digunakan',
  'sudah dipakai',
  'telah terdaftar',
  'telah digunakan',
  'already taken',
  'already been taken',
  'has already been taken',
  'already registered',
  'already exists',
  'duplicate',
  'unique',
];

/// Pesan validasi per field untuk 422 yang BUKAN duplikat.
const Map<String, String> _fieldMessages = <String, String>{
  'name': 'Nama lengkap belum diisi dengan benar.',
  'email': 'Format email tidak valid.',
  'phone': 'Nomor handphone tidak valid (awali 0, 10–13 digit).',
  'password': 'Password minimal 8 karakter.',
  'password_confirmation': 'Konfirmasi password tidak sama.',
};

bool _looksDuplicate(String text) {
  final lower = text.toLowerCase();
  return _duplicateKeywords.any(lower.contains);
}

/// Menerjemahkan error registrasi menjadi pesan sesuai penyebab.
///
/// Tidak pernah mengarang sebab: duplikat hanya diklaim bila backend
/// menyatakannya (kode/field/pesan), 429 selalu rate limit, dan 5xx/IO tidak
/// pernah dilaporkan sebagai "sudah terdaftar". Pesan tidak memuat identitas
/// pemilik akun.
RegisterFailure describeRegisterError(Object error) {
  if (error is! ApiException) {
    return const RegisterFailure(
      RegisterFailureKind.network,
      kNetworkRegisterMessage,
    );
  }

  final code = error.statusCode;
  if (code == 429) {
    final wait = error.retryAfterSeconds;
    String suffix = '';
    if (wait != null && wait > 0) {
      // Ikuti Retry-After apa adanya; menit dipakai bila >= 2 menit dengan
      // pembulatan ke atas agar tidak menjanjikan waktu lebih cepat.
      suffix = wait >= 120
          ? ' Coba lagi dalam ${(wait / 60).ceil()} menit.'
          : ' Coba lagi dalam $wait detik.';
    }
    return RegisterFailure(
      RegisterFailureKind.rateLimited,
      '$kRateLimitedRegisterMessage$suffix',
    );
  }

  if (code != null && code >= 500) {
    return const RegisterFailure(
      RegisterFailureKind.server,
      kServerRegisterMessage,
    );
  }

  final fields = error.errors.keys.toList();
  final messages = error.errors.values.expand((v) => v).join(' ');
  final duplicateByCode =
      (error.errorCode ?? '').toLowerCase().contains('duplicate') ||
          (error.errorCode ?? '').toLowerCase().contains('taken') ||
          (error.errorCode ?? '').toLowerCase() == 'unique';
  final duplicateByField =
      (fields.contains('email') || fields.contains('phone')) &&
          _looksDuplicate(messages);
  final duplicateByMessage =
      (fields.contains('email') || fields.contains('phone')) &&
          _looksDuplicate(error.message);

  if (duplicateByCode || duplicateByField || duplicateByMessage) {
    return const RegisterFailure(
      RegisterFailureKind.duplicate,
      kDuplicateRegisterMessage,
    );
  }

  if (code == 422) {
    for (final field in fields) {
      final mapped = _fieldMessages[field];
      if (mapped != null) {
        return RegisterFailure(RegisterFailureKind.validation, mapped);
      }
    }
    return const RegisterFailure(
      RegisterFailureKind.validation,
      'Data pendaftaran belum valid. Periksa kembali isian Anda.',
    );
  }

  if (code == 401 || code == 403) {
    return const RegisterFailure(
      RegisterFailureKind.validation,
      'Pendaftaran tidak diizinkan. Silakan hubungi admin.',
    );
  }

  if (error.statusCode == null) {
    return const RegisterFailure(
      RegisterFailureKind.network,
      kNetworkRegisterMessage,
    );
  }

  return const RegisterFailure(
    RegisterFailureKind.unknown,
    kUnknownRegisterMessage,
  );
}
