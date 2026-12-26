import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../models/ticket_order.dart';
import '../../services/travel_api.dart';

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
  final _amountController = TextEditingController();
  final _senderController = TextEditingController();
  Map<String, dynamic> _info = const {};
  List<Map<String, dynamic>> _accounts = const [];
  String? _selectedAccount;
  String _method = 'bank_transfer';
  PlatformFile? _proof;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    final amount = widget.ticket.amountDue;
    if (amount != null && amount > 0) {
      _amountController.text = amount.round().toString();
    }
    _loadPaymentInfo();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _senderController.dispose();
    super.dispose();
  }

  Future<void> _loadPaymentInfo() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final info = await widget.api.paymentInfo();
      final accounts =
          (info['bank_accounts'] as List?)
              ?.whereType<Map>()
              .map((item) => item.cast<String, dynamic>())
              .toList() ??
          const <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _info = info;
        _accounts = accounts;
        _selectedAccount = accounts.isEmpty
            ? null
            : accounts.first['bank'] as String?;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Informasi pembayaran gagal dimuat.';
        });
      }
    }
  }

  Future<void> _startOnlinePayment() async {
    final bookingId = widget.ticket.backendBookingId;
    if (bookingId == null) {
      setState(() => _error = 'ID pesanan dari server tidak tersedia.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final payment = await widget.api.startOnlinePayment(
        bookingId,
        purpose: widget.ticket.paymentStatus == 'partially_paid'
            ? 'remaining'
            : 'full',
      );
      final rawUrl = payment['redirect_url'] as String?;
      final url = rawUrl == null ? null : Uri.tryParse(rawUrl);
      if (url == null || !url.hasScheme) {
        throw ApiException('Tautan pembayaran dari server tidak valid.');
      }
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw ApiException('Halaman pembayaran tidak dapat dibuka.');
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _message =
              'Halaman pembayaran dibuka. Status berubah setelah penyedia pembayaran mengonfirmasi transaksi.';
        });
        await widget.onUpdated();
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Pembayaran online gagal dimulai. Coba lagi.';
        });
      }
    }
  }

  Future<void> _pickProof() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'pdf'],
    );
    if (result == null || result.files.isEmpty) return;
    if (mounted) setState(() => _proof = result.files.single);
  }

  Future<void> _submitProof() async {
    final bookingId = widget.ticket.backendBookingId;
    final path = _proof?.path;
    final amount = int.tryParse(
      _amountController.text.replaceAll(RegExp(r'\D'), ''),
    );
    if (bookingId == null) {
      setState(() => _error = 'ID pesanan dari server tidak tersedia.');
      return;
    }
    if (amount == null || amount < 1000) {
      setState(() => _error = 'Masukkan jumlah transfer yang valid.');
      return;
    }
    if (path == null || path.isEmpty) {
      setState(() => _error = 'Pilih bukti transfer JPG, PNG, atau PDF.');
      return;
    }
    if (_method == 'bank_transfer' && _selectedAccount == null) {
      setState(
        () => _error = 'Tidak ada rekening bank pembayaran yang dikonfigurasi.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      final result = await widget.api.submitManualPayment(
        bookingId: bookingId,
        method: _method,
        filePath: path,
        filename: _proof!.name,
        amount: amount,
        transferredAt: DateTime.now(),
        bankName: _method == 'bank_transfer' ? _selectedAccount : null,
        senderName: _senderController.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = result['message'] as String;
        _proof = null;
      });
      await widget.onUpdated();
    } on ApiException catch (error) {
      final validationErrors = error.errors.values
          .expand((messages) => messages)
          .toList();
      if (mounted) {
        setState(() {
          _busy = false;
          _error = validationErrors.isEmpty
              ? error.message
              : validationErrors.first;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Bukti pembayaran gagal dikirim. Coba lagi.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final onlineAvailable = _info['online_payment_available'] == true;
    final manualAvailable = _info['manual_payment_available'] == true;
    final qris = (_info['qris'] as Map?)?.cast<String, dynamic>();
    final amountDue = widget.ticket.amountDue;

    return AlertDialog(
      title: Text(
        'Pembayaran Pesanan',
        style: GoogleFonts.poppins(fontWeight: FontWeight.w700),
      ),
      content: SizedBox(
        width: 420,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Status: ${widget.ticket.paymentStatusLabel ?? widget.ticket.statusLabel}',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (amountDue != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Sisa tagihan: Rp ${amountDue.toStringAsFixed(0)}',
                        style: GoogleFonts.poppins(fontSize: 12),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                    ],
                    if (_message != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _message!,
                        style: const TextStyle(color: Colors.green),
                      ),
                    ],
                    if (!onlineAvailable && !manualAvailable) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Metode pembayaran belum dikonfigurasi oleh admin.',
                      ),
                    ],
                    if (onlineAvailable) ...[
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: _busy ? null : _startOnlinePayment,
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Bayar melalui Midtrans'),
                      ),
                    ],
                    if (manualAvailable) ...[
                      const Divider(height: 28),
                      const Text(
                        'Pembayaran manual',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      if (_accounts.isNotEmpty)
                        DropdownButtonFormField<String>(
                          initialValue: _selectedAccount,
                          decoration: const InputDecoration(
                            labelText: 'Rekening tujuan',
                          ),
                          items: _accounts.map((account) {
                            final bank = account['bank'] as String? ?? '';
                            final number =
                                account['account_number'] as String? ?? '';
                            final holder =
                                account['account_holder'] as String? ?? '';
                            return DropdownMenuItem(
                              value: bank,
                              child: Text(
                                '$bank · $number · $holder',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: _busy
                              ? null
                              : (value) => setState(() {
                                  _selectedAccount = value;
                                  _method = 'bank_transfer';
                                }),
                        ),
                      if (qris?['image_url'] is String) ...[
                        const SizedBox(height: 8),
                        Image.network(
                          qris!['image_url'] as String,
                          height: 150,
                          errorBuilder: (_, _, _) =>
                              const Text('QRIS tidak dapat ditampilkan.'),
                        ),
                        TextButton(
                          onPressed: () => setState(() => _method = 'qris'),
                          child: const Text('Pilih QRIS'),
                        ),
                      ],
                      TextField(
                        controller: _amountController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Jumlah yang ditransfer (Rp)',
                        ),
                      ),
                      TextField(
                        controller: _senderController,
                        decoration: const InputDecoration(
                          labelText: 'Nama pengirim (opsional)',
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _pickProof,
                        icon: const Icon(Icons.attach_file),
                        label: Text(_proof?.name ?? 'Pilih bukti transfer'),
                      ),
                      Text(
                        (_info['instructions'] as String?) ?? '',
                        style: GoogleFonts.poppins(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: _busy ? null : _submitProof,
                        child: _busy
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text('Kirim bukti untuk diverifikasi'),
                      ),
                    ],
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Tutup'),
        ),
      ],
    );
  }
}
