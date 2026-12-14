import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_project_doa_ibu/models/payment_models.dart';

Map<String, dynamic> paymentJson({
  String orderId = 'TDI-12-ABC',
  int? bookingId = 12,
  String purpose = 'full',
  num amount = 10000000,
  String status = 'pending',
  String statusLabel = 'Menunggu pembayaran',
  Map<String, dynamic>? paymentDetails,
  String? redirectUrl = 'https://app.sandbox.midtrans.com/snap/v4/redirection/abc',
  bool isProduction = false,
}) =>
    {
      'id': 5,
      'booking_id': bookingId,
      'order_id': orderId,
      'purpose': purpose,
      'amount': amount,
      'status': status,
      'status_label': statusLabel,
      'payment_type': 'bank_transfer',
      'payment_type_label': 'Virtual Account',
      'payment_details': paymentDetails,
      'snap_token': 'snap-token',
      'redirect_url': redirectUrl,
      'client_key': 'Mid-client-UJI',
      'is_production': isProduction,
      'expires_at': '2026-12-16T10:00:00+07:00',
      'paid_at': null,
      'created_at': '2026-12-15T10:00:00+07:00',
    };

void main() {
  group('PaymentInfo', () {
    test('membaca flag online dan manual secara independen', () {
      final onlineOnly = PaymentInfo.fromJson({
        'manual_payment_available': false,
        'bank_accounts': const [],
        'qris': null,
        'down_payment': null,
        'installment': {'available': false, 'note': null},
        'accepted_methods': const ['bank_transfer', 'qris'],
        'online_payment_available': true,
        'midtrans': {
          'client_key': 'Mid-client-UJI',
          'is_production': false,
          'snap_js_url': 'https://app.sandbox.midtrans.com/snap/snap.js',
        },
      });
      expect(onlineOnly.hasOnlinePayment, isTrue);
      expect(onlineOnly.showBankOrQris, isFalse);
      expect(onlineOnly.bothPathsUnavailable, isFalse);

      final manualOnly = PaymentInfo.fromJson({
        'manual_payment_available': true,
        'bank_accounts': [
          {'bank': 'BCA', 'account_number': '0123456789', 'account_holder': 'PT Doa Ibu'}
        ],
        'qris': null,
        'down_payment': {'amount_per_person': 5000000},
        'installment': {'available': false, 'note': null},
        'accepted_methods': const ['bank_transfer'],
        'online_payment_available': false,
        'midtrans': null,
      });
      expect(manualOnly.hasOnlinePayment, isFalse);
      expect(manualOnly.showBankOrQris, isTrue);
      expect(manualOnly.bothPathsUnavailable, isFalse);
      expect(manualOnly.downPaymentPerPerson, 5000000);
      expect(manualOnly.bankAccounts.single.accountNumber, '0123456789');

      final none = PaymentInfo.fromJson({
        'manual_payment_available': false,
        'bank_accounts': const [],
        'qris': null,
        'down_payment': null,
        'installment': {'available': false, 'note': null},
        'accepted_methods': const [],
        'online_payment_available': false,
        'midtrans': null,
      });
      expect(none.hasOnlinePayment, isFalse);
      expect(none.showBankOrQris, isFalse);
      expect(none.bothPathsUnavailable, isTrue);
      expect(none.hasAnyPaymentPath, isFalse);
    });
  });

  group('OnlinePayment status dan detail', () {
    test('status label dari server dipakai dan status tak dikenal ditangani', () {
      final pending = OnlinePayment.fromJson(paymentJson());
      expect(pending.statusKind, OnlinePaymentStatus.pending);
      expect(pending.isPending, isTrue);
      expect(pending.isOpen, isTrue);
      expect(pending.isFinal, isFalse);
      expect(pending.displayStatusLabel, 'Menunggu pembayaran');

      final paid = OnlinePayment.fromJson(
        paymentJson(status: 'paid', statusLabel: 'Berhasil dibayar', paymentDetails: const {}),
      );
      expect(paid.statusKind, OnlinePaymentStatus.paid);
      expect(paid.isPaid, isTrue);
      expect(paid.isFinal, isTrue);
      expect(paid.displayStatusLabel, 'Berhasil dibayar');

      for (final entry in {
        'failed': OnlinePaymentStatus.failed,
        'cancelled': OnlinePaymentStatus.cancelled,
        'expired': OnlinePaymentStatus.expired,
        'refunded': OnlinePaymentStatus.refunded,
      }.entries) {
        final payment = OnlinePayment.fromJson(paymentJson(status: entry.key, statusLabel: entry.key));
        expect(payment.statusKind, entry.value);
        expect(payment.isFinal, isTrue);
      }

      final unknown = OnlinePayment.fromJson(
        paymentJson(status: 'mystery', statusLabel: ''),
      );
      expect(unknown.statusKind, OnlinePaymentStatus.unknown);
      expect(unknown.isUnknownStatus, isTrue);
      expect(unknown.isFinal, isFalse);
      expect(unknown.displayStatusLabel, 'Status tidak dikenal');

      final unknownWithServerLabel = OnlinePayment.fromJson(
        paymentJson(status: 'mystery', statusLabel: 'Status khusus merchant'),
      );
      expect(unknownWithServerLabel.displayStatusLabel, 'Status khusus merchant');
    });

    test('nomor VA dan kode bayar dibaca sebagai string dengan nol di depan utuh', () {
      final rawJson = jsonEncode(paymentJson(
        paymentDetails: {
          'va_numbers': [
            {'bank': 'bca', 'va_number': '088012345678901'},
            {'bank': 'bni', 'va_number': '9881234567'},
          ],
          'permata_va_number': '0123456789',
          'biller_code': '00123',
          'bill_key': '0987654321',
          'payment_code': '0123456789',
          'store': 'ALFAMART',
        },
      ));
      final payment = OnlinePayment.fromJson(jsonDecode(rawJson) as Map<String, dynamic>);
      final rows = payment.detailRows;
      final byLabel = {for (final row in rows) row.label: row.value};

      expect(byLabel['VA BCA'], '088012345678901');
      expect(byLabel['VA BNI'], '9881234567');
      expect(byLabel['VA Permata'], '0123456789');
      expect(byLabel['Kode Biller'], '00123');
      expect(byLabel['Nomor Bill Key'], '0987654321');
      expect(byLabel['Kode Pembayaran'], '0123456789');
      expect(byLabel['Store'], 'ALFAMART');
      expect(rows.firstWhere((row) => row.label == 'VA BCA').value.codeUnitAt(0),
          '0'.codeUnitAt(0));
    });

    test('payment_details berbentuk string JSON tetap diurai', () {
      final payment = OnlinePayment.fromJson(paymentJson()..['payment_details'] =
          jsonEncode({'va_numbers': [{'bank': 'bca', 'va_number': '00998877'}]}));
      expect(payment.detailRows.single.label, 'VA BCA');
      expect(payment.detailRows.single.value, '00998877');
    });

    test('payment_details kosong/null menghasilkan daftar kosong', () {
      final payment = OnlinePayment.fromJson(paymentJson(paymentDetails: null));
      expect(payment.detailRows, isEmpty);
      final empty = OnlinePayment.fromJson(paymentJson(paymentDetails: const {}));
      expect(empty.detailRows, isEmpty);
    });
  });

  group('BookingBilling', () {
    test('membedakan harga belum ditetapkan dari sisa nol/lunas', () {
      final unpriced = BookingBilling.fromJson({
        'price_per_person': null,
        'total_price': null,
        'paid_amount': 0,
        'remaining_amount': null,
        'payment_status': 'unpaid',
        'payment_status_label': 'Belum dibayar',
        'open_online_payment': null,
      });
      expect(unpriced.hasPriceSet, isFalse);
      expect(unpriced.remainingAmount, isNull);
      expect(unpriced.hasRemaining, isFalse);
      expect(unpriced.isPaid, isFalse);

      final paid = BookingBilling.fromJson({
        'price_per_person': 35000000,
        'total_price': 70000000,
        'paid_amount': 70000000,
        'remaining_amount': 0,
        'payment_status': 'paid',
        'payment_status_label': 'Lunas',
        'open_online_payment': null,
      });
      expect(paid.hasPriceSet, isTrue);
      expect(paid.isPaid, isTrue);
      expect(paid.hasRemaining, isFalse);
      expect(paid.hasVerifiedPayment, isTrue);

      final partial = BookingBilling.fromJson({
        'price_per_person': 35000000,
        'total_price': 70000000,
        'paid_amount': 10000000,
        'remaining_amount': 60000000,
        'payment_status': 'partially_paid',
        'payment_status_label': 'Dibayar sebagian',
        'open_online_payment': null,
      });
      expect(partial.isPaid, isFalse);
      expect(partial.remainingAmount, 60000000);
      expect(partial.hasVerifiedPayment, isTrue);
    });

    test('membaca open_online_payment sebagai transaksi yang bisa dilanjutkan', () {
      final billing = BookingBilling.fromJson({
        'price_per_person': 35000000,
        'total_price': 70000000,
        'paid_amount': 0,
        'remaining_amount': 70000000,
        'payment_status': 'unpaid',
        'payment_status_label': 'Belum dibayar',
        'open_online_payment': paymentJson(purpose: 'dp', amount: 10000000),
      });
      expect(billing.openOnlinePayment, isNotNull);
      expect(billing.openOnlinePayment!.orderId, 'TDI-12-ABC');
      expect(billing.openOnlinePayment!.purpose, 'dp');
      expect(billing.openOnlinePayment!.amountRupiah, 10000000);
    });
  });

  group('PaymentAmountRules DP dan batas QRIS', () {
    test('contoh PRD: tagihan 70 juta, DP 5 juta x 2 = 10 juta', () {
      final dp = PaymentAmountRules.dpPreviewAmount(
        remainingAmount: 70000000,
        dpPerPerson: 5000000,
        participants: 2,
        paidAmount: 0,
        canPay: true,
      );
      expect(dp, 10000000);
      expect(
        PaymentAmountRules.dpSameAsFull(
          remainingAmount: 70000000,
          dpPerPerson: 5000000,
          participants: 2,
          paidAmount: 0,
          canPay: true,
        ),
        isFalse,
      );
      expect(PaymentAmountRules.isQrisAmountAllowed(dp!), isTrue);
      expect(PaymentAmountRules.isQrisAmountAllowed(60000000), isFalse);
      final reason = PaymentAmountRules.qrisBlockedReason(60000000);
      expect(reason, isNotNull);
      expect(reason, contains('Rp10.000.000'));
      expect(reason, contains('tidak dipecah otomatis'));
    });

    test('contoh PRD: DP 10 juta x 2 = 20 juta, bukan 10 juta', () {
      final dp = PaymentAmountRules.dpPreviewAmount(
        remainingAmount: 70000000,
        dpPerPerson: 10000000,
        participants: 2,
        paidAmount: 0,
        canPay: true,
      );
      expect(dp, 20000000);
      expect(PaymentAmountRules.isQrisAmountAllowed(dp!), isFalse);
      expect(PaymentAmountRules.qrisBlockedReason(dp), contains('Rp10.000.000'));
    });

    test('DP dibatasi sisa dan tidak ditawarkan duplikat bila sama dengan sisa', () {
      final dp = PaymentAmountRules.dpPreviewAmount(
        remainingAmount: 8000000,
        dpPerPerson: 5000000,
        participants: 2,
        paidAmount: 0,
        canPay: true,
      );
      expect(dp, 8000000);
      expect(
        PaymentAmountRules.dpSameAsFull(
          remainingAmount: 8000000,
          dpPerPerson: 5000000,
          participants: 2,
          paidAmount: 0,
          canPay: true,
        ),
        isTrue,
      );
    });

    test('DP tidak tersedia bila syarat tidak terpenuhi', () {
      expect(
        PaymentAmountRules.dpPreviewAmount(
          remainingAmount: 70000000,
          dpPerPerson: 5000000,
          participants: 2,
          paidAmount: 5000000,
          canPay: true,
        ),
        isNull,
      );
      expect(
        PaymentAmountRules.dpPreviewAmount(
          remainingAmount: 70000000,
          dpPerPerson: 0,
          participants: 2,
          paidAmount: 0,
          canPay: true,
        ),
        isNull,
      );
      expect(
        PaymentAmountRules.dpPreviewAmount(
          remainingAmount: 0,
          dpPerPerson: 5000000,
          participants: 2,
          paidAmount: 0,
          canPay: true,
        ),
        isNull,
      );
      expect(
        PaymentAmountRules.dpPreviewAmount(
          remainingAmount: null,
          dpPerPerson: 5000000,
          participants: 2,
          paidAmount: 0,
          canPay: true,
        ),
        isNull,
      );
      expect(
        PaymentAmountRules.dpPreviewAmount(
          remainingAmount: 70000000,
          dpPerPerson: 5000000,
          participants: 2,
          paidAmount: 0,
          canPay: false,
        ),
        isNull,
      );
    });

    test('batas QRIS lebih rendah bila kanal menetapkan dan tidak melebihi 10 juta', () {
      expect(PaymentAmountRules.qrisLimit(), 10000000);
      expect(PaymentAmountRules.qrisLimit(channelMax: 5000000), 5000000);
      expect(PaymentAmountRules.qrisLimit(channelMax: 20000000), 10000000);
      expect(PaymentAmountRules.isQrisAmountAllowed(10000000), isTrue);
      expect(PaymentAmountRules.isQrisAmountAllowed(10000001), isFalse);
      expect(PaymentAmountRules.isQrisAmountAllowed(10000000, channelMax: 5000000), isFalse);
      expect(PaymentAmountRules.isQrisAmountAllowed(5000000, channelMax: 5000000), isTrue);
      expect(
        PaymentAmountRules.qrisBlockedReason(6000000, channelMax: 5000000),
        contains('Rp5.000.000'),
      );
      expect(PaymentAmountRules.qrisBlockedReason(0), isNotNull);
    });

    test('canPayOnline mengikuti status booking dan tagihan', () {
      BookingBilling billing({int? total = 70000000, int? remaining = 70000000, String status = 'unpaid'}) =>
          BookingBilling(
            pricePerPerson: 35000000,
            totalPrice: total,
            paidAmount: 0,
            remainingAmount: remaining,
            paymentStatus: status,
            paymentStatusLabel: status,
          );

      expect(
        PaymentAmountRules.canPayOnline(bookingStatus: 'new', billing: billing()),
        isTrue,
      );
      expect(
        PaymentAmountRules.canPayOnline(bookingStatus: 'cancelled', billing: billing()),
        isFalse,
      );
      expect(
        PaymentAmountRules.canPayOnline(
          bookingStatus: 'new',
          billing: billing(total: null, remaining: null),
        ),
        isFalse,
      );
      expect(
        PaymentAmountRules.canPayOnline(
          bookingStatus: 'new',
          billing: billing(remaining: 0, status: 'paid'),
        ),
        isFalse,
      );
      expect(
        PaymentAmountRules.canPayOnline(
          bookingStatus: 'new',
          billing: billing(status: 'waiting_verification'),
        ),
        isFalse,
      );
    });
  });
}
