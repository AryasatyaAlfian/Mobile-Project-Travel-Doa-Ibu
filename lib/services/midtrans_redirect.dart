/// Validasi redirect URL Midtrans Snap dari server.
///
/// Aplikasi tidak pernah membangun URL pembayaran dari `order_id`; ia hanya
/// membuka `redirect_url` yang dikirim server setelah host dipastikan milik
/// Midtrans. Halaman Midtrans dibuka lewat browser/Custom Tab sehingga token
/// Bearer aplikasi tidak pernah ikut terkirim.
library;

class MidtransRedirect {
  MidtransRedirect._();

  static const Set<String> _sandboxHosts = {
    'app.sandbox.midtrans.com',
  };
  static const Set<String> _productionHosts = {
    'app.midtrans.com',
  };

  /// Mengembalikan [Uri] yang aman dibuka, atau null bila URL tidak valid /
  /// bukan host Midtrans.
  static Uri? validate(String? rawUrl, {required bool isProduction}) {
    if (rawUrl == null) return null;
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    if (uri.userInfo.isNotEmpty) return null;
    final allowed = isProduction
        ? _productionHosts
        : {..._productionHosts, ..._sandboxHosts};
    if (!allowed.contains(uri.host.toLowerCase())) return null;
    return uri;
  }

  static bool isAllowed(String? rawUrl, {required bool isProduction}) =>
      validate(rawUrl, isProduction: isProduction) != null;
}
