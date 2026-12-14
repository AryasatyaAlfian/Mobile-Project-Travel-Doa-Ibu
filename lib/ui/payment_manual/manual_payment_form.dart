import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/api_client.dart';
import '../../models/payment_models.dart';
import '../../models/ticket_order.dart' hide formatRupiah;
import '../../services/travel_api.dart';
import 'payment_manual_core.dart';

const Color _bg = Color(0xFFFFF8EC);
const Color _gold = Color(0xFFECC485);
const Color _selected = Color(0xFFFBEBD0);
const Color _ink = Color(0xFF121413);

/// Form bukti pembayaran manual (QRIS atau transfer bank).
///
/// Dibuka dari layar "Pembayaran QRIS", dari pilihan Transfer Bank di dialog
/// pembayaran, atau dari Detail Order untuk melihat riwayat bukti yang sudah
/// dikirim (pending / rejected / verified).
class ManualPaymentFormPage extends StatefulWidget {
  const ManualPaymentFormPage({
    super.key,
    required this.api,
    required this.ticket,
    required this.initialMethod,
    this.options,
    this.onUpdated,
    this.pickProofFile,
    this.now,
  });

  final TravelApi api;
  final TicketOrder ticket;

  /// Kunci kanal awal: `qris` atau `bank_transfer`.
  final String initialMethod;

  /// Hasil `GET /payment-info` yang sudah dimuat pemanggil; bila null halaman
  /// memuat sendiri.
  final ManualPaymentOptions? options;
  final Future<void> Function()? onUpdated;

  /// Hook uji untuk memilih berkas tanpa platform picker.
  final Future<ProofFile?> Function()? pickProofFile;

  /// Hook uji untuk waktu saat ini.
  final DateTime Function()? now;

  @override
  State<ManualPaymentFormPage> createState() => _ManualPaymentFormPageState();
}

class _ManualPaymentFormPageState extends State<ManualPaymentFormPage> {
  late final TextEditingController _dateController;
  late final TextEditingController _amountController;
  late final TextEditingController _senderController;

  ManualPaymentOptions? _options;
  bool _optionsLoading = false;
  String? _optionsError;

  List<PaymentHistoryEntry> _history = const [];
  bool _historyLoading = true;
  String? _historyError;

  late String _method;
  BankAccount? _selectedAccount;

  ProofFile? _proof;
  String? _proofError;

  final Map<String, String> _fieldErrors = {};
  String? _formError;
  String? _statusMessage;
  bool _statusIsPending = false;

  bool _submitting = false;
  bool _pendingSubmitted = false;

  DateTime _now() => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _method = widget.initialMethod == 'qris' ? 'qris' : 'bank_transfer';
    _dateController = TextEditingController(text: dateOnlyString(_now()));
    final due = widget.ticket.amountDue;
    _amountController = TextEditingController(
      text: due != null && due > 0 ? due.round().toString() : '',
    );
    _senderController = TextEditingController();
    _options = widget.options;
    if (_options != null) {
      _applyOptions(_options!);
    } else {
      _loadOptions();
    }
    _loadHistory();
  }

  @override
  void dispose() {
    _dateController.dispose();
    _amountController.dispose();
    _senderController.dispose();
    super.dispose();
  }

  void _applyOptions(ManualPaymentOptions options) {
    final methods = _availableMethodsFor(options);
    if (methods.isNotEmpty && !methods.contains(_method)) {
      _method = methods.first;
    }
    if (_method == 'bank_transfer') {
      final accounts = options.bankAccounts;
      if (_selectedAccount == null ||
          !accounts.any((a) => identical(a, _selectedAccount))) {
        _selectedAccount = accounts.isEmpty ? null : accounts.first;
      }
    }
  }

  List<String> _availableMethodsFor(ManualPaymentOptions options) {
    final methods = <String>[];
    if (options.qrisConfigured) methods.add('qris');
    if (options.bankTransferAvailable) methods.add('bank_transfer');
    if (methods.isEmpty) return [_method];
    return methods;
  }

  List<String> get _availableMethods {
    final options = _options;
    if (options == null) return [_method];
    return _availableMethodsFor(options);
  }

  Future<void> _loadOptions() async {
    setState(() {
      _optionsLoading = true;
      _optionsError = null;
    });
    try {
      final info = await widget.api.paymentInfo();
      final options = ManualPaymentOptions.fromMap(info);
      if (!mounted) return;
      setState(() {
        _options = options;
        _optionsLoading = false;
        _applyOptions(options);
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _optionsLoading = false;
        _optionsError = manualPaymentErrorMessage(error);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _optionsLoading = false;
        _optionsError = 'Informasi pembayaran gagal dimuat.';
      });
    }
  }

  Future<void> _loadHistory() async {
    final bookingId = widget.ticket.backendBookingId;
    if (bookingId == null) {
      if (mounted) {
        setState(() {
          _historyLoading = false;
          _historyError = 'ID pesanan dari server tidak tersedia.';
        });
      }
      return;
    }
    setState(() {
      _historyLoading = true;
      _historyError = null;
    });
    try {
      final rows = await fetchPaymentHistory(widget.api, bookingId);
      if (!mounted) return;
      setState(() {
        _history = rows;
        _historyLoading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _historyLoading = false;
        _historyError = error.statusCode == 401
            ? 'Sesi berakhir. Silakan masuk kembali.'
            : 'Riwayat pembayaran gagal dimuat.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _historyLoading = false;
        _historyError = 'Riwayat pembayaran gagal dimuat.';
      });
    }
  }

  bool get _hasPendingHistory => _history.any((entry) => entry.isPending);

  bool get _locked =>
      _submitting ||
      _hasPendingHistory ||
      _pendingSubmitted ||
      _historyLoading ||
      _historyError != null;

  bool get _formEnabled =>
      !_submitting &&
      !_hasPendingHistory &&
      !_pendingSubmitted &&
      !_historyLoading &&
      _historyError == null &&
      _optionsError == null &&
      !_optionsLoading &&
      (_options?.hasAnyManual ?? false);

  Future<ProofFile?> _defaultPickProof() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kProofExtensions,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.single;
    final path = file.path;
    if (path == null || path.isEmpty) {
      throw StateError('Berkas tidak memiliki path.');
    }
    return ProofFile(name: file.name, path: path, sizeBytes: file.size);
  }

  Future<void> _pickProof() async {
    if (_locked) return;
    ProofFile? picked;
    try {
      picked = await (widget.pickProofFile ?? _defaultPickProof)();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _proofError =
            'Tidak dapat mengakses berkas. Periksa izin akses lalu coba lagi.';
      });
      return;
    }
    if (picked == null) return; // Batal memilih berkas: keadaan lama dipertahankan.
    final error = validateProofFile(picked);
    if (!mounted) return;
    if (error != null) {
      setState(() {
        _proofError = error;
      });
      return;
    }
    setState(() {
      _proof = picked;
      _proofError = null;
      _fieldErrors.remove('proof');
    });
  }

  void _removeProof() {
    if (_locked) return;
    setState(() {
      _proof = null;
      _proofError = null;
    });
  }

  Future<void> _pickDate() async {
    if (!_formEnabled) return;
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    final firstDate = DateTime(today.year - 1, today.month, today.day + 1);
    final raw = DateTime.tryParse(_dateController.text.trim());
    var initial = raw ?? today;
    if (initial.isAfter(today)) initial = today;
    if (initial.isBefore(firstDate)) initial = firstDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: firstDate,
      lastDate: today,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dateController.text = dateOnlyString(picked);
      _fieldErrors.remove('date');
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_hasPendingHistory || _pendingSubmitted) {
      setState(() {
        _formError =
            'Masih ada bukti yang menunggu verifikasi admin. Pembayaran kedua ditahan sampai admin memeriksa.';
      });
      return;
    }
    if (_historyLoading || _historyError != null) {
      setState(() {
        _formError =
            'Riwayat pembayaran belum dapat diperiksa. Muat ulang sebelum mengirim bukti baru.';
      });
      return;
    }
    final bookingId = widget.ticket.backendBookingId;
    if (bookingId == null) {
      setState(() => _formError = 'ID pesanan dari server tidak tersedia.');
      return;
    }

    final errors = <String, String>{};
    final amountResult = validateManualAmount(_amountController.text);
    if (!amountResult.isValid) {
      errors['amount'] = amountResult.error!;
    } else {
      final due = widget.ticket.amountDue;
      if (due != null && due > 0 && amountResult.value! > due.round()) {
        errors['amount'] =
            'Jumlah transfer melebihi sisa tagihan (${formatRupiah(due)}).';
      }
    }
    final dateError = validateTransferredAt(
      _dateController.text,
      now: _now(),
    );
    if (dateError != null) errors['date'] = dateError;
    final senderError = validateSenderName(_senderController.text);
    if (senderError != null) errors['sender_name'] = senderError;

    if (_method != 'qris' && _method != 'bank_transfer') {
      errors['method'] = 'Metode pembayaran tidak dikenal.';
    }
    if (_method == 'bank_transfer') {
      final account = _selectedAccount;
      if (account == null || account.bank.isEmpty) {
        errors['bank_name'] = 'Pilih bank tujuan transfer.';
      } else if (account.bank.length > kBankNameMaxLength) {
        errors['bank_name'] = 'Nama bank tujuan terlalu panjang.';
      }
    }

    final proofError = validateProofFile(_proof);
    if (proofError != null) errors['proof'] = proofError;

    if (errors.isNotEmpty) {
      setState(() {
        _fieldErrors
          ..clear()
          ..addAll(errors);
        _formError = errors.values.first;
        _statusMessage = null;
      });
      return;
    }

    final proof = _proof!;
    final amount = amountResult.value!;
    final transferredAt = DateTime.parse(_dateController.text.trim());
    final senderName = _senderController.text.trim();

    setState(() {
      _submitting = true;
      _fieldErrors.clear();
      _formError = null;
      _statusMessage = null;
      _proofError = null;
    });

    try {
      final result = await widget.api.submitManualPayment(
        bookingId: bookingId,
        method: _method,
        filePath: proof.path,
        filename: proof.name,
        amount: amount,
        transferredAt: transferredAt,
        bankName: _method == 'bank_transfer' ? _selectedAccount!.bank : null,
        senderName: senderName.isEmpty ? null : senderName,
      );
      final data = (result['data'] as Map?)?.cast<String, dynamic>() ?? const {};
      final status = (data['status'] ?? '').toString().trim().toLowerCase();
      final statusLabel = (data['status_label'] ?? '').toString().trim();
      // 201 selalu berarti bukti diterima dan menunggu verifikasi, bukan lunas.
      final pending = status.isEmpty || status == 'pending';
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _proof = null;
        _statusIsPending = pending;
        if (pending) {
          _pendingSubmitted = true;
          _statusMessage = 'Bukti terkirim. Menunggu verifikasi admin.';
        } else if (status == 'verified') {
          _statusMessage = statusLabel.isEmpty
              ? 'Pembayaran terverifikasi.'
              : statusLabel;
        } else if (status == 'rejected') {
          _statusMessage = statusLabel.isEmpty ? 'Bukti ditolak.' : statusLabel;
        } else {
          _statusMessage = statusLabel.isEmpty
              ? 'Status bukti: $status'
              : statusLabel;
        }
      });
      final onUpdated = widget.onUpdated;
      if (onUpdated != null) {
        try {
          await onUpdated();
        } catch (_) {
          // Penyegaran halaman pemanggil tidak boleh menghapus status bukti.
        }
      }
      await _loadHistory();
    } on ApiException catch (error) {
      if (!mounted) return;
      final mapped = <String, String>{};
      for (final key in const [
        'method',
        'bank_name',
        'sender_name',
        'amount',
        'transferred_at',
        'proof',
      ]) {
        final messages = error.errors[key];
        if (messages != null && messages.isNotEmpty) {
          mapped[key == 'transferred_at' ? 'date' : key] = messages.first;
        }
      }
      setState(() {
        _submitting = false;
        _fieldErrors
          ..clear()
          ..addAll(mapped);
        _formError = manualPaymentErrorMessage(error);
      });
      // Saat timeout/putus, periksa riwayat dahulu; jangan kirim ulang otomatis.
      if (mounted) await _loadHistory();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _formError = 'Bukti pembayaran gagal dikirim. Coba lagi.';
      });
      if (mounted) await _loadHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'Unggah Bukti Pembayaran',
          style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            _bookingSummary(),
            const SizedBox(height: 12),
            if (_optionsLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_optionsError != null) _banner(
              key: const Key('manual-options-error'),
              message: _optionsError!,
              color: Colors.red.shade700,
              icon: Icons.error_outline,
              actionLabel: 'Coba Lagi',
              onAction: _loadOptions,
            ),
            if (_statusMessage != null) _successBanner(),
            if (_hasPendingHistory && !_statusIsPending) _pendingBanner(),
            if (_formError != null) ...{
              const SizedBox(height: 8),
              _banner(
                key: const Key('manual-form-error'),
                message: _formError!,
                color: Colors.red.shade700,
                icon: Icons.error_outline,
              ),
            },
            const SizedBox(height: 12),
            _sectionCard(
              title: 'Data Pembayaran',
              children: [
                _methodSelector(),
                const SizedBox(height: 4),
                if (_method == 'bank_transfer') ...{
                  _bankAccounts(),
                  const SizedBox(height: 8),
                },
                _amountField(),
                const SizedBox(height: 12),
                _dateField(),
                const SizedBox(height: 12),
                _senderField(),
                const SizedBox(height: 12),
                _proofPicker(),
              ],
            ),
            const SizedBox(height: 12),
            _submitButton(),
            const SizedBox(height: 20),
            _historySection(),
          ],
        ),
      ),
    );
  }

  Widget _bookingSummary() {
    final code = widget.ticket.bookingCode;
    final due = widget.ticket.amountDue;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _selected,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _gold),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kode Pesanan',
                  style: GoogleFonts.poppins(fontSize: 11, color: Colors.black54),
                ),
                Text(
                  code,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              ],
            ),
          ),
          if (due != null && due > 0)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'Sisa tagihan',
                  style: GoogleFonts.poppins(fontSize: 11, color: Colors.black54),
                ),
                Text(
                  formatRupiah(due),
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _sectionCard({
    required String title,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _banner({
    Key? key,
    required String message,
    required Color color,
    required IconData icon,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  message,
                  style: GoogleFonts.poppins(fontSize: 12, color: color),
                ),
                if (actionLabel != null && onAction != null)
                  TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 32),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: Text(actionLabel),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _successBanner() {
    return Container(
      key: const Key('manual-form-success'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.shade300),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle_outline, color: Colors.green.shade700, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _statusMessage!,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.green.shade800,
                  ),
                ),
                if (_statusIsPending) ...{
                  const SizedBox(height: 4),
                  Text(
                    'Pembayaran belum dianggap lunas sampai admin memverifikasi bukti.',
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      color: Colors.green.shade800,
                    ),
                  ),
                },
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pendingBanner() {
    return Container(
      key: const Key('manual-pending-block'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3D6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE0A800)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.hourglass_top_rounded, color: Color(0xFF9A6700), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Masih ada bukti pembayaran yang menunggu verifikasi admin. Pengiriman bukti kedua ditahan sampai admin memeriksa.',
              style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF7A5200)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _methodSelector() {
    final options = _options;
    final methods = _availableMethods;
    if (options != null && !options.hasAnyManual) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          'Pembayaran manual belum dikonfigurasi admin. Riwayat bukti tetap dapat dilihat.',
          style: GoogleFonts.poppins(fontSize: 12, color: Colors.red.shade700),
        ),
      );
    }
    if (methods.length <= 1) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          'Metode: ${_methodLabel(_method)}',
          style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Wrap(
        spacing: 8,
        children: [
          for (final method in methods)
            ChoiceChip(
              key: Key('manual-method-$method'),
              label: Text(_methodLabel(method)),
              selected: _method == method,
              onSelected: _formEnabled
                  ? (selected) {
                      if (!selected) return;
                      setState(() {
                        _method = method;
                        _fieldErrors.remove('method');
                        _fieldErrors.remove('bank_name');
                      });
                    }
                  : null,
            ),
        ],
      ),
    );
  }

  String _methodLabel(String method) =>
      method == 'qris' ? 'QRIS' : 'Transfer Bank';

  Widget _bankAccounts() {
    final accounts = _options?.bankAccounts ?? const <BankAccount>[];
    if (accounts.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          'Rekening bank pembayaran belum dikonfigurasi admin.',
          style: GoogleFonts.poppins(fontSize: 12, color: Colors.red.shade700),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Rekening tujuan transfer',
          style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < accounts.length; i++)
          _bankRow(accounts[i], i),
        if (_fieldErrors['bank_name'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _fieldErrors['bank_name']!,
              style: TextStyle(fontSize: 12, color: Colors.red.shade700),
            ),
          ),
      ],
    );
  }

  Widget _bankRow(BankAccount account, int index) {
    final isSelected = identical(account, _selectedAccount);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        key: Key('manual-bank-$index'),
        borderRadius: BorderRadius.circular(12),
        onTap: _formEnabled
            ? () => setState(() {
                _selectedAccount = account;
                _fieldErrors.remove('bank_name');
              })
            : null,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: isSelected ? _selected : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: isSelected ? _gold : Colors.black12),
          ),
          child: Row(
            children: [
              Icon(
                isSelected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: isSelected ? const Color(0xFF9A6B1F) : Colors.black38,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.bank,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      account.accountNumber,
                      style: GoogleFonts.poppins(fontSize: 13),
                    ),
                    Text(
                      account.accountHolder,
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: Colors.black54,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: Key('manual-bank-copy-$index'),
                tooltip: 'Salin nomor rekening',
                icon: const Icon(Icons.copy_rounded, size: 20),
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: account.accountNumber),
                  );
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Nomor rekening disalin.')),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _amountField() {
    return TextField(
      key: const Key('manual-amount-field'),
      controller: _amountController,
      enabled: _formEnabled,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: InputDecoration(
        labelText: 'Jumlah yang dibayar (Rp)',
        helperText: 'Bilangan rupiah tanpa format, contoh: 1000000',
        errorText: _fieldErrors['amount'],
        filled: true,
        fillColor: const Color(0xFFFFFDF8),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _dateField() {
    return TextField(
      key: const Key('manual-date-field'),
      controller: _dateController,
      enabled: _formEnabled,
      keyboardType: TextInputType.datetime,
      decoration: InputDecoration(
        labelText: 'Tanggal transfer (YYYY-MM-DD)',
        helperText: 'Tidak boleh di masa depan atau lebih dari satu tahun lalu.',
        errorText: _fieldErrors['date'],
        filled: true,
        fillColor: const Color(0xFFFFFDF8),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        suffixIcon: IconButton(
          tooltip: 'Pilih tanggal',
          icon: const Icon(Icons.calendar_month_outlined),
          onPressed: _formEnabled ? _pickDate : null,
        ),
      ),
    );
  }

  Widget _senderField() {
    return TextField(
      key: const Key('manual-sender-field'),
      controller: _senderController,
      enabled: _formEnabled,
      maxLength: kSenderNameMaxLength,
      decoration: InputDecoration(
        labelText: 'Nama pengirim (opsional)',
        errorText: _fieldErrors['sender_name'],
        filled: true,
        fillColor: const Color(0xFFFFFDF8),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  Widget _proofPicker() {
    final proof = _proof;
    final canEdit = _formEnabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Bukti pembayaran',
          style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        if (proof == null) ...{
          OutlinedButton.icon(
            key: const Key('manual-pick-proof'),
            onPressed: canEdit ? _pickProof : null,
            icon: const Icon(Icons.attach_file),
            label: const Text('Pilih bukti transfer'),
          ),
          const SizedBox(height: 4),
          Text(
            'JPG, PNG, atau PDF • maksimal 10.240 KB (10 MB)',
            style: GoogleFonts.poppins(fontSize: 11, color: Colors.black54),
          ),
        } else ...{
          Container(
            key: const Key('manual-proof-preview'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFDF8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.black12),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: 64,
                    height: 64,
                    child: proof.isImage
                        ? Image.file(
                            File(proof.path),
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const Icon(
                              Icons.broken_image_outlined,
                              color: Colors.black38,
                            ),
                          )
                        : const Icon(
                            Icons.picture_as_pdf_outlined,
                            color: Colors.black54,
                            size: 36,
                          ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        proof.name,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        proof.sizeLabel,
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('manual-proof-replace'),
                  onPressed: canEdit ? _pickProof : null,
                  icon: const Icon(Icons.swap_horiz, size: 18),
                  label: const Text('Ganti'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('manual-proof-remove'),
                  onPressed: canEdit ? _removeProof : null,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Hapus'),
                ),
              ),
            ],
          ),
        },
        if (_proofError != null || _fieldErrors['proof'] != null) ...{
          const SizedBox(height: 4),
          Text(
            _proofError ?? _fieldErrors['proof']!,
            key: const Key('manual-proof-error'),
            style: TextStyle(fontSize: 12, color: Colors.red.shade700),
          ),
        },
      ],
    );
  }

  Widget _submitButton() {
    final label = _hasPendingHistory || _pendingSubmitted
        ? 'Menunggu verifikasi admin'
        : 'Kirim bukti untuk diverifikasi';
    return FilledButton(
      key: const Key('manual-submit'),
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFF2B2117),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: _formEnabled ? _submit : null,
      child: _submitting
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
            )
          : Text(label, style: GoogleFonts.poppins(fontWeight: FontWeight.w600)),
    );
  }

  Widget _historySection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Riwayat Pembayaran',
          style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (_historyLoading)
          const Center(child: Padding(
            padding: EdgeInsets.all(12),
            child: CircularProgressIndicator(),
          ))
        else if (_historyError != null)
          _banner(
            key: const Key('manual-history-error'),
            message: _historyError!,
            color: Colors.red.shade700,
            icon: Icons.error_outline,
            actionLabel: 'Muat ulang',
            onAction: _loadHistory,
          )
        else if (_history.isEmpty)
          Text(
            'Belum ada bukti pembayaran yang dikirim.',
            style: GoogleFonts.poppins(fontSize: 12, color: Colors.black54),
          )
        else
          for (final entry in _history) _historyCard(entry),
        if (!_historyLoading &&
            _historyError == null &&
            _history.any((e) => e.isRejected) &&
            !_hasPendingHistory)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Periksa alasan penolakan admin, lalu kirim ulang bukti yang benar.',
              style: GoogleFonts.poppins(fontSize: 11, color: Colors.black54),
            ),
          ),
      ],
    );
  }

  Widget _historyCard(PaymentHistoryEntry entry) {
    final Color color = entry.isVerified
        ? Colors.green.shade700
        : entry.isRejected
        ? Colors.red.shade700
        : const Color(0xFF9A6700);
    final Color bg = entry.isVerified
        ? Colors.green.shade50
        : entry.isRejected
        ? Colors.red.shade50
        : const Color(0xFFFFF3D6);
    return Container(
      key: Key('manual-history-${entry.id ?? entry.status}'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entry.methodLabel,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  entry.statusLabel,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            formatRupiah(entry.amount),
            style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          if (entry.transferredAt != null)
            Text(
              'Tanggal transfer: ${entry.transferredAt}',
              style: GoogleFonts.poppins(fontSize: 11, color: Colors.black54),
            ),
          if (entry.bankName != null)
            Text(
              'Bank: ${entry.bankName}',
              style: GoogleFonts.poppins(fontSize: 11, color: Colors.black54),
            ),
          if (entry.senderName != null)
            Text(
              'Pengirim: ${entry.senderName}',
              style: GoogleFonts.poppins(fontSize: 11, color: Colors.black54),
            ),
          if (entry.isRejected && entry.adminNote != null) ...{
            const SizedBox(height: 6),
            Text(
              'Alasan admin: ${entry.adminNote}',
              style: GoogleFonts.poppins(fontSize: 12, color: color),
            ),
          },
        ],
      ),
    );
  }
}
