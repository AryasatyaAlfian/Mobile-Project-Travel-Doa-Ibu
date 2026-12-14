import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../models/payment_models.dart';
import '../services/midtrans_redirect.dart';
import '../services/travel_api.dart';

typedef ExternalUrlOpener = Future<bool> Function(Uri uri);

/// Halaman checkout Midtrans Snap.
///
/// Kontrak:
/// - transaksi baru: `POST /me/bookings/{id}/online-payments` body hanya
///   `{"purpose": "full"|"dp"|"remaining"}` (nominal dihitung server).
/// - melanjutkan transaksi terbuka: cukup bawa `openPayment` dari
///   `billing.open_online_payment`; TIDAK ada POST baru.
/// - `redirect_url` hanya dibuka setelah host Midtrans tervalidasi, lewat
///   browser/Custom Tab tanpa header Authorization aplikasi.
/// - sinkronisasi status: `GET /me/online-payments/{order_id}` saat kembali
///   dari checkout, app resume, atau tombol cek status. `synced=false`
///   mempertahankan status terakhir dan menawarkan "Cek Ulang".
class OnlinePaymentCheckoutPage extends StatefulWidget {
  const OnlinePaymentCheckoutPage({
    super.key,
    required this.api,
    required this.bookingId,
    required this.purpose,
    this.openPayment,
    this.onPaymentChanged,
    this.openUrl,
  });

  final TravelApi api;
  final int bookingId;

  /// `full`, `dp`, atau `remaining`.
  final String purpose;

  /// Bila diisi (dari `billing.open_online_payment`), halaman hanya
  /// melanjutkan transaksi ini tanpa POST baru.
  final OnlinePayment? openPayment;

  final ValueChanged<OnlinePayment>? onPaymentChanged;
  final ExternalUrlOpener? openUrl;

  @override
  State<OnlinePaymentCheckoutPage> createState() => _OnlinePaymentCheckoutPageState();
}

class _OnlinePaymentCheckoutPageState extends State<OnlinePaymentCheckoutPage>
    with WidgetsBindingObserver {
  static const Color _bg = Color(0xFFFFF8EC);
  static const Color _ink = Color(0xFF1F1F1F);
  static const Color _muted = Color(0xFF64748B);
  static const Color _primaryGold = Color(0xFFDCAE68);

  OnlinePayment? _payment;
  bool _starting = false;
  bool _syncing = false;
  bool _launchedOnce = false;
  bool? _reused;
  String? _error;
  String? _syncNotice;
  bool _syncFailed = false;

  bool get _isContinue => widget.openPayment != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _payment = widget.openPayment;
    if (_payment == null) {
      _start();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _payment != null) {
      _sync();
    }
  }

  Future<void> _start() async {
    if (_starting) return;
    setState(() {
      _starting = true;
      _error = null;
      _reused = null;
      _syncFailed = false;
      _syncNotice = null;
    });
    try {
      final result = await widget.api.startOnlinePayment(
        bookingId: widget.bookingId,
        purpose: widget.purpose,
      );
      if (!mounted) return;
      setState(() {
        _payment = result.payment;
        _reused = result.reused;
        _starting = false;
        _error = null;
      });
      widget.onPaymentChanged?.call(result.payment);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = 'Gagal membuat transaksi pembayaran online. Periksa koneksi lalu coba lagi.';
      });
    }
  }

  Future<bool> _defaultOpenUrl(Uri uri) {
    // Browser/Custom Tab eksternal: tidak membawa Bearer token aplikasi dan
    // tidak memakai klien HTTP internal.
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _openCheckout() async {
    final payment = _payment;
    if (payment == null) return;
    final uri = MidtransRedirect.validate(
      payment.redirectUrl,
      isProduction: payment.isProduction,
    );
    if (uri == null) {
      setState(() => _error = 'Tautan pembayaran Midtrans tidak valid atau tidak tersedia.');
      return;
    }
    setState(() {
      _error = null;
      _launchedOnce = true;
    });
    final opener = widget.openUrl ?? _defaultOpenUrl;
    try {
      final ok = await opener(uri);
      if (!mounted) return;
      if (!ok) {
        setState(() => _error = 'Tidak dapat membuka halaman pembayaran Midtrans.');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Tidak dapat membuka halaman pembayaran Midtrans.');
    }
  }

  Future<void> _sync() async {
    final payment = _payment;
    if (payment == null || payment.orderId.isEmpty || _syncing) return;
    setState(() {
      _syncing = true;
      _error = null;
    });
    try {
      final result = await widget.api.syncOnlinePayment(payment.orderId);
      if (!mounted) return;
      setState(() {
        _syncing = false;
        if (result.synced) {
          _payment = result.payment;
          _syncFailed = false;
          _syncNotice = null;
        } else {
          // Pertahankan status terakhir; jangan buang flag synced=false.
          _syncFailed = true;
          _syncNotice = result.message.isNotEmpty
              ? result.message
              : 'Status belum dapat disinkronkan ke Midtrans.';
        }
      });
      if (result.synced) {
        widget.onPaymentChanged?.call(result.payment);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _syncFailed = true;
        _syncNotice = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _syncFailed = true;
        _syncNotice = 'Gagal memeriksa status pembayaran. Status terakhir dipertahankan.';
      });
    }
  }

  void _copy(String value) {
    Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Nomor pembayaran berhasil disalin.'),
        backgroundColor: Color(0xFF22C55E),
        duration: Duration(seconds: 2),
      ),
    );
  }

  String _formatRupiah(double amount) {
    final str = amount.round().abs().toString();
    final buffer = StringBuffer();
    var count = 0;
    for (var i = str.length - 1; i >= 0; i--) {
      buffer.write(str[i]);
      count++;
      if (count % 3 == 0 && i > 0) buffer.write('.');
    }
    final formatted = buffer.toString().split('').reversed.join('');
    return amount < 0 ? '-$formatted' : formatted;
  }

  String _statusLabel(OnlinePayment payment) {
    if (payment.statusLabel.trim().isNotEmpty) return payment.statusLabel.trim();
    switch (payment.status) {
      case 'pending':
        return 'Menunggu pembayaran';
      case 'paid':
        return 'Berhasil dibayar';
      case 'expired':
        return 'Kedaluwarsa';
      case 'cancelled':
        return 'Dibatalkan';
      case 'failed':
        return 'Gagal';
      case 'refunded':
        return 'Dikembalikan';
      default:
        return payment.status;
    }
  }

  String _purposeLabel(String purpose) {
    switch (purpose) {
      case 'dp':
        return 'DP';
      case 'remaining':
        return 'Pelunasan sisa';
      default:
        return 'Pembayaran penuh';
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'paid':
        return const Color(0xFF15803D);
      case 'pending':
        return const Color(0xFFB45309);
      default:
        return const Color(0xFFB91C1C);
    }
  }

  @override
  Widget build(BuildContext context) {
    final payment = _payment;
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        backgroundColor: _bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: _ink),
        title: Text(
          _isContinue ? 'Lanjutkan Pembayaran' : 'Bayar Online',
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: _ink),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (payment == null && _starting)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: _primaryGold),
                        SizedBox(height: 14),
                        Text('Menyiapkan pembayaran online...', style: TextStyle(fontSize: 12, color: _muted)),
                      ],
                    ),
                  ),
                ),
              if (payment == null && !_starting && _error != null) ...[
                _buildErrorBox(_error!),
                const SizedBox(height: 14),
                ElevatedButton(
                  key: const Key('online-retry-start'),
                  onPressed: _start,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primaryGold,
                    foregroundColor: _ink,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('Coba Lagi', style: GoogleFonts.poppins(fontWeight: FontWeight.w700, color: _ink)),
                ),
              ],
              if (payment != null) ..._buildPaymentContent(payment),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildPaymentContent(OnlinePayment payment) {
    final statusLabel = _statusLabel(payment);
    final open = payment.isOpen;
    final redirectAvailable = (payment.redirectUrl ?? '').trim().isNotEmpty;
    final rows = payment.detailRows;

    return [
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFF1E7D5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_purposeLabel(payment.purpose), style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _statusColor(payment.status).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    statusLabel,
                    key: const Key('online-status'),
                    style: GoogleFonts.poppins(fontSize: 10.5, fontWeight: FontWeight.w700, color: _statusColor(payment.status)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text('Order ID', style: GoogleFonts.poppins(fontSize: 11, color: _muted)),
            Text(payment.orderId, key: const Key('online-order-id'), style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
            const SizedBox(height: 10),
            Text('Nominal dari server', style: GoogleFonts.poppins(fontSize: 11, color: _muted)),
            Text('Rp ${_formatRupiah(payment.amount)}', key: const Key('online-amount'), style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w800, color: _ink)),
            if (payment.paymentTypeLabel != null && payment.paymentTypeLabel!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Metode: ${payment.paymentTypeLabel}', style: GoogleFonts.poppins(fontSize: 11.5, color: _muted)),
            ],
            if (_reused != null) ...[
              const SizedBox(height: 8),
              Text(
                _reused!
                    ? 'Transaksi terbuka dengan nominal yang sama dipakai ulang.'
                    : 'Transaksi pembayaran baru dibuat.',
                key: const Key('online-start-kind'),
                style: GoogleFonts.poppins(fontSize: 11, color: _muted),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 14),

      if (open && redirectAvailable)
        SizedBox(
          height: 48,
          child: ElevatedButton(
            key: const Key('online-open-checkout'),
            onPressed: _openCheckout,
            style: ElevatedButton.styleFrom(
              backgroundColor: _primaryGold,
              foregroundColor: _ink,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Text(
              _isContinue
                  ? 'Lanjutkan Pembayaran'
                  : (_launchedOnce ? 'Buka Halaman Pembayaran Lagi' : 'Buka Halaman Pembayaran'),
              style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      if (open && !redirectAvailable) ...[
        _buildNotice('Tautan pembayaran belum tersedia dari server. Coba cek status pembayaran.', key: const Key('online-no-redirect')),
      ],
      if (!open && payment.isPending) ...[
        _buildNotice('Transaksi ini sudah tidak bisa dibayar (kedaluwarsa). Buat transaksi baru untuk melanjutkan.', key: const Key('online-not-open')),
      ],
      if (payment.status == 'expired' || payment.status == 'cancelled' || payment.status == 'failed') ...[
        const SizedBox(height: 10),
        OutlinedButton(
          key: const Key('online-new'),
          onPressed: _starting ? null : _start,
          style: OutlinedButton.styleFrom(
            foregroundColor: _ink,
            side: const BorderSide(color: _primaryGold),
            padding: const EdgeInsets.symmetric(vertical: 13),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: Text('Buat Transaksi Baru', style: GoogleFonts.poppins(fontWeight: FontWeight.w700, color: _ink)),
        ),
      ],
      if (payment.isPaid) ...[
        const SizedBox(height: 10),
        Container(
          key: const Key('online-paid'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFDCFCE7),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF86EFAC)),
          ),
          child: Text(
            'Pembayaran online tercatat berhasil. Status tagihan mengikuti data pesanan dari server.',
            style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF166534), height: 1.45),
          ),
        ),
      ],

      if (payment.isPending || _syncFailed) ...[
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('online-sync'),
          onPressed: _syncing ? null : _sync,
          icon: _syncing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.sync_rounded, size: 18),
          label: Text(_syncing ? 'Memeriksa status...' : 'Cek Status Pembayaran'),
          style: OutlinedButton.styleFrom(
            foregroundColor: _ink,
            side: const BorderSide(color: _primaryGold),
            padding: const EdgeInsets.symmetric(vertical: 13),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ],

      if (_syncFailed) ...[
        const SizedBox(height: 10),
        Container(
          key: const Key('online-unsynced'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFFDE68A)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Status belum dapat disinkronkan ke Midtrans. Status terakhir tetap dipertahankan.',
                style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF7C5A16), height: 1.4),
              ),
              if ((_syncNotice ?? '').trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(_syncNotice!, style: GoogleFonts.poppins(fontSize: 11.5, color: const Color(0xFF7C5A16), height: 1.4)),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const Key('online-retry-sync'),
                  onPressed: _syncing ? null : _sync,
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  child: const Text('Cek Ulang'),
                ),
              ),
            ],
          ),
        ),
      ],

      if (rows.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text('Nomor Pembayaran', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
        const SizedBox(height: 8),
        for (var i = 0; i < rows.length; i++) ...[
          Container(
            key: ValueKey('online-detail-$i'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE2E8F0))),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(rows[i].label, style: GoogleFonts.poppins(fontSize: 10.5, color: _muted)),
                      Text(rows[i].value, style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700, color: _ink)),
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey('online-copy-$i'),
                  icon: const Icon(Icons.copy_rounded, size: 18, color: Color(0xFF2563EB)),
                  onPressed: () => _copy(rows[i].value),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
        ],
      ] else if (payment.isPending) ...[
        const SizedBox(height: 14),
        Text(
          'Nomor VA / kode pembayaran belum tersedia. Buka halaman pembayaran untuk memilih metode pembayaran.',
          key: const Key('online-no-details'),
          style: GoogleFonts.poppins(fontSize: 11.5, color: _muted, height: 1.45),
        ),
      ],

      if (_error != null) ...[
        const SizedBox(height: 14),
        _buildErrorBox(_error!),
      ],
      const SizedBox(height: 16),
      Text(
        'Halaman Midtrans dibuka di browser/Custom Tab aplikasi. Token login aplikasi tidak pernah dikirim ke halaman Midtrans.',
        style: GoogleFonts.poppins(fontSize: 11, color: _muted, height: 1.45),
      ),
    ];
  }

  Widget _buildErrorBox(String message) {
    return Container(
      key: const Key('online-error'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFDE8E8),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFF8B4B4)),
      ),
      child: Text(message, style: GoogleFonts.poppins(fontSize: 12, color: const Color(0xFF991B1B), height: 1.4)),
    );
  }

  Widget _buildNotice(String message, {Key? key}) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Text(message, style: GoogleFonts.poppins(fontSize: 11.5, color: const Color(0xFF7C5A16), height: 1.45)),
    );
  }
}
