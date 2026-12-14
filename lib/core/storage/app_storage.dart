import 'app_storage_stub.dart'
    if (dart.library.io) 'app_storage_prefs.dart'
    if (dart.library.html) 'app_storage_web.dart';

/// Abstraksi penyimpanan lokal (Local Storage).
///
/// Implementasi mobile memakai `shared_preferences` agar token sesi dan profil
/// bertahan setelah proses aplikasi dibunuh OS. Implementasi web memakai
/// `localStorage`. Stub memori hanya dipakai sebagai fallback/test.
///
/// [init] wajib dipanggil sekali sebelum `runApp` pada platform yang butuh
/// pembacaan asinkron (mobile). Setelah itu [get]/[set]/[remove] sinkron karena
/// nilai di-cache di memori.
abstract class AppStorage {
  /// Implementasi aktif. Dapat diganti pada test.
  static AppStorage instance = getAppStorage();

  /// Memuat nilai persisten ke cache memori.
  Future<void> init() async {}

  /// Menunggu penulisan yang masih berjalan (dipakai test).
  Future<void> flush() async {}

  String? get(String key);
  void set(String key, String value);
  void remove(String key);
  void clear();
}
