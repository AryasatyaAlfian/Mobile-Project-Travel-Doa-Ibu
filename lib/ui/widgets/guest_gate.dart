import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/guest_session.dart';
import '../../services/travel_api.dart';
import '../login_page.dart';
import '../register_page.dart';

// Palet yang sudah dipakai aplikasi (layar pembuka & halaman layanan jemaah).
const Color _gold = Color(0xFFECC485);
const Color _ink = Color(0xFF1F1F1F);
const Color _muted = Color(0xFF64748B);
const Color _sheetBg = Color(0xFFFFF8EC);

/// Akses fitur khusus akun dari mode tamu.
///
/// - [GuestGate.isSignedIn]  : sudah login (punya token)?
/// - [GuestGate.require]     : bila belum login, tampilkan ajakan masuk/daftar dan kembalikan false.
/// - [GuestLockedView]       : isi tab yang khusus akun (Tiket, Peta, Profil) saat mode tamu.
class GuestGate {
  GuestGate._();

  static bool isSignedIn(TravelApi api) {
    final token = api.client.token;
    return token != null && token.isNotEmpty;
  }

  /// true bila boleh lanjut; false bila pengguna diminta login dulu.
  static Future<bool> require(
    BuildContext context,
    TravelApi api, {
    required String title,
    required String message,
    IconData icon = Icons.lock_outline_rounded,
  }) async {
    if (isSignedIn(api)) return true;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
          child: _GuestPrompt(
            icon: icon,
            title: title,
            message: message,
            onLogin: () {
              Navigator.pop(sheetContext);
              openLogin(context, api);
            },
            onRegister: () {
              Navigator.pop(sheetContext);
              openRegister(context, api);
            },
          ),
        ),
      ),
    );
    return false;
  }

  static void openLogin(BuildContext context, TravelApi api) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LoginPage(api: api, onLoginSuccess: GuestSession.exit),
      ),
    );
  }

  static void openRegister(BuildContext context, TravelApi api) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (registerContext) => RegisterPage(
          api: api,
          onGoogleSignInSuccess: GuestSession.exit,
          onRegisterSuccess: () {
            Navigator.pop(registerContext);
            openLogin(context, api);
          },
        ),
      ),
    );
  }
}

/// Isi tab khusus akun saat mode tamu. Tampilan mengikuti komponen keadaan
/// (ikon emas, judul tebal, teks abu, tombol hitam) yang sudah ada di aplikasi.
class GuestLockedView extends StatelessWidget {
  const GuestLockedView({
    super.key,
    required this.api,
    required this.icon,
    required this.title,
    required this.message,
    this.extraAction,
  });

  final TravelApi api;
  final IconData icon;
  final String title;
  final String message;

  /// Tautan tambahan opsional (mis. "Hubungi Kami") di bawah tombol masuk.
  final Widget? extraAction;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _sheetBg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            // Ruang bawah agar tidak tertutup navbar melayang.
            padding: const EdgeInsets.fromLTRB(28, 28, 28, 110),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _GuestPrompt(
                icon: icon,
                title: title,
                message: message,
                onLogin: () => GuestGate.openLogin(context, api),
                onRegister: () => GuestGate.openRegister(context, api),
                extraAction: extraAction,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GuestPrompt extends StatelessWidget {
  const _GuestPrompt({
    required this.icon,
    required this.title,
    required this.message,
    required this.onLogin,
    required this.onRegister,
    this.extraAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final VoidCallback onLogin;
  final VoidCallback onRegister;
  final Widget? extraAction;

  @override
  Widget build(BuildContext context) {
    final base = GoogleFonts.poppins(fontSize: 12, color: _ink);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 56, color: _gold),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: _ink),
        ),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(fontSize: 13, color: _muted),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          height: 44,
          child: FilledButton(
            key: const ValueKey('guest_login_button'),
            style: FilledButton.styleFrom(
              backgroundColor: _ink,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: onLogin,
            child: Text(
              'MASUK',
              style: GoogleFonts.poppins(fontWeight: FontWeight.w600, letterSpacing: 2),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('Belum Punya akun? ', style: base),
            GestureDetector(
              key: const ValueKey('guest_register_link'),
              onTap: onRegister,
              behavior: HitTestBehavior.opaque,
              child: Text('Daftar', style: base.copyWith(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        if (extraAction != null) ...[
          const SizedBox(height: 14),
          extraAction!,
        ],
      ],
    );
  }
}
