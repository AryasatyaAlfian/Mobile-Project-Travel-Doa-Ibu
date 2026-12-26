import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Returns a freshly authenticated Google ID token, or null on user cancellation.
abstract interface class GoogleAuthService {
  Future<String?> authenticateIdToken();
}

/// Contains only safe, user-facing text; never raw SDK exception details.
class GoogleAuthException implements Exception {
  const GoogleAuthException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Narrow SDK boundary: injectable without starting native account UI in tests.
abstract interface class GoogleAuthSdk {
  Future<void> initialize({required String serverClientId});
  bool supportsAuthenticate();
  Future<void> signOut();
  Future<String?> authenticateIdToken();
}

class GoogleSignInAuthService implements GoogleAuthService {
  GoogleSignInAuthService({required GoogleAuthSdk sdk}) : _sdk = sdk;

  /// Both auth pages use this one instance; initialize must run exactly once.
  static final GoogleAuthService instance = GoogleSignInAuthService(
    sdk: _GoogleSignInSdk(),
  );
  static const serverClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '782459815456-lh9l70kc3eqoblskg4gc67c6t6kg27dt.apps.googleusercontent.com',
  );

  final GoogleAuthSdk _sdk;
  Future<void>? _initialization;
  Future<String?>? _pending;

  /// Ditampilkan saat Google mengembalikan "dibatalkan". Android Credential Manager memakai sinyal
  /// yang sama untuk pengguna yang menutup dialog DAN untuk Google yang menolak setelah akun dipilih
  /// (biasanya SHA-1/package APK belum terdaftar), jadi pesannya harus mencakup keduanya.
  static const cancelledMessage =
      'Login Google dibatalkan atau ditolak oleh Google. Jika Anda sudah memilih akun tetapi tetap gagal, '
      'silakan masuk dengan email & password atau hubungi admin travel.';

  static const _configurationError = GoogleAuthException(
    'Konfigurasi login Google belum sesuai. Hubungi pengelola aplikasi.',
  );
  static const _platformError = GoogleAuthException(
    'Layanan Google tidak tersedia di perangkat ini. Periksa Google Play Services.',
  );

  /// Google Play Services bisa ada, tetapi package + SHA-1 APK belum terdaftar
  /// sebagai Android OAuth client. Jangan dilaporkan sebagai "Play Services
  /// tidak tersedia": itu menyesatkan dan menyembunyikan akar masalahnya.
  static const _providerConfigurationError = GoogleAuthException(
    'Login Google belum siap pada build ini (konfigurasi OAuth tidak cocok). '
    'Periksa Google Play Services, atau laporkan versi aplikasi ini ke pengelola.',
  );
  static const _unknownError = GoogleAuthException(
    'Gagal melakukan autentikasi Google. Silakan coba lagi.',
  );

  @override
  Future<String?> authenticateIdToken() =>
      _pending ??= _authenticate().whenComplete(() => _pending = null);

  Future<String?> _authenticate() async {
    try {
      // Keep even a failed initialization: the SDK forbids initializing twice.
      await (_initialization ??= Future<void>.sync(
        () => _sdk.initialize(serverClientId: serverClientId),
      ));
      if (!_sdk.supportsAuthenticate()) {
        throw const GoogleAuthException(
          'Login Google tidak didukung di platform ini.',
        );
      }
      // Reset local Google selection, not backend session or Google consent.
      // The official SDK recommends signing out before another authenticate.
      await _sdk.signOut();
      final token = await _sdk.authenticateIdToken();
      if (token == null || token.trim().isEmpty) {
        throw const GoogleAuthException(
          'Token Google tidak tersedia. Periksa konfigurasi login Google aplikasi.',
        );
      }
      return token;
    } on GoogleAuthException {
      rethrow;
    } on GoogleSignInException catch (e) {
      // Diagnosis lewat `adb logcat -s flutter`: kode & alasan dari Google (tanpa token/data akun).
      debugPrint('[GoogleSignIn] gagal: code=${e.code.name} description=${e.description}');
      switch (e.code) {
        case GoogleSignInExceptionCode.canceled:
          return null;
        case GoogleSignInExceptionCode.clientConfigurationError:
          throw _configurationError;
        case GoogleSignInExceptionCode.providerConfigurationError:
          throw _providerConfigurationError;
        case GoogleSignInExceptionCode.uiUnavailable:
          throw _platformError;
        case GoogleSignInExceptionCode.interrupted:
          throw const GoogleAuthException(
            'Login Google terhenti. Silakan coba lagi.',
          );
        default:
          throw _unknownError;
      }
    } on MissingPluginException {
      throw _platformError;
    } on PlatformException catch (e) {
      debugPrint('[GoogleSignIn] PlatformException: code=${e.code} message=${e.message}');
      if (e.code == 'network_error') {
        throw const GoogleAuthException(
          'Tidak dapat terhubung ke Google. Periksa koneksi internet Anda.',
        );
      }
      throw _unknownError;
    } catch (_) {
      throw _unknownError;
    }
  }
}

class _GoogleSignInSdk implements GoogleAuthSdk {
  final GoogleSignIn _signIn = GoogleSignIn.instance;

  @override
  Future<void> initialize({required String serverClientId}) =>
      _signIn.initialize(serverClientId: serverClientId);

  @override
  bool supportsAuthenticate() => _signIn.supportsAuthenticate();

  @override
  Future<void> signOut() => _signIn.signOut();

  @override
  Future<String?> authenticateIdToken() async =>
      (await _signIn.authenticate()).authentication.idToken;
}
