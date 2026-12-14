/// Aturan murni untuk pembayaran manual (QRIS, transfer bank) dan form bukti.
///
/// Semua nominal, rekening, QRIS, dan status berasal dari server. Modul ini
/// hanya memvalidasi input sebelum dikirim dan memformat tampilan.
library;

import '../../core/api_client.dart';
import '../../models/payment_models.dart';
import '../../services/travel_api.dart';

/// Batas transaksi QRIS yang dikendalikan aplikasi (acuan Bank Indonesia).
const int kQrisMaxAmount = 10000000;

/// Rentang nominal yang diterima validator `POST /me/bookings/{id}/payments`.
const int kManualMinAmount = 1000;
const int kManualMaxAmount = 999999999999;

/// Ukuran maksimum berkas bukti: 10.240 KB (10 MB).
const int kProofMaxBytes = 10240 * 1024;
const int kSenderNameMaxLength = 100;
const int kBankNameMaxLength = 50;
const List<String> kProofExtensions = ['jpg', 'jpeg', 'png', 'pdf'];

String formatRupiah(num amount) {
  final rounded = amount.round();
  final negative = rounded < 0;
  final digits = rounded.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return '${negative ? '-' : ''}Rp $buffer';
}

/// Bilangan rupiah tanpa format untuk disalin/dikirim.
String plainRupiah(int amount) => amount.toString();

/// Hanya terima URL gambar QRIS http/https yang lengkap.
bool isValidQrisImageUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri.tryParse(trimmed);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

T? firstWhereOrNull<T>(Iterable<T> items, bool Function(T item) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}

/// Ringkasan `GET /payment-info` yang sudah dipisahkan per kanal.
///
/// `manual_payment_available` dan objek `qris` diperiksa terpisah: flag manual
/// bisa bernilai true hanya karena ada rekening bank, sehingga QRIS tidak boleh
/// ditawarkan tanpa `qris.image_url` yang sah.
class ManualPaymentOptions {
  const ManualPaymentOptions({
    required this.manualPaymentAvailable,
    required this.onlinePaymentAvailable,
    required this.bankAccounts,
    required this.qris,
    required this.merchantName,
    required this.instructions,
    required this.acceptedMethods,
  });

  const ManualPaymentOptions.empty()
    : manualPaymentAvailable = false,
      onlinePaymentAvailable = false,
      bankAccounts = const <BankAccount>[],
      qris = null,
      merchantName = null,
      instructions = '',
      acceptedMethods = const <String>[];

  factory ManualPaymentOptions.fromMap(Map<String, dynamic> info) {
    final rawAccounts = info['bank_accounts'];
    final accounts = rawAccounts is List
        ? rawAccounts
              .whereType<Map>()
              .map((e) => BankAccount.fromJson(Map<String, dynamic>.from(e)))
              .where((a) => a.isValid)
              .toList(growable: false)
        : const <BankAccount>[];

    final rawQris = info['qris'];
    String? qrisUrl;
    String? merchantName;
    if (rawQris is Map) {
      final qris = Map<String, dynamic>.from(rawQris);
      final rawUrl = qris['image_url'];
      final url = rawUrl == null ? '' : '$rawUrl'.trim();
      if (isValidQrisImageUrl(url)) qrisUrl = url;
      for (final key in const ['merchant_name', 'merchant']) {
        final raw = qris[key];
        final value = raw == null ? '' : '$raw'.trim();
        if (value.isNotEmpty) {
          merchantName = value;
          break;
        }
      }
    }

    final rawMethods = info['accepted_methods'];
    final methods = rawMethods is List
        ? rawMethods
              .map((e) => '$e'.trim())
              .where((e) => e.isNotEmpty)
              .toList(growable: false)
        : const <String>[];

    final rawInstructions = info['instructions'];
    return ManualPaymentOptions(
      manualPaymentAvailable: info['manual_payment_available'] == true,
      onlinePaymentAvailable: info['online_payment_available'] == true,
      bankAccounts: accounts,
      qris: qrisUrl == null ? null : QrisInfo(imageUrl: qrisUrl),
      merchantName: merchantName,
      instructions: rawInstructions == null
          ? ''
          : '$rawInstructions'.trim(),
      acceptedMethods: methods,
    );
  }

  final bool manualPaymentAvailable;
  final bool onlinePaymentAvailable;
  final List<BankAccount> bankAccounts;
  final QrisInfo? qris;
  final String? merchantName;
  final String instructions;
  final List<String> acceptedMethods;

  bool get allowsQris =>
      acceptedMethods.isEmpty || acceptedMethods.contains('qris');

  bool get allowsBankTransfer =>
      acceptedMethods.isEmpty || acceptedMethods.contains('bank_transfer');

  /// Transfer bank hanya untuk rekening yang lengkap dari server.
  bool get bankTransferAvailable =>
      manualPaymentAvailable && allowsBankTransfer && bankAccounts.isNotEmpty;

  /// QRIS memerlukan flag manual, kanal yang diizinkan, dan URL gambar sah.
  bool get qrisConfigured =>
      manualPaymentAvailable &&
      allowsQris &&
      qris != null &&
      isValidQrisImageUrl(qris!.imageUrl);

  bool qrisWithinLimit(num amount) =>
      amount > 0 && amount <= kQrisMaxAmount;

  bool qrisAvailableFor(num amount) =>
      qrisConfigured && qrisWithinLimit(amount);

  /// True bila nominal melebihi batas QRIS dan QRIS memang dikonfigurasi.
  bool qrisBlockedByLimit(num amount) => qrisConfigured && amount > kQrisMaxAmount;

  bool get hasAnyManual => bankTransferAvailable || qrisConfigured;

  bool get hasAnyMethod =>
      onlinePaymentAvailable || bankTransferAvailable || qrisConfigured;
}

class ProofFile {
  const ProofFile({
    required this.name,
    required this.path,
    required this.sizeBytes,
  });

  final String name;
  final String path;
  final int sizeBytes;

  String get extension {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }

  bool get isImage => extension == 'jpg' || extension == 'jpeg' || extension == 'png';

  String get sizeLabel {
    if (sizeBytes >= 1024 * 1024) {
      return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(sizeBytes / 1024).ceil()} KB';
  }
}

String? validateProofFile(ProofFile? file) {
  if (file == null) return 'Pilih bukti transfer JPG, PNG, atau PDF.';
  if (!kProofExtensions.contains(file.extension)) {
    return 'Bukti transfer harus JPG, PNG, atau PDF.';
  }
  if (file.sizeBytes <= 0) {
    return 'Berkas bukti kosong atau tidak dapat dibaca.';
  }
  if (file.sizeBytes > kProofMaxBytes) {
    return 'Ukuran bukti transfer maksimal 10.240 KB (10 MB).';
  }
  return null;
}

String dateOnlyString(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

final RegExp _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Validasi `transferred_at`: YYYY-MM-DD, bukan masa depan, dan lebih baru
/// dari satu tahun lalu (mengikuti validator `before_or_equal:today` dan
/// `after:one year ago`).
String? validateTransferredAt(String raw, {DateTime? now}) {
  final value = raw.trim();
  if (value.isEmpty) return 'Tanggal transfer wajib diisi.';
  if (!_datePattern.hasMatch(value)) {
    return 'Tanggal transfer harus berformat YYYY-MM-DD.';
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null || dateOnlyString(parsed) != value) {
    return 'Tanggal transfer tidak valid.';
  }
  final todaySource = now ?? DateTime.now();
  final today = DateTime(todaySource.year, todaySource.month, todaySource.day);
  if (parsed.isAfter(today)) {
    return 'Tanggal transfer tidak boleh di masa depan.';
  }
  final cutoff = DateTime(today.year - 1, today.month, today.day);
  if (!parsed.isAfter(cutoff)) {
    return 'Tanggal transfer tidak boleh lebih dari satu tahun lalu.';
  }
  return null;
}

class AmountValidation {
  const AmountValidation._({this.value, this.error});

  const AmountValidation.ok(int value) : this._(value: value);
  const AmountValidation.error(String message) : this._(error: message);

  final int? value;
  final String? error;

  bool get isValid => error == null && value != null;
}

/// Rentang validator: 1.000 sampai 999.999.999.999, bilangan rupiah tanpa format.
AmountValidation validateManualAmount(String raw) {
  final cleaned = raw.trim();
  if (cleaned.isEmpty) {
    return const AmountValidation.error('Jumlah transfer wajib diisi.');
  }
  if (!RegExp(r'^[0-9. ]+$').hasMatch(cleaned)) {
    return const AmountValidation.error('Jumlah transfer hanya boleh berisi angka.');
  }
  final digits = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) {
    return const AmountValidation.error('Jumlah transfer wajib diisi.');
  }
  final amount = int.tryParse(digits);
  if (amount == null) {
    return const AmountValidation.error('Jumlah transfer tidak valid.');
  }
  if (amount < kManualMinAmount) {
    return const AmountValidation.error('Jumlah transfer minimal Rp 1.000.');
  }
  if (amount > kManualMaxAmount) {
    return const AmountValidation.error(
      'Jumlah transfer melebihi batas maksimum Rp 999.999.999.999.',
    );
  }
  return AmountValidation.ok(amount);
}

String? validateSenderName(String raw) {
  final value = raw.trim();
  if (value.runes.length > kSenderNameMaxLength) {
    return 'Nama pengirim maksimal $kSenderNameMaxLength karakter.';
  }
  return null;
}

/// Satu baris `GET /me/bookings/{id}/payments` (BookingPaymentResource).
class PaymentHistoryEntry {
  const PaymentHistoryEntry({
    required this.id,
    required this.method,
    required this.methodLabel,
    required this.bankName,
    required this.senderName,
    required this.amount,
    required this.transferredAt,
    required this.status,
    required this.statusLabel,
    required this.adminNote,
    required this.verifiedAt,
    required this.createdAt,
  });

  factory PaymentHistoryEntry.fromMap(Map<String, dynamic> json) {
    String text(dynamic value) => value == null ? '' : '$value'.trim();
    final status = text(json['status']).toLowerCase();
    final rawLabel = text(json['status_label']);
    final method = text(json['method']);
    const fallbackStatus = {
      'pending': 'Menunggu verifikasi admin',
      'rejected': 'Ditolak',
      'verified': 'Terverifikasi',
    };
    const methodLabels = {
      'bank_transfer': 'Transfer Bank',
      'qris': 'QRIS',
      'midtrans': 'Pembayaran Online (Midtrans)',
    };
    final adminNote = text(json['admin_note']);
    return PaymentHistoryEntry(
      id: (json['id'] as num?)?.toInt(),
      method: method,
      methodLabel: text(json['method_label']).isNotEmpty
          ? text(json['method_label'])
          : (methodLabels[method] ?? method),
      bankName: text(json['bank_name']).isEmpty ? null : text(json['bank_name']),
      senderName: text(json['sender_name']).isEmpty
          ? null
          : text(json['sender_name']),
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      transferredAt: text(json['transferred_at']).isEmpty
          ? null
          : text(json['transferred_at']),
      status: status,
      statusLabel: rawLabel.isNotEmpty
          ? rawLabel
          : (fallbackStatus[status] ?? (status.isEmpty ? '-' : status)),
      adminNote: adminNote.isEmpty ? null : adminNote,
      verifiedAt: text(json['verified_at']).isEmpty
          ? null
          : text(json['verified_at']),
      createdAt: text(json['created_at']).isEmpty
          ? null
          : text(json['created_at']),
    );
  }

  final int? id;
  final String method;
  final String methodLabel;
  final String? bankName;
  final String? senderName;
  final double amount;
  final String? transferredAt;
  final String status;
  final String statusLabel;
  final String? adminNote;
  final String? verifiedAt;
  final String? createdAt;

  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected';
  bool get isVerified => status == 'verified';
}

/// Riwayat bukti manual lewat `GET /me/bookings/{id}/payments`.
///
/// Dipanggil lewat `client` yang sudah ada supaya tidak mengubah `travel_api.dart`
/// (pemilik W2).
Future<List<PaymentHistoryEntry>> fetchPaymentHistory(
  TravelApi api,
  int bookingId,
) async {
  final response = await api.client.get('/me/bookings/$bookingId/payments');
  final raw = response['data'];
  final List<dynamic> list;
  if (raw is List) {
    list = raw;
  } else if (raw is Map && raw['data'] is List) {
    list = raw['data'] as List;
  } else {
    list = const [];
  }
  return list
      .whereType<Map>()
      .map((e) => PaymentHistoryEntry.fromMap(Map<String, dynamic>.from(e)))
      .toList(growable: false);
}

/// Pesan aman dari ApiException untuk form bukti, termasuk 422 dan 503.
String manualPaymentErrorMessage(ApiException error) {
  final validation = error.errors.values
      .expand((messages) => messages)
      .map((m) => m.trim())
      .where((m) => m.isNotEmpty)
      .toList();
  if (validation.isNotEmpty) return validation.first;
  switch (error.statusCode) {
    case 400:
      return 'Permintaan bukti pembayaran tidak valid.';
    case 401:
      return 'Sesi berakhir. Silakan masuk kembali.';
    case 403:
      return 'Anda tidak berhak mengunggah bukti untuk pesanan ini.';
    case 404:
      return 'Pesanan tidak ditemukan.';
    case 413:
      return 'Ukuran bukti transfer terlalu besar.';
    case 429:
      return 'Terlalu banyak percobaan. Tunggu sebentar lalu coba lagi.';
    case 503:
      return 'Layanan pembayaran tidak dapat dihubungi.';
  }
  final message = error.message.trim();
  if (message.isNotEmpty) return message;
  return 'Bukti pembayaran gagal dikirim. Coba lagi.';
}
