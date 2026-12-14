import 'package:flutter/foundation.dart';

/// Sink log untuk penyaringan PII. Bisa diganti pada test.
typedef ContactPrivacyLogSink = void Function(String message);

ContactPrivacyLogSink contactPrivacyLog =
    (message) => debugPrint(message);

/// Peran penonton data anggota rombongan.
///
/// Dipakai untuk menegakkan kebijakan privasi kontak: nomor telepon jemaah
/// hanya boleh terlihat oleh admin. Muthawwif dan jemaah tetap dapat melihat
/// nama, kamar, dan lokasi, tetapi bukan nomor telepon.
enum MemberViewerRole { admin, muthawwif, jemaah }

MemberViewerRole memberViewerRole({
  required bool isAdmin,
  required bool isMuthawwif,
}) {
  if (isAdmin) return MemberViewerRole.admin;
  if (isMuthawwif) return MemberViewerRole.muthawwif;
  return MemberViewerRole.jemaah;
}

/// Hanya admin yang berwenang atas nomor telepon anggota.
bool canViewMemberPhone(MemberViewerRole role) =>
    role == MemberViewerRole.admin;

/// Mengembalikan nomor telepon hanya untuk admin.
///
/// Bila backend masih mengirim nomor kepada penonton non-admin, pemanggilan
/// ini mencatat satu baris log agar sisa data PII di payload dapat dilacak
/// tanpa pernah menampilkannya di layar.
String? memberPhoneForViewer(
  String? phone, {
  required MemberViewerRole role,
  String source = 'member',
}) {
  final hasPhone = phone != null && phone.trim().isNotEmpty;
  if (!canViewMemberPhone(role)) {
    if (hasPhone) {
      contactPrivacyLog(
        '[privacy] nomor telepon pada $source disaring untuk role '
        '${role.name} (backend masih mengirim field phone)',
      );
    }
    return null;
  }
  return hasPhone ? phone : null;
}
