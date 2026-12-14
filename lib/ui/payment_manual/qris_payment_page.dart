import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/smooth_page_route.dart';
import '../../models/payment_models.dart';
import '../../models/ticket_order.dart' hide formatRupiah;
import '../../services/travel_api.dart';
import 'manual_payment_form.dart';
import 'payment_manual_core.dart';

const Color _bg = Color(0xFFFFF8EC);
const Color _gold = Color(0xFFECC485);
const Color _selected = Color(0xFFFBEBD0);
const Color _ink = Color(0xFF121413);

/// Layar "Pembayaran QRIS" manual: menampilkan QRIS asli dari
/// `GET /payment-info` → `data.qris.image_url`, tanpa memanggil Midtrans Snap.
class QrisPaymentPage extends StatefulWidget {
  const QrisPaymentPage({
    super.key,
    required this.api,
    required this.ticket,
    required this.qris,
    this.options,
    this.merchantName,
    this.instructions = '',
    this.onUpdated,
    this.pickProofFile,
    this.now,
  });

  final TravelApi api;
  final TicketOrder ticket;
  final QrisInfo qris;
  final ManualPaymentOptions? options;
  final String? merchantName;
  final String instructions;
  final Future<void> Function()? onUpdated;
  final Future<ProofFile?> Function()? pickProofFile;
  final DateTime Function()? now;

  @override
  State<QrisPaymentPage> createState() => _QrisPaymentPageState();
}

class _QrisPaymentPageState extends State<QrisPaymentPage> {
  int _imageAttempt = 0;
  bool _imageFailed = false;

  String get _imageUrl => widget.qris.imageUrl;

  void _markImageFailed() {
    if (_imageFailed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _imageFailed) return;
      setState(() => _imageFailed = true);
    });
  }

  void _retryImage() {
    setState(() {
      _imageFailed = false;
      _imageAttempt++;
    });
  }

  Future<void> _copyAmount(int amount) async {
    await Clipboard.setData(ClipboardData(text: plainRupiah(amount)));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Nominal disalin: ${formatRupiah(amount)}')),
    );
  }

  void _openZoom() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: Colors.white,
        child: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Image.network(
                        _imageUrl,
                        key: const Key('qris-zoom-image'),
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Text(
                          'QRIS tidak dapat ditampilkan.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                right: 8,
                child: IconButton(
                  key: const Key('qris-zoom-close'),
                  tooltip: 'Tutup',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(dialogContext).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openProofForm() async {
    await Navigator.of(context).push(
      SmoothPageRoute(
        page: ManualPaymentFormPage(
          api: widget.api,
          ticket: widget.ticket,
          initialMethod: 'qris',
          options: widget.options,
          onUpdated: widget.onUpdated,
          pickProofFile: widget.pickProofFile,
          now: widget.now,
        ),
      ),
    );
    if (!mounted) return;
    final onUpdated = widget.onUpdated;
    if (onUpdated != null) {
      try {
        await onUpdated();
      } catch (_) {
        // Penyegaran tidak boleh menutup layar QRIS.
      }
    }
  }

  Future<void> _openBankTransferForm() async {
    await Navigator.of(context).push(
      SmoothPageRoute(
        page: ManualPaymentFormPage(
          api: widget.api,
          ticket: widget.ticket,
          initialMethod: 'bank_transfer',
          options: widget.options,
          onUpdated: widget.onUpdated,
          pickProofFile: widget.pickProofFile,
          now: widget.now,
        ),
      ),
    );
  }

  void _useOtherMethod() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final amount = widget.ticket.amountDue;
    final hasAmount = amount != null && amount > 0;
    final merchant = widget.merchantName?.trim();

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        leading: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Material(
            color: Colors.white,
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: 'Kembali',
              icon: const Icon(Icons.arrow_back_rounded, color: _ink),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
        title: Text(
          'Pembayaran QRIS',
          style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: _selected,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: _gold),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Kode Pesanan',
                    style: GoogleFonts.poppins(fontSize: 11, color: Colors.black54),
                  ),
                  Text(
                    widget.ticket.bookingCode,
                    key: const Key('qris-booking-code'),
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Nominal yang harus dibayar',
                    style: GoogleFonts.poppins(fontSize: 11, color: Colors.black54),
                  ),
                  Text(
                    hasAmount ? formatRupiah(amount) : 'Nominal belum tersedia',
                    key: const Key('qris-amount'),
                    style: GoogleFonts.poppins(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: _ink,
                    ),
                  ),
                  if (hasAmount) ...{
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        key: const Key('qris-copy-amount'),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: _ink,
                          side: const BorderSide(color: _gold),
                        ),
                        onPressed: () => _copyAmount(amount.round()),
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Salin nominal'),
                      ),
                    ),
                  },
                  if (merchant != null && merchant.isNotEmpty) ...{
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(
                          Icons.verified_outlined,
                          size: 18,
                          color: Color(0xFF9A6B1F),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Merchant: $merchant',
                            key: const Key('qris-merchant'),
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: _ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  },
                ],
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: _imageFailed ? _imageError() : _image(),
            ),
            if (!_imageFailed) ...{
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  key: const Key('qris-zoom'),
                  onPressed: _openZoom,
                  icon: const Icon(Icons.zoom_in_rounded),
                  label: const Text('Perbesar'),
                ),
              ),
            },
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Petunjuk Pembayaran',
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (widget.instructions.trim().isNotEmpty) ...{
                    Text(
                      widget.instructions.trim(),
                      style: GoogleFonts.poppins(fontSize: 12, color: Colors.black87),
                    ),
                    const SizedBox(height: 8),
                  },
                  _step('1', 'Buka aplikasi pembayaran lalu pilih menu Scan QR / bayar QRIS.'),
                  _step('2', 'Pindai QRIS ini atau pilih gambar QRIS dari galeri perangkat.'),
                  _step(
                    '3',
                    hasAmount
                        ? 'Periksa nama merchant, lalu masukkan nominal ${formatRupiah(amount)} bila diminta.'
                        : 'Periksa nama merchant, lalu masukkan nominal tagihan bila diminta.',
                  ),
                  _step('4', 'Periksa jumlah sebelum membayar, lalu simpan bukti pembayaran.'),
                ],
              ),
            ),
            if (_imageFailed) ...{
              const SizedBox(height: 12),
              _otherMethods(),
            },
            const SizedBox(height: 18),
            if (!_imageFailed)
              FilledButton(
                key: const Key('qris-upload-proof'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2B2117),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _openProofForm,
                child: Text(
                  'Saya Sudah Bayar • Unggah Bukti',
                  style: GoogleFonts.poppins(fontWeight: FontWeight.w600),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _image() {
    return Image.network(
      _imageUrl,
      key: ValueKey('qris-image-$_imageUrl#$_imageAttempt'),
      fit: BoxFit.contain,
      width: double.infinity,
      height: 300,
      gaplessPlayback: false,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const SizedBox(
          height: 300,
          child: Center(
            child: Icon(Icons.qr_code_2_rounded, size: 64, color: Colors.black12),
          ),
        );
      },
      errorBuilder: (_, _, _) {
        _markImageFailed();
        return const SizedBox(
          height: 300,
          child: Center(child: Text('QRIS tidak dapat dimuat.')),
        );
      },
    );
  }

  Widget _imageError() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        const Icon(Icons.qr_code_2_rounded, size: 64, color: Colors.black26),
        const SizedBox(height: 8),
        Text(
          'QRIS tidak dapat dimuat. Periksa koneksi internet lalu coba lagi.',
          key: const Key('qris-image-error'),
          textAlign: TextAlign.center,
          style: GoogleFonts.poppins(fontSize: 12, color: Colors.black87),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('qris-retry-image'),
          onPressed: _retryImage,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Coba Lagi'),
        ),
      ],
    );
  }

  Widget _otherMethods() {
    final options = widget.options;
    final bankAvailable = options?.bankTransferAvailable ?? false;
    final onlineAvailable = options?.onlinePaymentAvailable ?? false;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Metode lain yang tersedia',
            style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (bankAvailable)
            OutlinedButton.icon(
              key: const Key('qris-alt-bank'),
              onPressed: _openBankTransferForm,
              icon: const Icon(Icons.account_balance_outlined),
              label: const Text('Transfer Bank'),
            ),
          if (onlineAvailable)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'Bayar Online (Midtrans) tersedia di halaman pilihan metode.',
                style: GoogleFonts.poppins(fontSize: 11, color: Colors.black54),
              ),
            ),
          if (onlineAvailable || options == null)
            TextButton(
              key: const Key('qris-alt-other'),
              onPressed: _useOtherMethod,
              child: const Text('Pilih Metode Lain'),
            )
          else if (!bankAvailable)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Belum ada metode pembayaran lain yang tersedia. Hubungi admin untuk bantuan.',
                style: GoogleFonts.poppins(fontSize: 11, color: Colors.black54),
              ),
            ),
        ],
      ),
    );
  }

  Widget _step(String number, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: _selected,
              shape: BoxShape.circle,
            ),
            child: Text(
              number,
              style: GoogleFonts.poppins(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: _ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.poppins(fontSize: 12, color: Colors.black87),
            ),
          ),
        ],
      ),
    );
  }
}
