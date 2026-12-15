import 'package:flutter/foundation.dart';

import 'storage/app_storage.dart';

/// Sinyal sesi global untuk penolakan akun nonaktif (403 `account_inactive`).
///
/// Server mencabut seluruh token saat akun dinonaktifkan admin. Penanganan
/// dilakukan sekali di [ApiClient] agar semua endpoint (GET, POST, PATCH,
/// multipart, unduh) mengakhiri sesi dengan perilaku yang sama: token dihapus,
/// data lokal dibersihkan, state pengguna di memori dilepas, lalu UI
/// diarahkan ke layar login dengan pesan asli dari server.
class AuthSession {
  AuthSession._();

  /// Pesan yang ditampilkan di layar login setelah sesi diakhiri server.
  static final ValueNotifier<String?> loginNotice = ValueNotifier<String?>(null);

  /// Membersihkan state in-memory milik pemilik sesi (mis. `TravelApi`).
  static void Function(String message)? onAccountInactive;

  static void expireAccount(String message) {
    final safe = message.trim().isEmpty
        ? 'Akun Anda sedang dinonaktifkan. Silakan hubungi admin Travel Doa Ibu.'
        : message.trim();
    AppStorage.instance.clear();
    loginNotice.value = safe;
    onAccountInactive?.call(safe);
  }

  static void clearNotice() {
    loginNotice.value = null;
  }

  @visibleForTesting
  static void reset() {
    loginNotice.value = null;
    onAccountInactive = null;
  }
}
