/// Model untuk kontrak pembayaran manual dari `GET /payment-info` dan
/// `POST /me/bookings/{id}/payments`.
///
/// Semua data rekening, QRIS, DP, dan cicilan WAJIB berasal dari server.
/// `account_number` dibaca sebagai string apa adanya supaya nol di depan tidak
/// hilang.
library;

import 'dart:convert';

import '../core/api_client.dart';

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

  /// Kedua jalur (online dan manual) tidak tersedia. UI menampilkan tagihan
  /// beserta cara kembali, bukan tombol yang seolah-olah bisa dipakai.
  bool get bothPathsUnavailable => !hasOnlinePayment && !showBankOrQris;

  /// Setidaknya satu jalur pembayaran sah tersedia dari konfigurasi server.
  bool get hasAnyPaymentPath => hasOnlinePayment || showBankOrQris;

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

/// Status transaksi Midtrans yang dikenal kontrak backend.
enum OnlinePaymentStatus { pending, paid, failed, cancelled, expired, refunded, unknown }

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
    } else if (rawDetails is String && rawDetails.trim().isNotEmpty) {
      // Sebagian respons lama menyimpan JSON sebagai string; tetap baca
      // tanpa mengubah nomor VA menjadi angka.
      try {
        final decoded = jsonDecode(rawDetails);
        if (decoded is Map) details = Map<String, dynamic>.from(decoded);
      } on FormatException {
        details = null;
      }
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

  int get amountRupiah => amount.round();

  OnlinePaymentStatus get statusKind => switch (status) {
        'pending' => OnlinePaymentStatus.pending,
        'paid' => OnlinePaymentStatus.paid,
        'failed' => OnlinePaymentStatus.failed,
        'cancelled' => OnlinePaymentStatus.cancelled,
        'expired' => OnlinePaymentStatus.expired,
        'refunded' => OnlinePaymentStatus.refunded,
        _ => OnlinePaymentStatus.unknown,
      };

  /// Label dari server (`status_label`) apa adanya; bila kosong pakai label
  /// aman berdasarkan status yang dikenal / "Status tidak dikenal".
  String get displayStatusLabel {
    final fromServer = statusLabel.trim();
    if (fromServer.isNotEmpty) return fromServer;
    return switch (statusKind) {
      OnlinePaymentStatus.pending => 'Menunggu pembayaran',
      OnlinePaymentStatus.paid => 'Berhasil dibayar',
      OnlinePaymentStatus.failed => 'Gagal',
      OnlinePaymentStatus.cancelled => 'Dibatalkan',
      OnlinePaymentStatus.expired => 'Kedaluwarsa',
      OnlinePaymentStatus.refunded => 'Dikembalikan',
      OnlinePaymentStatus.unknown => 'Status tidak dikenal',
    };
  }

  bool get isPending => statusKind == OnlinePaymentStatus.pending;
  bool get isPaid => statusKind == OnlinePaymentStatus.paid;
  bool get isFailed => statusKind == OnlinePaymentStatus.failed;
  bool get isCancelled => statusKind == OnlinePaymentStatus.cancelled;
  bool get isExpired => statusKind == OnlinePaymentStatus.expired;
  bool get isRefunded => statusKind == OnlinePaymentStatus.refunded;
  bool get isUnknownStatus => statusKind == OnlinePaymentStatus.unknown;

  /// Status final tidak boleh menampilkan instruksi pembayaran lagi.
  bool get isFinal =>
      isPaid || isFailed || isCancelled || isExpired || isRefunded;

  bool get isOpen =>
      isPending && (expiresAt == null || expiresAt!.isAfter(DateTime.now()));

  /// Nomor VA / kode bayar dari `payment_details`; string apa adanya sehingga
  /// nol di depan tidak hilang.
  List<OnlinePaymentDetailRow> get detailRows {
    final details = paymentDetails;
    if (details == null) return const [];
    String text(dynamic value) {
      if (value == null) return '';
      final raw = value is String ? value : '$value';
      return raw.trim();
    }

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

  /// Bentuk JSON kembali untuk pemanggil lama yang masih memakai Map.
  Map<String, dynamic> toJson() => {
        'id': id,
        'booking_id': bookingId,
        'order_id': orderId,
        'purpose': purpose,
        'amount': amount,
        'status': status,
        'status_label': statusLabel,
        'payment_type': paymentType,
        'payment_type_label': paymentTypeLabel,
        'payment_details': paymentDetails,
        'snap_token': snapToken,
        'redirect_url': redirectUrl,
        'client_key': clientKey,
        'is_production': isProduction,
        'expires_at': expiresAt?.toIso8601String(),
        'paid_at': paidAt?.toIso8601String(),
        'created_at': createdAt?.toIso8601String(),
      };
}

/// Hasil `POST /me/bookings/{id}/online-payments`.
class OnlinePaymentStart {
  const OnlinePaymentStart({
    required this.payment,
    required this.reused,
    this.message = '',
    this.amountChanged = false,
  });

  final OnlinePayment payment;

  /// true = HTTP 200 (transaksi terbuka dengan nominal sama dipakai ulang);
  /// false = HTTP 201 (transaksi baru).
  final bool reused;
  final String message;

  /// true bila nominal dari server berbeda dari perkiraan yang ditampilkan
  /// sebelum Snap dibuka. UI wajib meminta pengguna meninjau nominal baru.
  final bool amountChanged;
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

  /// Pesan baku saat respons 200 membawa `synced=false` di envelope terluar.
  String get statusNotice =>
      synced ? '' : 'Status terbaru belum dapat diperiksa';

  bool get needsRetry => !synced;
}

int? _asRupiah(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.round();
  final text = '$value'.trim();
  if (text.isEmpty) return null;
  return num.tryParse(text)?.round();
}

/// Ringkasan `billing` dari `GET /me/bookings/{id}`.
///
/// `total_price == null` berarti harga belum ditetapkan; `remaining_amount == 0`
/// dengan harga ada berarti sisa nol/lunas. Keduanya tidak boleh disamakan.
class BookingBilling {
  const BookingBilling({
    this.pricePerPerson,
    this.totalPrice,
    required this.paidAmount,
    this.remainingAmount,
    required this.paymentStatus,
    required this.paymentStatusLabel,
    this.openOnlinePayment,
  });

  factory BookingBilling.fromJson(Map<String, dynamic> json) {
    final rawOpen = json['open_online_payment'];
    final open = rawOpen is Map
        ? OnlinePayment.fromJson(Map<String, dynamic>.from(rawOpen))
        : null;
    return BookingBilling(
      pricePerPerson: _asRupiah(json['price_per_person']),
      totalPrice: _asRupiah(json['total_price']),
      paidAmount: _asRupiah(json['paid_amount']) ?? 0,
      remainingAmount: _asRupiah(json['remaining_amount']),
      paymentStatus: json['payment_status'] == null ? '' : '${json['payment_status']}',
      paymentStatusLabel:
          json['payment_status_label'] == null ? '' : '${json['payment_status_label']}',
      openOnlinePayment: open,
    );
  }

  final int? pricePerPerson;
  final int? totalPrice;
  final int paidAmount;
  final int? remainingAmount;
  final String paymentStatus;
  final String paymentStatusLabel;
  final OnlinePayment? openOnlinePayment;

  bool get hasPriceSet => totalPrice != null;

  bool get isPaid =>
      paymentStatus == 'paid' || (totalPrice != null && remainingAmount == 0);

  bool get hasVerifiedPayment => paidAmount > 0;

  bool get hasRemaining => remainingAmount != null && remainingAmount! > 0;
}

/// Aturan nominal DP dan batas transaksi QRIS yang dikendalikan aplikasi.
///
/// Tidak ada fungsi pemecahan pembayaran otomatis: bila nominal melebihi batas,
/// pilihan QRIS dinonaktifkan dan pengguna diarahkan ke kanal lain.
class PaymentAmountRules {
  PaymentAmountRules._();

  /// Batas Bank Indonesia saat PRD disusun: Rp10.000.000 per transaksi QRIS.
  static const int qrisMaxPerTransaction = 10000000;

  static const List<String> purposes = ['full', 'dp', 'remaining'];

  /// Pratinjau DP: `min(sisa, DP per orang × peserta)`.
  ///
  /// Null bila DP tidak memenuhi syarat: belum ada pembayaran terverifikasi,
  /// DP per orang positif, ada sisa, dan booking masih boleh dibayar.
  static int? dpPreviewAmount({
    required int? remainingAmount,
    required int dpPerPerson,
    required int participants,
    required int paidAmount,
    required bool canPay,
  }) {
    if (!canPay || paidAmount > 0 || dpPerPerson <= 0 || participants <= 0) {
      return null;
    }
    if (remainingAmount == null || remainingAmount <= 0) return null;
    final dp = dpPerPerson * participants;
    if (dp <= 0) return null;
    return dp < remainingAmount ? dp : remainingAmount;
  }

  /// true bila nominal DP sama dengan sisa penuh; UI tidak perlu menampilkan
  /// dua opsi yang menyiratkan nilai berbeda.
  static bool dpSameAsFull({
    required int? remainingAmount,
    required int dpPerPerson,
    required int participants,
    required int paidAmount,
    required bool canPay,
  }) {
    final dp = dpPreviewAmount(
      remainingAmount: remainingAmount,
      dpPerPerson: dpPerPerson,
      participants: participants,
      paidAmount: paidAmount,
      canPay: canPay,
    );
    return dp != null && remainingAmount != null && dp == remainingAmount;
  }

  /// Booking masih boleh memulai transaksi online menurut tagihan server.
  static bool canPayOnline({required String bookingStatus, required BookingBilling billing}) {
    if (bookingStatus == 'cancelled') return false;
    if (!billing.hasPriceSet || !billing.hasRemaining) return false;
    if (billing.paymentStatus == 'paid' || billing.paymentStatus == 'waiting_verification') {
      return false;
    }
    return true;
  }

  /// Batas QRIS efektif: Rp10.000.000, atau lebih rendah bila kanal menetapkan.
  static int qrisLimit({int? channelMax}) {
    if (channelMax != null && channelMax > 0 && channelMax < qrisMaxPerTransaction) {
      return channelMax;
    }
    return qrisMaxPerTransaction;
  }

  static bool isQrisAmountAllowed(int amount, {int? channelMax}) {
    if (amount <= 0) return false;
    return amount <= qrisLimit(channelMax: channelMax);
  }

  /// Alasan penonaktifan QRIS untuk nominal sekarang, atau null bila boleh.
  static String? qrisBlockedReason(int amount, {int? channelMax}) {
    if (amount <= 0) return 'Nominal pembayaran belum tersedia.';
    final limit = qrisLimit(channelMax: channelMax);
    if (amount <= limit) return null;
    return 'Nominal melebihi batas QRIS ${formatRupiah(limit)} per transaksi. '
        'Pilih metode lain atau bayar sebagian; pembayaran tidak dipecah otomatis.';
  }

  static String formatRupiah(int amount) {
    final digits = amount.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
      buffer.write(digits[i]);
    }
    return 'Rp${buffer.toString()}';
  }
}

enum OnlinePaymentErrorKind {
  alreadyPaid,
  priceNotSet,
  dpNotAvailable,
  dpAlreadyPaid,
  proofPending,
  bookingCancelled,
  onlineUnavailable,
  invalidPurpose,
  validation,
  unauthorized,
  forbidden,
  notFound,
  rateLimited,
  timeout,
  offline,
  serviceUnavailable,
  invalidResponse,
  invalidRedirect,
  staleAccount,
  invalidRequest,
  unknown,
}

/// Error jalur pembayaran online dengan pesan aman untuk ditampilkan.
///
/// Turunan [ApiException] agar pemanggil lama yang menangkap ApiException tetap
/// bekerja, sementara UI baru dapat membaca [kind].
class OnlinePaymentException extends ApiException {
  OnlinePaymentException(
    super.message, {
    required this.kind,
    super.statusCode,
    super.errors,
    super.errorCode,
    super.data,
    super.retryAfterSeconds,
    super.isTimeout,
    super.isNetwork,
  });

  final OnlinePaymentErrorKind kind;

  factory OnlinePaymentException.invalidResponse([String? message]) => OnlinePaymentException(
        message ?? 'Respons pembayaran dari server tidak valid.',
        kind: OnlinePaymentErrorKind.invalidResponse,
      );

  factory OnlinePaymentException.invalidRedirect() => OnlinePaymentException(
        'Tautan pembayaran dari server tidak valid.',
        kind: OnlinePaymentErrorKind.invalidRedirect,
      );

  factory OnlinePaymentException.staleAccount() => OnlinePaymentException(
        'Sesi akun berubah; hasil pembayaran dari akun sebelumnya diabaikan.',
        kind: OnlinePaymentErrorKind.staleAccount,
      );

  factory OnlinePaymentException.invalidRequest(String message) => OnlinePaymentException(
        message,
        kind: OnlinePaymentErrorKind.invalidRequest,
      );

  /// Memetakan error HTTP/jaringan ke kategori yang aman untuk pengguna.
  factory OnlinePaymentException.fromApiException(ApiException error) {
    if (error is OnlinePaymentException) return error;

    OnlinePaymentException build(
      OnlinePaymentErrorKind kind,
      String message, {
      int? statusCode,
    }) =>
        OnlinePaymentException(
          message,
          kind: kind,
          statusCode: statusCode ?? error.statusCode,
          errors: error.errors,
          errorCode: error.errorCode,
          data: error.data,
          retryAfterSeconds: error.retryAfterSeconds,
          isTimeout: error.isTimeout,
          isNetwork: error.isNetwork,
        );

    if (error.isTimeout) {
      return build(
        OnlinePaymentErrorKind.timeout,
        'Permintaan melewati batas waktu. Periksa status pembayaran sebelum mencoba lagi.',
      );
    }
    if (error.isNetwork) {
      return build(
        OnlinePaymentErrorKind.offline,
        'Tidak dapat terhubung ke server. Periksa koneksi internet Anda.',
      );
    }

    switch (error.statusCode) {
      case 401:
        return build(
          OnlinePaymentErrorKind.unauthorized,
          'Sesi Anda sudah berakhir. Silakan masuk kembali.',
        );
      case 403:
        return build(
          OnlinePaymentErrorKind.forbidden,
          'Anda tidak memiliki akses ke pesanan atau transaksi ini.',
        );
      case 404:
        return build(
          OnlinePaymentErrorKind.notFound,
          'Transaksi atau pesanan tidak ditemukan.',
        );
      case 429:
        return build(
          OnlinePaymentErrorKind.rateLimited,
          'Terlalu banyak permintaan. Coba lagi beberapa saat lagi.',
        );
      case 503:
        return build(
          OnlinePaymentErrorKind.serviceUnavailable,
          'Layanan pembayaran tidak dapat dihubungi.',
        );
      case 422:
        return _fromValidation(error);
    }

    if (error.statusCode != null && error.statusCode! >= 500) {
      return build(
        OnlinePaymentErrorKind.serviceUnavailable,
        'Layanan pembayaran sedang mengalami gangguan. Coba lagi beberapa saat lagi.',
      );
    }

    return build(
      OnlinePaymentErrorKind.unknown,
      error.message.trim().isEmpty
          ? 'Pembayaran online gagal diproses.'
          : error.message.trim(),
    );
  }

  static OnlinePaymentException _fromValidation(ApiException error) {
    final messages = <String>[
      ...error.errors.values
          .expand((items) => items)
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty),
      if (error.message.trim().isNotEmpty) error.message.trim(),
    ];
    final joined = messages.join(' ').toLowerCase();

    OnlinePaymentException build(OnlinePaymentErrorKind kind, String message) =>
        OnlinePaymentException(
          message,
          kind: kind,
          statusCode: 422,
          errors: error.errors,
          errorCode: error.errorCode,
          data: error.data,
          retryAfterSeconds: error.retryAfterSeconds,
        );

    if (joined.contains('sudah lunas')) {
      return build(OnlinePaymentErrorKind.alreadyPaid, 'Pemesanan ini sudah lunas.');
    }
    if (joined.contains('menunggu verifikasi') ||
        (joined.contains('bukti') && joined.contains('menunggu'))) {
      return build(
        OnlinePaymentErrorKind.proofPending,
        'Masih ada bukti transfer yang menunggu verifikasi admin.',
      );
    }
    if (joined.contains('harga') &&
        (joined.contains('belum ditetapkan') ||
            joined.contains('belum ada') ||
            joined.contains('tidak tersedia'))) {
      return build(
        OnlinePaymentErrorKind.priceNotSet,
        'Harga paket ini belum ditetapkan. Hubungi admin travel untuk tagihan.',
      );
    }
    if (joined.contains('dp sudah dibayar') ||
        (joined.contains('dp') && joined.contains('sudah dibayar'))) {
      return build(
        OnlinePaymentErrorKind.dpAlreadyPaid,
        'DP sudah dibayar. Pilih pelunasan (remaining).',
      );
    }
    if (joined.contains('nominal dp belum diatur') ||
        (joined.contains('dp') &&
            (joined.contains('belum diatur') ||
                joined.contains('tidak tersedia') ||
                joined.contains('belum tersedia')))) {
      return build(
        OnlinePaymentErrorKind.dpNotAvailable,
        'Nominal DP belum diatur admin. Pilih pembayaran penuh.',
      );
    }
    if (joined.contains('dibatalkan')) {
      return build(
        OnlinePaymentErrorKind.bookingCancelled,
        'Pemesanan ini sudah dibatalkan.',
      );
    }
    if (joined.contains('pembayaran online belum tersedia')) {
      return build(
        OnlinePaymentErrorKind.onlineUnavailable,
        'Pembayaran online belum tersedia. Silakan gunakan transfer manual.',
      );
    }
    if (joined.contains('pilihan pembayaran tidak dikenal') || joined.contains('purpose')) {
      return build(
        OnlinePaymentErrorKind.invalidPurpose,
        'Pilihan pembayaran tidak dikenal. Gunakan full, dp, atau remaining.',
      );
    }

    final serverText = messages.firstWhere(
      (item) => !_isGenericValidationMessage(item),
      orElse: () => '',
    );
    return build(
      OnlinePaymentErrorKind.validation,
      serverText.isNotEmpty ? serverText : 'Permintaan pembayaran tidak valid.',
    );
  }

  static bool _isGenericValidationMessage(String message) {
    final lower = message.toLowerCase();
    return lower.contains('the given data was invalid') ||
        lower.contains('validation failed');
  }
}
