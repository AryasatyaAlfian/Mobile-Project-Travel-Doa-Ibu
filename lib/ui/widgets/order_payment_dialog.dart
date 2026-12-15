import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/smooth_page_route.dart';
import '../../models/payment_models.dart';
import '../../models/ticket_order.dart' hide formatRupiah;
import '../../services/travel_api.dart';
import '../payment_manual/manual_payment_form.dart';
import '../payment_manual/payment_manual_core.dart';
import '../payment_manual/qris_payment_page.dart';

const Color _bg = Color(0xFFFFF8EC);
const Color _gold = Color(0xFFECC485);
const Color _selected = Color(0xFFFBEBD0);
const Color _ink = Color(0xFF121413);

class OrderPaymentDialog extends StatefulWidget {
  const OrderPaymentDialog({
    super.key,
    required this.api,
    required this.ticket,
    required this.onUpdated,
  });

  final TravelApi api;
  final TicketOrder ticket;
  final Future<void> Function() onUpdated;

  @override
  State<OrderPaymentDialog> createState() => _OrderPaymentDialogState();
}

class _OrderPaymentDialogState extends State<OrderPaymentDialog> {
  ManualPaymentOptions _options = const ManualPaymentOptions.empty();
  List<PaymentHistoryEntry> _history = const [];
  BankAccount? _selectedAccount;
  String? _selectedMethod;
  bool _loading = true;
  bool _busy = false;
  bool _navigating = false;
  int _downPaymentPerPerson = 0;
  String _onlinePurpose = 'full';
  String? _loadError;
  String? _historyError;
  String? _actionError;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _historyError = null;
      _actionError = null;
      _message = null;
      _history = const [];
      _options = const ManualPaymentOptions.empty();
      _selectedAccount = null;
      _selectedMethod = null;
      _downPaymentPerPerson = 0;
      _onlinePurpose = widget.ticket.paymentStatus == 'partially_paid'
          ? 'remaining'
          : 'full';
    });
    final Map<String, dynamic> info;
    try {
      info = await widget.api.paymentInfo();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = manualPaymentErrorMessage(error);
      });
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Informasi pembayaran gagal dimuat.';
      });
      return;
    }

    List<PaymentHistoryEntry> history = const [];
    String? historyError;
    final bookingId = widget.ticket.backendBookingId;
    if (bookingId != null) {
      try {
        history = await fetchPaymentHistory(widget.api, bookingId);
      } on ApiException catch (error) {
        historyError = error.statusCode == 401
            ? 'Sesi berakhir. Silakan masuk kembali.'
            : 'Riwayat pembayaran belum dapat diperiksa.';
      } catch (_) {
        historyError = 'Riwayat pembayaran belum dapat diperiksa.';
      }
    }
    if (!mounted) return;
    final options = ManualPaymentOptions.fromMap(info);
    final rawDp = info['down_payment'];
    final rawDpPerPerson = rawDp is Map ? rawDp['amount_per_person'] : null;
    final dpPerPerson = rawDpPerPerson is num && rawDpPerPerson > 0
        ? rawDpPerPerson.toInt()
        : 0;
    String? selected;
    if (historyError == null && !history.any((e) => e.isPending)) {
      if (options.onlinePaymentAvailable) {
        selected = 'online';
      } else if (options.bankTransferAvailable) {
        selected = 'bank_transfer';
      } else if (options.qrisAvailableFor(_dueAmount)) {
        selected = 'qris';
      }
    }
    setState(() {
      _options = options;
      _history = history;
      _historyError = historyError;
      _selectedAccount = options.bankAccounts.isEmpty
          ? null
          : options.bankAccounts.first;
      _selectedMethod = selected;
      _downPaymentPerPerson = dpPerPerson;
      _loading = false;
    });
  }

  double get _dueAmount => widget.ticket.amountDue ?? 0;

  bool get _hasPendingHistory => _history.any((entry) => entry.isPending);

  bool get _blocked =>
      _hasPendingHistory || _historyError != null || _loadError != null;

  /// Nominal DP = min(sisa, DP per orang x peserta), hanya dari server.
  /// Ditawarkan bila DP nyata (> 0) dan belum ada pembayaran terverifikasi.
  int? get _dpPreview {
    if (_downPaymentPerPerson <= 0) return null;
    final remaining = widget.ticket.amountDue;
    if (remaining == null || remaining <= 0) return null;
    final paid = widget.ticket.paidAmount ?? 0;
    if (paid > 0) return null;
    final status = widget.ticket.paymentStatus;
    if (status == 'partially_paid' ||
        status == 'paid' ||
        status == 'waiting_verification' ||
        widget.ticket.isCancelled) {
      return null;
    }
    final participants = widget.ticket.participantCount ?? 1;
    if (participants <= 0) return null;
    return PaymentAmountRules.dpPreviewAmount(
      remainingAmount: remaining.round(),
      dpPerPerson: _downPaymentPerPerson,
      participants: participants,
      paidAmount: paid.round(),
      canPay: true,
    );
  }

  bool get _canChooseOnlinePurpose =>
      widget.ticket.paymentStatus != 'partially_paid' && _dpPreview != null;

  String get _effectiveOnlinePurpose {
    if (widget.ticket.paymentStatus == 'partially_paid') return 'remaining';
    if (_dpPreview != null && _onlinePurpose == 'dp') return 'dp';
    return 'full';
  }

  Future<void> _startOnlinePayment() async {
    final bookingId = widget.ticket.backendBookingId;
    if (bookingId == null) {
      setState(() => _actionError = 'ID pesanan dari server tidak tersedia.');
      return;
    }
    setState(() {
      _busy = true;
      _actionError = null;
      _message = null;
    });
    try {
      final payment = await widget.api.startOnlinePayment(
        bookingId,
        purpose: _effectiveOnlinePurpose,
      );
      final rawUrl = payment['redirect_url'] as String?;
      final url = rawUrl == null ? null : Uri.tryParse(rawUrl.trim());
      if (url == null ||
          url.scheme != 'https' ||
          url.host.isEmpty) {
        throw ApiException('Tautan pembayaran dari server tidak valid.');
      }
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw ApiException('Halaman pembayaran tidak dapat dibuka.');
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message =
            'Halaman pembayaran dibuka. Status berubah setelah penyedia pembayaran mengonfirmasi transaksi.';
      });
      await widget.onUpdated();
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _actionError = manualPaymentErrorMessage(error);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _actionError = 'Pembayaran online gagal dimulai. Coba lagi.';
      });
    }
  }

  Future<void> _continue() async {
    if (_busy || _navigating) return;
    final method = _selectedMethod;
    if (method == null) return;
    if (method == 'online') {
      await _startOnlinePayment();
      return;
    }
    if (_blocked) return;
    if (method == 'qris') {
      final qris = _options.qris;
      if (qris == null) {
        setState(() => _actionError = 'QRIS belum dikonfigurasi admin.');
        return;
      }
      if (!_options.qrisAvailableFor(_dueAmount)) {
        setState(
          () => _actionError =
              'Nominal melebihi batas QRIS ${formatRupiah(kQrisMaxAmount)} per transaksi.',
        );
        return;
      }
    }
    setState(() {
      _navigating = true;
      _actionError = null;
      _message = null;
    });
    try {
      if (method == 'qris') {
        // Jalur QRIS manual tidak memanggil POST online-payments (Snap).
        await Navigator.of(context).push(
          SmoothPageRoute(
            page: QrisPaymentPage(
              api: widget.api,
              ticket: widget.ticket,
              qris: _options.qris!,
              options: _options,
              merchantName: _options.merchantName,
              instructions: _options.instructions,
              onUpdated: widget.onUpdated,
            ),
          ),
        );
      } else if (method == 'bank_transfer') {
        await Navigator.of(context).push(
          SmoothPageRoute(
            page: ManualPaymentFormPage(
              api: widget.api,
              ticket: widget.ticket,
              initialMethod: 'bank_transfer',
              options: _options,
              onUpdated: widget.onUpdated,
            ),
          ),
        );
      }
      if (!mounted) return;
      setState(() => _navigating = false);
      await _load();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _navigating = false;
        _actionError = 'Halaman pembayaran tidak dapat dibuka. Coba lagi.';
      });
    }
  }

  Future<void> _openHistory() async {
    if (_busy || _navigating) return;
    setState(() => _navigating = true);
    final latest = firstWhereOrNull(_history, (e) => e.isPending) ??
        firstWhereOrNull(_history, (e) => e.isRejected) ??
        (_history.isEmpty ? null : _history.first);
    final initialMethod = latest?.method == 'qris' ? 'qris' : 'bank_transfer';
    await Navigator.of(context).push(
      SmoothPageRoute(
        page: ManualPaymentFormPage(
          api: widget.api,
          ticket: widget.ticket,
          initialMethod: initialMethod,
          options: _options,
          onUpdated: widget.onUpdated,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _navigating = false);
    try {
      await widget.onUpdated();
    } catch (_) {
      // Penyegaran billing pemanggil tidak boleh menutup dialog.
    }
    if (!mounted) return;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: _bg,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight: media.height * 0.86,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Pembayaran Pesanan',
                      style: GoogleFonts.poppins(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('payment-close'),
                    tooltip: 'Tutup',
                    onPressed: _busy || _navigating
                        ? null
                        : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Flexible(
                child: _loading
                    ? const SizedBox(
                        height: 180,
                        child: Center(child: CircularProgressIndicator()),
                      )
                    : SingleChildScrollView(
                        padding: const EdgeInsets.only(top: 4),
                        child: _body(),
                      ),
              ),
              if (!_loading && _loadError == null) ...{
                const SizedBox(height: 10),
                _footer(),
              },
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _bodyChildren() {
    final options = _options;
    final children = <Widget>[];

    children.add(
      Text(
        'Status: ${widget.ticket.paymentStatusLabel ?? widget.ticket.statusLabel}',
        style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
    if (widget.ticket.amountDue != null) {
      children.add(const SizedBox(height: 2));
      children.add(
        Text(
          'Sisa tagihan: ${formatRupiah(widget.ticket.amountDue!)}',
          style: GoogleFonts.poppins(fontSize: 12),
        ),
      );
    }
    if (_actionError != null) children.add(_banner(_actionError!, isError: true));
    if (_message != null) children.add(_banner(_message!, isError: false));

    if (_hasPendingHistory) {
      children.add(const SizedBox(height: 10));
      children.add(
        Container(
          key: const Key('payment-pending-banner'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF3D6),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE0A800)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Masih ada bukti pembayaran yang menunggu verifikasi admin. Pembayaran baru ditahan sampai admin memeriksa.',
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: const Color(0xFF7A5200),
                ),
              ),
              const SizedBox(height: 6),
              OutlinedButton(
                key: const Key('payment-open-history'),
                onPressed: _openHistory,
                child: const Text('Lihat Riwayat & Bukti'),
              ),
            ],
          ),
        ),
      );
    } else if (_historyError != null) {
      children.add(const SizedBox(height: 10));
      children.add(
        Container(
          key: const Key('payment-history-error'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.red.shade50,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.red.shade200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$_historyError Muat ulang agar tidak terjadi pembayaran ganda.',
                style: GoogleFonts.poppins(fontSize: 12, color: Colors.red.shade700),
              ),
              TextButton(
                key: const Key('payment-history-retry'),
                onPressed: _load,
                child: const Text('Muat ulang'),
              ),
            ],
          ),
        ),
      );
    } else if (_history.isNotEmpty) {
      final latest = _history.first;
      children.add(const SizedBox(height: 8));
      children.add(
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('payment-history-link'),
            onPressed: _openHistory,
            icon: const Icon(Icons.receipt_long_outlined, size: 18),
            label: Text(
              'Riwayat pembayaran: ${latest.statusLabel}',
              style: GoogleFonts.poppins(fontSize: 12),
            ),
          ),
        ),
      );
    }

    if (!options.hasAnyMethod) {
      children.add(const SizedBox(height: 12));
      children.add(
        Text(
          options.manualPaymentAvailable
              ? 'Pembayaran manual belum dikonfigurasi admin.'
              : 'Metode pembayaran belum dikonfigurasi admin.',
          key: const Key('payment-no-methods'),
          style: GoogleFonts.poppins(fontSize: 12),
        ),
      );
      return children;
    }

    children.add(const SizedBox(height: 12));
    children.add(
      Text(
        'Pilih metode pembayaran',
        style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700),
      ),
    );
    children.add(const SizedBox(height: 8));

    final blocked = _blocked;
    if (options.onlinePaymentAvailable) {
      children.add(
        _methodCard(
          key: const Key('payment-method-online'),
          icon: Icons.language_rounded,
          title: 'Bayar Online',
          subtitle: 'Pilih metode di Midtrans',
          selected: _selectedMethod == 'online',
          onTap: blocked
              ? null
              : () => setState(() {
                  _selectedMethod = 'online';
                  _actionError = null;
                }),
        ),
      );
      if (!blocked &&
          _selectedMethod == 'online' &&
          _canChooseOnlinePurpose) {
        final dpAmount = _dpPreview!;
        children.add(const SizedBox(height: 2));
        children.add(
          Text(
            'Pilih jenis pembayaran online',
            style: GoogleFonts.poppins(
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        children.add(
          _purposeOption(
            value: 'full',
            title: 'Bayar Lunas · ${formatRupiah(_dueAmount)}',
            subtitle: 'Bayar seluruh sisa tagihan',
          ),
        );
        children.add(
          _purposeOption(
            value: 'dp',
            title: 'Bayar DP · ${formatRupiah(dpAmount)}',
            subtitle:
                'DP ${formatRupiah(_downPaymentPerPerson)} x ${widget.ticket.participantCount ?? 1} peserta',
          ),
        );
      } else if (!blocked &&
          _selectedMethod == 'online' &&
          widget.ticket.paymentStatus == 'partially_paid') {
        children.add(const SizedBox(height: 6));
        children.add(
          Text(
            'Pelunasan sisa tagihan: ${formatRupiah(_dueAmount)}',
            style: GoogleFonts.poppins(fontSize: 11),
          ),
        );
      }
    }

    if (options.qrisConfigured) {
      final overLimit = _dueAmount > 0 && options.qrisBlockedByLimit(_dueAmount);
      final alternatives = <String>[
        if (options.onlinePaymentAvailable) 'Bayar Online (Midtrans)',
        if (options.bankTransferAvailable) 'Transfer Bank',
      ];
      final reason = overLimit
          ? 'Nominal ${formatRupiah(_dueAmount)} melebihi batas QRIS ${formatRupiah(kQrisMaxAmount)} per transaksi. '
                '${alternatives.isEmpty ? 'Belum ada metode lain yang tersedia.' : 'Gunakan ${alternatives.join(' atau ')}.'}'
          : null;
      children.add(
        _methodCard(
          key: const Key('payment-method-qris'),
          icon: Icons.qr_code_2_rounded,
          title: 'QRIS',
          subtitle: 'Pindai QRIS • Unggah bukti',
          selected: _selectedMethod == 'qris',
          disabledNote: reason,
          onTap: blocked || overLimit
              ? null
              : () => setState(() {
                  _selectedMethod = 'qris';
                  _actionError = null;
                }),
        ),
      );
    }

    if (options.bankTransferAvailable) {
      children.add(
        _methodCard(
          key: const Key('payment-method-bank'),
          icon: Icons.account_balance_outlined,
          title: 'Transfer Bank',
          subtitle: 'Transfer manual • Unggah bukti',
          selected: _selectedMethod == 'bank_transfer',
          onTap: blocked
              ? null
              : () => setState(() {
                  _selectedMethod = 'bank_transfer';
                  _actionError = null;
                }),
        ),
      );
      if (_selectedMethod == 'bank_transfer' && !blocked) {
        children.add(const SizedBox(height: 4));
        children.add(
          Text(
            'Rekening tujuan transfer',
            style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        );
        for (var i = 0; i < options.bankAccounts.length; i++) {
          children.add(_bankRow(options.bankAccounts[i], i));
        }
      }
    }
    return children;
  }

  Widget _body() {
    if (_loadError != null) {
      return Column(
        key: const Key('payment-load-error'),
        children: [
          const SizedBox(height: 16),
          const Icon(Icons.error_outline, size: 40, color: Colors.black38),
          const SizedBox(height: 8),
          Text(
            _loadError!,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 12),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('payment-retry-load'),
            onPressed: _load,
            child: const Text('Coba Lagi'),
          ),
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _bodyChildren(),
    );
  }

  Widget _footer() {
    final label = _selectedMethod == 'bank_transfer'
        ? 'Unggah Bukti'
        : 'Bayar Sekarang';
    final canContinue =
        !_busy && !_navigating && !_blocked && _selectedMethod != null;
    return Row(
      children: [
        OutlinedButton(
          key: const Key('payment-cancel'),
          onPressed: _busy || _navigating
              ? null
              : () => Navigator.pop(context),
          child: const Text('Batalkan'),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton(
            key: const Key('payment-continue'),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF2B2117),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: canContinue ? _continue : null,
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    label,
                    style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _banner(String text, {required bool isError}) {
    final color = isError ? Colors.red.shade700 : Colors.green.shade700;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        text,
        style: GoogleFonts.poppins(fontSize: 12, color: color),
      ),
    );
  }

  Widget _purposeOption({
    required String value,
    required String title,
    required String subtitle,
  }) {
    final selected = _onlinePurpose == value;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: selected ? _selected : Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: Key('payment-purpose-$value'),
          borderRadius: BorderRadius.circular(12),
          onTap: _busy
              ? null
              : () => setState(() {
                  _onlinePurpose = value;
                  _actionError = null;
                }),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? _gold : Colors.black12,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 20,
                  color: selected ? _ink : Colors.black38,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: _ink,
                        ),
                      ),
                      Text(
                        subtitle,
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
        ),
      ),
    );
  }

  Widget _methodCard({
    required Key key,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback? onTap,
    String? disabledNote,
  }) {
    final enabled = onTap != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? _selected : Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? _gold
                    : enabled
                    ? Colors.black12
                    : Colors.black12,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _bg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        icon,
                        color: enabled ? _ink : Colors.black38,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: enabled ? _ink : Colors.black45,
                            ),
                          ),
                          Text(
                            subtitle,
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: selected ? _ink : Colors.black38,
                    ),
                  ],
                ),
                if (disabledNote != null) ...{
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF3D6),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      disabledNote,
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: const Color(0xFF7A5200),
                      ),
                    ),
                  ),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _bankRow(BankAccount account, int index) {
    final selected = identical(account, _selectedAccount);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
        key: Key('dialog-bank-$index'),
        borderRadius: BorderRadius.circular(12),
        onTap: _busy
            ? null
            : () => setState(() => _selectedAccount = account),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected ? _selected : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? _gold : Colors.black12),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                size: 20,
                color: selected ? const Color(0xFF9A6B1F) : Colors.black38,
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
                key: Key('dialog-bank-copy-$index'),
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
}
