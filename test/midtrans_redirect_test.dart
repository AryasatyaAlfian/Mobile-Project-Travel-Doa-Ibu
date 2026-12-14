import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_project_doa_ibu/models/payment_models.dart';
import 'package:mobile_project_doa_ibu/services/midtrans_redirect.dart';

void main() {
  group('MidtransRedirect.validate', () {
    test('menerima URL Snap sandbox hanya pada lingkungan sandbox', () {
      const url = 'https://app.sandbox.midtrans.com/snap/v4/redirection/abc123';
      expect(MidtransRedirect.validate(url, isProduction: false), isNotNull);
      expect(MidtransRedirect.isAllowed(url, isProduction: false), isTrue);
      expect(MidtransRedirect.validate(url, isProduction: true), isNull);
      expect(MidtransRedirect.isAllowed(url, isProduction: true), isFalse);
    });

    test('menerima URL Snap produksi hanya pada lingkungan produksi', () {
      const url = 'https://app.midtrans.com/snap/v4/redirection/abc123';
      expect(MidtransRedirect.validate(url, isProduction: true), isNotNull);
      expect(MidtransRedirect.isAllowed(url, isProduction: true), isTrue);
      expect(MidtransRedirect.validate(url, isProduction: false), isNull);
      expect(MidtransRedirect.isAllowed(url, isProduction: false), isFalse);
    });

    test('menolak scheme selain HTTPS, URL kosong/null, dan userinfo', () {
      for (final url in <String?>[
        null,
        '',
        '   ',
        'http://app.sandbox.midtrans.com/snap/v4/redirection/abc',
        'javascript:alert(1)',
        '//app.sandbox.midtrans.com/snap/v4/redirection/abc',
        'app.sandbox.midtrans.com/snap/v4/redirection/abc',
        'https://user:pass@app.sandbox.midtrans.com/snap/v4/redirection/abc',
        'https://app.sandbox.midtrans.com@evil.example/snap',
      ]) {
        expect(
          MidtransRedirect.validate(url, isProduction: false),
          isNull,
          reason: 'URL harus ditolak: $url',
        );
      }
    });

    test('menolak host lain, suffix palsu, port non-443, dan karakter aneh', () {
      for (final url in <String>[
        'https://evil.example/snap/v4/redirection/abc',
        'https://app.sandbox.midtrans.com.evil.example/snap/v4/redirection/abc',
        'https://evil-app.sandbox.midtrans.com/snap/v4/redirection/abc',
        'https://app.sandbox.midtrans.com./snap/v4/redirection/abc',
        'https://app.sandbox.midtrans.com:8443/snap/v4/redirection/abc',
        'https://app.sandbox.midtrans.com\\@evil.example/snap',
        'https://app.sandbox.midtrans.com/snap v4/redirection/abc',
        'https://evil.example/?next=https://app.sandbox.midtrans.com/snap',
      ]) {
        expect(
          MidtransRedirect.validate(url, isProduction: false),
          isNull,
          reason: 'URL harus ditolak: $url',
        );
      }
    });

    test('menerima host tidak peka huruf besar/kecil dan port 443 eksplisit', () {
      expect(
        MidtransRedirect.validate(
          'https://APP.SANDBOX.MIDTRANS.COM/snap/v4/redirection/abc',
          isProduction: false,
        ),
        isNotNull,
      );
      expect(
        MidtransRedirect.validate(
          'https://app.sandbox.midtrans.com:443/snap/v4/redirection/abc',
          isProduction: false,
        ),
        isNotNull,
      );
    });

    test('validateForPayment memakai is_production milik transaksi', () {
      const sandboxPayment = OnlinePayment(
        orderId: 'TDI-12-ABC',
        purpose: 'full',
        amount: 10000000,
        status: 'pending',
        statusLabel: 'Menunggu pembayaran',
        redirectUrl: 'https://app.sandbox.midtrans.com/snap/v4/redirection/abc',
        isProduction: false,
      );
      expect(MidtransRedirect.validateForPayment(sandboxPayment), isNotNull);
      expect(MidtransRedirect.isAllowedForPayment(sandboxPayment), isTrue);

      const mismatched = OnlinePayment(
        orderId: 'TDI-12-ABC',
        purpose: 'full',
        amount: 10000000,
        status: 'pending',
        statusLabel: 'Menunggu pembayaran',
        redirectUrl: 'https://app.sandbox.midtrans.com/snap/v4/redirection/abc',
        isProduction: true,
      );
      expect(MidtransRedirect.validate(mismatched.redirectUrl, isProduction: true), isNull);
      expect(MidtransRedirect.validateForPayment(mismatched), isNull);

      const missing = OnlinePayment(
        orderId: 'TDI-12-ABC',
        purpose: 'full',
        amount: 10000000,
        status: 'pending',
        statusLabel: 'Menunggu pembayaran',
      );
      expect(MidtransRedirect.validateForPayment(missing), isNull);
    });
  });
}
