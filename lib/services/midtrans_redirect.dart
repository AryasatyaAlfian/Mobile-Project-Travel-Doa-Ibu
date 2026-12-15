/// Validasi redirect URL Midtrans Snap dari server.
///
/// Aplikasi tidak pernah membangun URL pembayaran dari `order_id`; ia hanya
/// membuka `redirect_url` yang dikirim server setelah host dipastikan milik
/// Midtrans **sesuai lingkungan** (`is_production`). Halaman Midtrans dibuka
/// lewat browser/Custom Tab sehingga token Bearer aplikasi tidak pernah ikut
/// terkirim.
library;

import '../models/payment_models.dart';

class MidtransRedirect {
  MidtransRedirect._();

  static const String sandboxHost = 'app.sandbox.midtrans.com';
  static const String productionHost = 'app.midtrans.com';

  static const Set<String> sandboxHosts = {sandboxHost};
  static const Set<String> productionHosts = {productionHost};

  /// Host Snap resmi untuk lingkungan yang sedang dipakai. Sandbox dan
  /// produksi tidak saling silang.
  static Set<String> allowedHosts({required bool isProduction}) =>
      isProduction ? productionHosts : sandboxHosts;

  /// Mengembalikan [Uri] yang aman dibuka, atau null bila URL tidak valid /
  /// bukan host Midtrans untuk lingkungan tersebut.
  static Uri? validate(String? rawUrl, {required bool isProduction}) {
    if (rawUrl == null) return null;
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    // Tolak karakter kontrol/spasi dan backslash yang bisa membingungkan
    // parser URL. URL redirect Midtrans tidak pernah memuatnya.
    if (RegExp(r'[\s\x00-\x1F\x7F\\]').hasMatch(trimmed)) return null;

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    if (uri.scheme.toLowerCase() != 'https') return null;
    if (!uri.hasAuthority || uri.host.isEmpty) return null;
    if (uri.userInfo.isNotEmpty) return null;
    if (uri.hasPort && uri.port != 443) return null;

    final host = uri.host.toLowerCase();
    if (!allowedHosts(isProduction: isProduction).contains(host)) return null;
    return uri;
  }

  static bool isAllowed(String? rawUrl, {required bool isProduction}) =>
      validate(rawUrl, isProduction: isProduction) != null;

  /// Validasi redirect milik transaksi memakai `is_production` dari respons
  /// server itu sendiri, sehingga URL sandbox tidak diterima di lingkungan
  /// produksi (dan sebaliknya).
  static Uri? validateForPayment(OnlinePayment payment) =>
      validate(payment.redirectUrl, isProduction: payment.isProduction);

  static bool isAllowedForPayment(OnlinePayment payment) =>
      validateForPayment(payment) != null;
}
