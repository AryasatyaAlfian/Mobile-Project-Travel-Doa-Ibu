import 'dart:math';

/// UUID v4 (RFC 4122) untuk Idempotency-Key SOS.
///
/// Kontrak backend `POST /api/v1/sos`: header `Idempotency-Key` wajib,
/// 8–100 karakter, pola `^[A-Za-z0-9._:-]+$`. UUID v4 (36 karakter huruf kecil
/// + tanda hubung) memenuhi keduanya. Generator ini tidak butuh dependensi
/// tambahan dan memakai [Random.secure] secara default.
String generateUuidV4({Random? random}) {
  final rng = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => rng.nextInt(256), growable: false);
  // Version 4 + varian RFC 4122 (10xx).
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;

  String hex(int value) => value.toRadixString(16).padLeft(2, '0');
  final b = bytes.map(hex).toList(growable: false);
  return '${b[0]}${b[1]}${b[2]}${b[3]}-'
      '${b[4]}${b[5]}-'
      '${b[6]}${b[7]}-'
      '${b[8]}${b[9]}-'
      '${b[10]}${b[11]}${b[12]}${b[13]}${b[14]}${b[15]}';
}

final RegExp uuidV4Pattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// Pola Idempotency-Key yang sama dengan validasi backend.
final RegExp sosIdempotencyKeyPattern = RegExp(r'^[A-Za-z0-9._:-]{8,100}$');
