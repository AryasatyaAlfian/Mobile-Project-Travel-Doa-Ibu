import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/api_client.dart';
import '../models/payment_models.dart';
import '../services/travel_api.dart';

/// Batas ukuran bukti pembayaran: 10 MB (sama dengan validator server).
const int kMaxPaymentProofBytes = 10 * 1024 * 1024;

/// Ekstensi bukti pembayaran yang diterima server.
const List<String> kPaymentProofExtensions = ['jpg', 'jpeg', 'png', 'pdf'];

/// Berkas bukti yang sudah dipilih pengguna.
class PickedProofFile {
  const PickedProofFile({
    required this.path,
    required this.name,
    required this.sizeBytes,
  });

  final String path;
  final String name;
  final int sizeBytes;
}

/// Sumber pemilihan berkas; dapat diganti di test tanpa plugin platform.
typedef ProofFilePicker = Future<PickedProofFile?> Function();

/// Validasi sisi klien yang mencerminkan validator multipart server.
class PaymentProofValidation {
  PaymentProofValidation._();

  static String? validateFile({required String name, required int sizeBytes}) {
    final lower = name.trim().toLowerCase();
    final dot = lower.lastIndexOf('.');
    final ext = dot == -1 ? '' : lower.substring(dot + 1);
    if (!kPaymentProofExtensions.contains(ext)) {
      return 'Bukti transfer harus JPG, PNG, atau PDF.';
    }
    if (sizeBytes <= 0) {
      return 'Berkas bukti transfer kosong.';
    }
    if (sizeBytes > kMaxPaymentProofBytes) {
      return 'Ukuran bukti transfer maksimal 10 MB.';
    }
    return null;
  }

  static int? parseAmount(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    return int.tryParse(digits);
  }

  static String? validateAmount(int? amount) {
    if (amount == null) return 'Jumlah transfer wajib diisi.';
    if (amount < 1000) return 'Jumlah transfer minimal Rp 1.000.';
    if (amount > 999999999999) return 'Jumlah transfer terlalu besar.';
    return null;
  }

  static String formatDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}

/// Form unggah bukti pembayaran manual, TERPISAH dari form booking.
///
/// Kontrak publik (lihat `docs/sprint4/payment-proof-contract.md`):
/// - [api] dan [bookingId] wajib.
/// - [initialAmount] opsional (mis. `billing.remaining_amount`).
/// - [paymentInfo] opsional; bila null form memuat `GET /payment-info` sendiri.
/// - [onSubmitted] menerima status dari server (201 → pending).
///
/// Komponen ini bisa ditanam di halaman detail pesanan milik B45 tanpa
/// menyalin logika upload.
class PaymentProofForm extends StatefulWidget {
  const PaymentProofForm({
    super.key,
    required this.api,
    required this.bookingId,
    this.initialAmount,
    this.paymentInfo,
    this.onSubmitted,
    this.onCancel,
    this.pickProof,
  });

  final TravelApi api;
  final int bookingId;
  final int? initialAmount;
  final PaymentInfo? paymentInfo;
  final ValueChanged<PaymentSubmission>? onSubmitted;
  final VoidCallback? onCancel;
  final ProofFilePicker? pickProof;

  @override
  State<PaymentProofForm> createState() => _PaymentProofFormState();
}

class _PaymentProofFormState extends State<PaymentProofForm> {
  static const Color _ink = Color(0xFF1F1F1F);
  static const Color _muted = Color(0xFF64748B);
  static const Color _primaryGold = Color(0xFFDCAE68);

  final _formKey = GlobalKey<FormState>();
  final _senderController = TextEditingController();
  final _amountController = TextEditingController();

  PaymentInfo? _info;
  bool _infoLoading = false;
  String? _infoError;

  String _method = 'bank_transfer';
  String? _selectedBank;
  DateTime _transferredAt = DateTime.now();
  PickedProofFile? _pickedFile;
  String? _fileError;
  String? _formError;
  bool _submitting = false;
  PaymentSubmission? _submission;

  @override
  void initState() {
    super.initState();
    if (widget.initialAmount != null && widget.initialAmount! > 0) {
      _amountController.text = '${widget.initialAmount}';
    }
    if (widget.paymentInfo != null) {
      _applyInfo(widget.paymentInfo!);
    } else {
      _loadInfo();
    }
  }

  @override
  void dispose() {
    _senderController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _applyInfo(PaymentInfo info) {
    _info = info;
    if (info.hasBankTransfer) {
      _method = 'bank_transfer';
      _selectedBank = info.bankAccounts.isNotEmpty ? info.bankAccounts.first.bank : null;
    } else if (info.hasQris) {
      _method = 'qris';
      _selectedBank = null;
    } else {
      _method = 'bank_transfer';
      _selectedBank = null;
    }
  }

  Future<void> _loadInfo() async {
    setState(() {
      _infoLoading = true;
      _infoError = null;
    });
    try {
      final info = await widget.api.paymentInfo();
      if (!mounted) return;
      setState(() {
        _applyInfo(info);
        _infoLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _info = null;
        _infoLoading = false;
        _infoError = e.toString();
      });
    }
  }

  Future<PickedProofFile?> _defaultPickProof() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kPaymentProofExtensions,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.single;
    return PickedProofFile(
      path: file.path ?? '',
      name: file.name,
      sizeBytes: file.size,
    );
  }

  Future<void> _pickProof() async {
    final picker = widget.pickProof ?? _defaultPickProof;
    PickedProofFile? picked;
    try {
      picked = await picker();
    } catch (_) {
      if (!mounted) return;
      setState(() => _fileError = 'Gagal memilih berkas. Coba lagi.');
      return;
    }
    if (!mounted || picked == null) return;
    final error = PaymentProofValidation.validateFile(name: picked.name, sizeBytes: picked.sizeBytes);
    setState(() {
      if (error != null) {
        _pickedFile = null;
        _fileError = error;
      } else {
        _pickedFile = picked;
        _fileError = null;
        _formError = null;
      }
    });
  }

  Future<void> _pickDate() async {
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _transferredAt.isAfter(todayDate) ? todayDate : _transferredAt,
      firstDate: DateTime(today.year - 1, today.month, today.day),
      lastDate: todayDate,
    );
    if (picked != null && mounted) {
      setState(() => _transferredAt = picked);
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final info = _info;
    if (info == null || !info.showBankOrQris) {
      setState(() => _formError = 'Pembayaran manual belum tersedia.');
      return;
    }
    final formValid = _formKey.currentState?.validate() ?? false;
    final amount = PaymentProofValidation.parseAmount(_amountController.text);
    final amountError = PaymentProofValidation.validateAmount(amount);
    String? localError;
    if (!info.hasQris && _method == 'qris') {
      localError = 'Metode QRIS tidak tersedia.';
    } else if (_method == 'bank_transfer') {
      if (!info.hasBankTransfer) {
        localError = 'Transfer bank tidak tersedia.';
      } else if (_selectedBank == null || _selectedBank!.isEmpty) {
        localError = 'Pilih bank tujuan transfer.';
      }
    }
    if (localError == null && _pickedFile == null) {
      localError = 'Unggah bukti transfer.';
    }
    if (localError == null && _pickedFile != null) {
      localError = PaymentProofValidation.validateFile(
        name: _pickedFile!.name,
        sizeBytes: _pickedFile!.sizeBytes,
      );
    }
    if (localError == null && (amountError != null || !formValid)) {
      localError = amountError ?? 'Periksa kembali data pembayaran.';
    }
    if (localError != null) {
      setState(() {
        _formError = localError;
        if (_pickedFile == null) _fileError = 'Unggah bukti transfer.';
      });
      return;
    }
    if (!formValid || _pickedFile == null || amount == null) return;

    setState(() {
      _submitting = true;
      _formError = null;
    });
    try {
      final submission = await widget.api.submitPaymentProof(
        bookingId: widget.bookingId,
        method: _method,
        bankName: _method == 'bank_transfer' ? _selectedBank : null,
        senderName: _senderController.text.trim().isEmpty ? null : _senderController.text.trim(),
        amount: amount,
        transferredAt: _transferredAt,
        proofPath: _pickedFile!.path,
        proofFilename: _pickedFile!.name,
      );
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submission = submission;
      });
      widget.onSubmitted?.call(submission);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _formError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _formError = 'Gagal mengirim bukti pembayaran. Periksa koneksi lalu coba lagi.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_infoLoading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: _primaryGold),
              SizedBox(height: 12),
              Text('Memuat info pembayaran...', style: TextStyle(fontSize: 12, color: _muted)),
            ],
          ),
        ),
      );
    }

    if (_infoError != null) {
      return Padding(
        key: const Key('proof-info-error'),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 44, color: Color(0xFFDC2626)),
            const SizedBox(height: 10),
            Text('Gagal memuat info pembayaran', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
            const SizedBox(height: 12),
            ElevatedButton(
              key: const Key('proof-info-retry'),
              onPressed: _loadInfo,
              style: ElevatedButton.styleFrom(backgroundColor: _primaryGold, foregroundColor: _ink, elevation: 0),
              child: const Text('Coba Lagi'),
            ),
          ],
        ),
      );
    }

    final info = _info;
    if (info == null || !info.showBankOrQris) {
      return Padding(
        key: const Key('proof-unavailable'),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_clock_rounded, size: 44, color: Color(0xFFB45309)),
            const SizedBox(height: 10),
            Text('Pembayaran manual belum tersedia', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
            const SizedBox(height: 6),
            Text('Admin belum mengisi rekening atau QRIS resmi.', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 12, color: _muted)),
          ],
        ),
      );
    }

    if (_submission != null) {
      return _buildSuccess(_submission!);
    }

    final showMethods = info.hasBankTransfer && info.hasQris;
    final dateLabel = PaymentProofValidation.formatDate(_transferredAt);

    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Metode Pembayaran', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
            const SizedBox(height: 8),
            if (showMethods)
              Row(
                children: [
                  Expanded(
                    child: _methodCard(
                      key: const Key('proof-method-bank'),
                      selected: _method == 'bank_transfer',
                      label: 'Transfer Bank',
                      icon: Icons.account_balance_rounded,
                      onTap: () => setState(() {
                        _method = 'bank_transfer';
                        _selectedBank ??= info.bankAccounts.isNotEmpty ? info.bankAccounts.first.bank : null;
                      }),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _methodCard(
                      key: const Key('proof-method-qris'),
                      selected: _method == 'qris',
                      label: 'QRIS',
                      icon: Icons.qr_code_2_rounded,
                      onTap: () => setState(() => _method = 'qris'),
                    ),
                  ),
                ],
              )
            else
              _methodCard(
                key: const Key('proof-method-single'),
                selected: true,
                label: info.hasBankTransfer ? 'Transfer Bank' : 'QRIS',
                icon: info.hasBankTransfer ? Icons.account_balance_rounded : Icons.qr_code_2_rounded,
                onTap: () {},
              ),
            const SizedBox(height: 16),

            if (_method == 'bank_transfer' && info.hasBankTransfer) ...[
              Text('Bank Tujuan', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final account in info.bankAccounts)
                    ChoiceChip(
                      key: ValueKey('proof-bank-${account.bank}'),
                      label: Text('${account.bank} · ${account.accountNumber}', style: GoogleFonts.poppins(fontSize: 11)),
                      selected: _selectedBank == account.bank,
                      onSelected: (_) => setState(() => _selectedBank = account.bank),
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],

            TextFormField(
              key: const Key('proof-sender-name'),
              controller: _senderController,
              maxLength: 100,
              decoration: _inputDecoration('Nama Pengirim (opsional)', 'Nama pemilik rekening pengirim', counterText: ''),
              style: GoogleFonts.poppins(fontSize: 13, color: _ink),
              validator: (v) {
                if (v != null && v.trim().length > 100) return 'Nama pengirim maksimal 100 karakter.';
                return null;
              },
            ),
            const SizedBox(height: 12),

            TextFormField(
              key: const Key('proof-amount'),
              controller: _amountController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: _inputDecoration('Jumlah Transfer (Rp)', 'contoh: 5000000'),
              style: GoogleFonts.poppins(fontSize: 13, color: _ink),
              validator: (v) => PaymentProofValidation.validateAmount(
                PaymentProofValidation.parseAmount(v ?? ''),
              ),
            ),
            const SizedBox(height: 12),

            Text('Tanggal Transfer', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
            const SizedBox(height: 8),
            InkWell(
              key: const Key('proof-date'),
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.calendar_today_outlined, size: 18, color: _muted),
                    const SizedBox(width: 10),
                    Expanded(child: Text(dateLabel, style: GoogleFonts.poppins(fontSize: 13, color: _ink))),
                    const Icon(Icons.keyboard_arrow_down_rounded, color: _muted),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            Text('Bukti Transfer', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('proof-pick-file'),
              onPressed: _submitting ? null : _pickProof,
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: Text(_pickedFile == null ? 'Pilih Bukti Transfer' : 'Ganti Bukti Transfer'),
              style: OutlinedButton.styleFrom(
                foregroundColor: _ink,
                side: const BorderSide(color: _primaryGold),
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 6),
            Text('JPG, PNG, atau PDF, maksimal 10 MB.', style: GoogleFonts.poppins(fontSize: 11, color: _muted)),
            if (_pickedFile != null) ...[
              const SizedBox(height: 8),
              Container(
                key: const Key('proof-file-name'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFE2E8F0))),
                child: Row(
                  children: [
                    const Icon(Icons.attach_file_rounded, size: 16, color: _muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_pickedFile!.name} · ${(_pickedFile!.sizeBytes / 1024).toStringAsFixed(1)} KB',
                        style: GoogleFonts.poppins(fontSize: 11.5, color: _ink),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_fileError != null) ...[
              const SizedBox(height: 8),
              Text(_fileError!, key: const Key('proof-file-error'), style: GoogleFonts.poppins(fontSize: 11.5, color: const Color(0xFFDC2626))),
            ],
            if (_formError != null) ...[
              const SizedBox(height: 12),
              Container(
                key: const Key('proof-form-error'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFDE8E8), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFF8B4B4))),
                child: Text(_formError!, style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF991B1B))),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              height: 48,
              child: ElevatedButton(
                key: const Key('proof-submit'),
                onPressed: _submitting ? null : _submit,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _primaryGold,
                  foregroundColor: _ink,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: _submitting
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: _ink))
                    : Text('Kirim Bukti Pembayaran', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700)),
              ),
            ),
            if (widget.onCancel != null) ...[
              const SizedBox(height: 8),
              TextButton(
                key: const Key('proof-cancel'),
                onPressed: _submitting ? null : widget.onCancel,
                child: Text('Batal', style: GoogleFonts.poppins(fontSize: 13, color: _muted)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSuccess(PaymentSubmission submission) {
    final statusLabel = submission.statusLabel.isEmpty ? 'Menunggu verifikasi admin' : submission.statusLabel;
    return SingleChildScrollView(
      key: const Key('proof-success'),
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          const Icon(Icons.hourglass_top_rounded, size: 56, color: Color(0xFFB45309)),
          const SizedBox(height: 12),
          Text('Bukti Pembayaran Terkirim', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700, color: _ink)),
          const SizedBox(height: 8),
          Text(
            'Status: $statusLabel',
            key: const Key('proof-success-status'),
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: const Color(0xFFB45309)),
          ),
          const SizedBox(height: 8),
          Text(
            submission.message.isNotEmpty
                ? submission.message
                : 'Bukti pembayaran sedang menunggu verifikasi admin. Status pembayaran belum dianggap selesai sampai admin memverifikasi bukti ini.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 12, color: _muted, height: 1.45),
          ),
          if (widget.onCancel != null) ...[
            const SizedBox(height: 20),
            SizedBox(
              height: 46,
              child: ElevatedButton(
                key: const Key('proof-done'),
                onPressed: widget.onCancel,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _primaryGold,
                  foregroundColor: _ink,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text('Kembali', style: GoogleFonts.poppins(fontWeight: FontWeight.w700, color: _ink)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _methodCard({
    Key? key,
    required bool selected,
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFF7EB) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? const Color(0xFFE8B972) : const Color(0xFFE2E8F0), width: selected ? 1.5 : 1),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: const Color(0xFFB57F26)),
            const SizedBox(width: 8),
            Flexible(child: Text(label, style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w600, color: _ink), overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String label, String hint, {String? counterText}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      counterText: counterText,
      filled: true,
      fillColor: Colors.white,
      labelStyle: GoogleFonts.poppins(fontSize: 12.5, color: _ink),
      hintStyle: GoogleFonts.poppins(fontSize: 12, color: _muted),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: _primaryGold, width: 1.5)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFDC2626))),
      focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFDC2626), width: 1.5)),
    );
  }
}

/// Halaman penuh untuk menampung [PaymentProofForm] (mis. dibuka dari Tiket).
class PaymentProofPage extends StatelessWidget {
  const PaymentProofPage({
    super.key,
    required this.api,
    required this.bookingId,
    this.initialAmount,
    this.onSubmitted,
  });

  final TravelApi api;
  final int bookingId;
  final int? initialAmount;
  final ValueChanged<PaymentSubmission>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8EC),
      appBar: AppBar(
        backgroundColor: const Color(0xFFFFF8EC),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text('Unggah Bukti Pembayaran', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: const Color(0xFF1F1F1F))),
        iconTheme: const IconThemeData(color: Color(0xFF1F1F1F)),
      ),
      body: SafeArea(
        child: Builder(
          builder: (context) => PaymentProofForm(
            api: api,
            bookingId: bookingId,
            initialAmount: initialAmount,
            onSubmitted: onSubmitted,
            onCancel: () => Navigator.of(context).pop(),
          ),
        ),
      ),
    );
  }
}
