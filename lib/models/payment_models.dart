/// Model untuk kontrak pembayaran manual dari `GET /payment-info` dan
/// `POST /me/bookings/{id}/payments`.
///
/// Semua data rekening, QRIS, DP, dan cicilan WAJIB berasal dari server.
/// `account_number` dibaca sebagai string apa adanya supaya nol di depan tidak
/// hilang.
library;

class BankAccount {
  const BankAccount({
    required this.bank,
    required this.accountNumber,
    required this.accountHolder,
  });

  factory BankAccount.fromJson(Map<String, dynamic> json) {
    final raw = json['account_number'];
    final number = raw is String ? raw.trim() : (raw == null ? '' : '$raw');
    return BankAccount(
      bank: json['bank'] == null ? '' : '${json['bank']}'.trim(),
      accountNumber: number,
      accountHolder:
          json['account_holder'] == null ? '' : '${json['account_holder']}'.trim(),
    );
  }

  final String bank;
  final String accountNumber;
  final String accountHolder;

  bool get isValid =>
      bank.isNotEmpty && accountNumber.isNotEmpty && accountHolder.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'bank': bank,
        'account_number': accountNumber,
        'account_holder': accountHolder,
      };
}

class QrisInfo {
  const QrisInfo({required this.imageUrl});

  factory QrisInfo.fromJson(Map<String, dynamic> json) => QrisInfo(
        imageUrl: json['image_url'] == null ? '' : '${json['image_url']}'.trim(),
      );

  final String imageUrl;

  bool get isValid => imageUrl.isNotEmpty;

  Map<String, dynamic> toJson() => {'image_url': imageUrl};
}

class DownPaymentInfo {
  const DownPaymentInfo({required this.amountPerPerson});

  factory DownPaymentInfo.fromJson(Map<String, dynamic> json) => DownPaymentInfo(
        amountPerPerson: (json['amount_per_person'] as num?)?.toInt() ?? 0,
      );

  /// Nominal DP per orang dalam rupiah, dari server.
  final int amountPerPerson;

  bool get isValid => amountPerPerson > 0;

  Map<String, dynamic> toJson() => {'amount_per_person': amountPerPerson};
}

class InstallmentInfo {
  const InstallmentInfo({required this.available, this.note});

  factory InstallmentInfo.fromJson(Map<String, dynamic> json) {
    final note = json['note'] == null ? null : '${json['note']}'.trim();
    return InstallmentInfo(
      available: json['available'] == true,
      note: note == null || note.isEmpty ? null : note,
    );
  }

  final bool available;
  final String? note;

  bool get hasNote => available && note != null && note!.isNotEmpty;

  Map<String, dynamic> toJson() => {'available': available, 'note': note};
}

class MidtransInfo {
  const MidtransInfo({
    required this.clientKey,
    required this.isProduction,
    required this.snapJsUrl,
  });

  factory MidtransInfo.fromJson(Map<String, dynamic> json) => MidtransInfo(
        clientKey: json['client_key'] == null ? '' : '${json['client_key']}'.trim(),
        isProduction: json['is_production'] == true,
        snapJsUrl: json['snap_js_url'] == null ? '' : '${json['snap_js_url']}'.trim(),
      );

  final String clientKey;
  final bool isProduction;
  final String snapJsUrl;

  bool get isValid => clientKey.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'client_key': clientKey,
        'is_production': isProduction,
        'snap_js_url': snapJsUrl,
      };
}

class PaymentInfo {
  const PaymentInfo({
    required this.manualPaymentAvailable,
    required this.bankAccounts,
    required this.qris,
    required this.instructions,
    required this.acceptedMethods,
    required this.downPayment,
    required this.installment,
    required this.onlinePaymentAvailable,
    required this.midtrans,
  });

  factory PaymentInfo.fromJson(Map<String, dynamic> json) {
    final rawAccounts = json['bank_accounts'];
    final accounts = rawAccounts is List
        ? rawAccounts
            .whereType<Map>()
            .map((e) => BankAccount.fromJson(Map<String, dynamic>.from(e)))
            .where((a) => a.isValid)
            .toList(growable: false)
        : const <BankAccount>[];

    final rawQris = json['qris'];
    final parsedQris = rawQris is Map
        ? QrisInfo.fromJson(Map<String, dynamic>.from(rawQris))
        : null;
    final qris = parsedQris != null && parsedQris.isValid ? parsedQris : null;

    final rawDp = json['down_payment'];
    final parsedDp = rawDp is Map
        ? DownPaymentInfo.fromJson(Map<String, dynamic>.from(rawDp))
        : null;
    final downPayment = parsedDp != null && parsedDp.isValid ? parsedDp : null;

    final rawInstallment = json['installment'];
    final installment = rawInstallment is Map
        ? InstallmentInfo.fromJson(Map<String, dynamic>.from(rawInstallment))
        : const InstallmentInfo(available: false);

    final rawMethods = json['accepted_methods'];
    final methods = rawMethods is List
        ? rawMethods.map((e) => '$e'.trim()).where((e) => e.isNotEmpty).toList(growable: false)
        : const <String>[];

    final rawMidtrans = json['midtrans'];
    final parsedMidtrans = rawMidtrans is Map
        ? MidtransInfo.fromJson(Map<String, dynamic>.from(rawMidtrans))
        : null;
    final midtrans = parsedMidtrans != null && parsedMidtrans.isValid ? parsedMidtrans : null;

    return PaymentInfo(
      manualPaymentAvailable: json['manual_payment_available'] == true,
      bankAccounts: accounts,
      qris: qris,
      instructions: json['instructions'] == null ? '' : '${json['instructions']}'.trim(),
      acceptedMethods: methods,
      downPayment: downPayment,
      installment: installment,
      onlinePaymentAvailable: json['online_payment_available'] == true,
      midtrans: midtrans,
    );
  }

  /// Penentu apakah menu/route pembayaran manual boleh tampil.
  final bool manualPaymentAvailable;

  /// Rekening resmi dari server (account_number tetap string).
  final List<BankAccount> bankAccounts;

  /// QRIS resmi (image_url apa adanya) atau null bila admin belum mengunggah.
  final QrisInfo? qris;

  final String instructions;

  /// Contoh: `['bank_transfer', 'qris']`.
  final List<String> acceptedMethods;

  final DownPaymentInfo? downPayment;
  final InstallmentInfo installment;

  /// Pembayaran otomatis (kartu/e-wallet/PayPal/VA) lewat Midtrans Snap.
  /// Flag ini dinamis dari server; benar-benar tampil hanya bila konfigurasi
  /// `midtrans` juga dikirim.
  final bool onlinePaymentAvailable;

  final MidtransInfo? midtrans;

  bool get hasOnlinePayment => onlinePaymentAvailable && midtrans != null;

  bool get hasBankTransfer =>
      bankAccounts.isNotEmpty &&
      (acceptedMethods.isEmpty || acceptedMethods.contains('bank_transfer'));

  bool get hasQris =>
      qris != null &&
      (acceptedMethods.isEmpty || acceptedMethods.contains('qris'));

  bool get showBankOrQris => manualPaymentAvailable && (hasBankTransfer || hasQris);

  /// Menu pembayaran tetap tersedia agar halaman bisa menjelaskan keadaan
  /// "belum tersedia" saat kedua flag false.
  bool get showPaymentEntry => true;

  int get downPaymentPerPerson => downPayment?.amountPerPerson ?? 0;
}

/// Respons `POST /me/bookings/{id}/payments`. Status 201 selalu berarti bukti
/// diterima dan **menunggu verifikasi admin**, bukan lunas.
class PaymentSubmission {
  const PaymentSubmission({
    this.id,
    required this.status,
    required this.statusLabel,
    this.message = '',
    this.method,
    this.amount,
    this.transferredAt,
  });

  factory PaymentSubmission.fromJson(
    Map<String, dynamic> data, {
    String message = '',
  }) {
    final status = (data['status'] ?? '').toString();
    final label = (data['status_label'] ?? '').toString();
    return PaymentSubmission(
      id: (data['id'] as num?)?.toInt(),
      status: status,
      statusLabel: label.isNotEmpty
          ? label
          : (status == 'pending' ? 'Menunggu verifikasi admin' : status),
      message: message,
      method: data['method']?.toString(),
      amount: (data['amount'] as num?)?.toDouble(),
      transferredAt: data['transferred_at']?.toString(),
    );
  }

  final int? id;
  final String status;
  final String statusLabel;
  final String message;
  final String? method;
  final double? amount;
  final String? transferredAt;

  bool get isPending => status == 'pending';

  /// Hanya status pending yang boleh ditampilkan sebagai "menunggu verifikasi".
  bool get isVerified => status == 'verified';
}

/// Satu baris nomor VA / kode bayar Midtrans. Nilai selalu string supaya nol
/// di depan tidak hilang.
class OnlinePaymentDetailRow {
  const OnlinePaymentDetailRow({required this.label, required this.value});

  final String label;
  final String value;
}

/// Transaksi Midtrans Snap (`/me/bookings/{id}/online-payments` dan
/// `/me/online-payments/{order_id}`).
class OnlinePayment {
  const OnlinePayment({
    this.id,
    this.bookingId,
    required this.orderId,
    required this.purpose,
    required this.amount,
    required this.status,
    required this.statusLabel,
    this.paymentType,
    this.paymentTypeLabel,
    this.paymentDetails,
    this.snapToken,
    this.redirectUrl,
    this.clientKey,
    this.isProduction = false,
    this.expiresAt,
    this.paidAt,
    this.createdAt,
  });

  factory OnlinePayment.fromJson(Map<String, dynamic> json) {
    Map<String, dynamic>? details;
    final rawDetails = json['payment_details'];
    if (rawDetails is Map) {
      details = Map<String, dynamic>.from(rawDetails);
    }
    return OnlinePayment(
      id: (json['id'] as num?)?.toInt(),
      bookingId: (json['booking_id'] as num?)?.toInt(),
      orderId: json['order_id'] == null ? '' : '${json['order_id']}',
      purpose: json['purpose'] == null ? 'full' : '${json['purpose']}',
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      status: json['status'] == null ? '' : '${json['status']}',
      statusLabel: json['status_label'] == null ? '' : '${json['status_label']}',
      paymentType: json['payment_type']?.toString(),
      paymentTypeLabel: json['payment_type_label']?.toString(),
      paymentDetails: details,
      snapToken: json['snap_token']?.toString(),
      redirectUrl: json['redirect_url']?.toString(),
      clientKey: json['client_key']?.toString(),
      isProduction: json['is_production'] == true,
      expiresAt: json['expires_at'] == null ? null : DateTime.tryParse('${json['expires_at']}'),
      paidAt: json['paid_at'] == null ? null : DateTime.tryParse('${json['paid_at']}'),
      createdAt: json['created_at'] == null ? null : DateTime.tryParse('${json['created_at']}'),
    );
  }

  final int? id;
  final int? bookingId;
  final String orderId;
  final String purpose;
  final double amount;
  final String status;
  final String statusLabel;
  final String? paymentType;
  final String? paymentTypeLabel;
  final Map<String, dynamic>? paymentDetails;
  final String? snapToken;
  final String? redirectUrl;
  final String? clientKey;
  final bool isProduction;
  final DateTime? expiresAt;
  final DateTime? paidAt;
  final DateTime? createdAt;

  bool get isPending => status == 'pending';
  bool get isPaid => status == 'paid';
  bool get isOpen =>
      isPending && (expiresAt == null || expiresAt!.isAfter(DateTime.now()));

  /// Nomor VA / kode bayar dari `payment_details`; string apa adanya.
  List<OnlinePaymentDetailRow> get detailRows {
    final details = paymentDetails;
    if (details == null) return const [];
    String text(dynamic value) => value == null ? '' : '$value'.trim();
    final rows = <OnlinePaymentDetailRow>[];

    final vaNumbers = details['va_numbers'];
    if (vaNumbers is List) {
      for (final raw in vaNumbers) {
        if (raw is! Map) continue;
        final bank = text(raw['bank']).toUpperCase();
        final number = text(raw['va_number']);
        if (number.isEmpty) continue;
        rows.add(OnlinePaymentDetailRow(
          label: bank.isEmpty ? 'Nomor VA' : 'VA $bank',
          value: number,
        ));
      }
    }
    final permata = text(details['permata_va_number']);
    if (permata.isNotEmpty) {
      rows.add(OnlinePaymentDetailRow(label: 'VA Permata', value: permata));
    }
    final biller = text(details['biller_code']);
    final billKey = text(details['bill_key']);
    if (biller.isNotEmpty) {
      rows.add(OnlinePaymentDetailRow(label: 'Kode Biller', value: biller));
    }
    if (billKey.isNotEmpty) {
      rows.add(OnlinePaymentDetailRow(label: 'Nomor Bill Key', value: billKey));
    }
    final paymentCode = text(details['payment_code']);
    final store = text(details['store']);
    if (paymentCode.isNotEmpty) {
      rows.add(OnlinePaymentDetailRow(label: 'Kode Pembayaran', value: paymentCode));
    }
    if (store.isNotEmpty) {
      rows.add(OnlinePaymentDetailRow(label: 'Store', value: store));
    }
    return rows;
  }
}

/// Hasil `POST /me/bookings/{id}/online-payments`.
class OnlinePaymentStart {
  const OnlinePaymentStart({
    required this.payment,
    required this.reused,
    this.message = '',
  });

  final OnlinePayment payment;

  /// true = HTTP 200 (transaksi terbuka dengan nominal sama dipakai ulang);
  /// false = HTTP 201 (transaksi baru).
  final bool reused;
  final String message;
}

/// Hasil `GET /me/online-payments/{order_id}`; envelope terluar `synced=false`
/// dipertahankan agar UI bisa mempertahankan status terakhir + tawarkan cek ulang.
class OnlinePaymentSync {
  const OnlinePaymentSync({
    required this.payment,
    required this.synced,
    this.message = '',
  });

  final OnlinePayment payment;
  final bool synced;
  final String message;
}
