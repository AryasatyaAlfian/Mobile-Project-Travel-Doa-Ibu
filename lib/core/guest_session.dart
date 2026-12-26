import 'storage/app_storage.dart';

/// Mode tamu: pengguna menjelajah aplikasi tanpa login (seperti Shopee/Gojek).
///
/// Pilihan "Jelajahi tanpa akun" disimpan supaya saat aplikasi dibuka lagi
/// pengguna langsung masuk ke beranda, bukan ke layar pembuka. Mode ini
/// dihapus otomatis saat pengguna login/daftar atau kembali ke layar pembuka.
class GuestSession {
  GuestSession._();

  static const String _key = 'guest_mode_v1';

  static bool get isActive {
    try {
      return AppStorage.instance.get(_key) == '1';
    } catch (_) {
      return false;
    }
  }

  static void enter() {
    try {
      AppStorage.instance.set(_key, '1');
    } catch (_) {
      // Penyimpanan gagal: mode tamu tetap berlaku untuk sesi ini saja.
    }
  }

  static void exit() {
    try {
      AppStorage.instance.remove(_key);
    } catch (_) {}
  }
}
