import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/smooth_page_route.dart';
import '../models/payment_models.dart';
import '../services/travel_api.dart';
import 'profile_bank_transfer_qris_page.dart';

/// Halaman Metode Pembayaran: menampilkan opsi yang benar-benar tersedia
/// menurut `GET /payment-info`.
///
/// - online + manual → "Bayar Online" dan "Transfer Bank / QRIS"
/// - online saja → hanya "Bayar Online"
/// - manual saja → hanya "Transfer Bank / QRIS"
/// - keduanya false → pesan belum tersedia; tagihan/riwayat tetap di Tiket
class PaymentMethodsPage extends StatefulWidget {
  const PaymentMethodsPage({super.key, required this.api});

  final TravelApi api;

  @override
  State<PaymentMethodsPage> createState() => _PaymentMethodsPageState();
}

class _PaymentMethodsPageState extends State<PaymentMethodsPage> {
  static const Color _gold = Color(0xFFECC485);
  static const Color _bg = Color(0xFFFFF8EC);
  static const Color _ink = Color(0xFF1F1F1F);
  static const Color _muted = Color(0xFF64748B);
  static const Color _primaryGold = Color(0xFFDCAE68);

  PaymentInfo? _info;
  String? _loadError;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final info = await widget.api.paymentInfo();
      if (!mounted) return;
      setState(() {
        _info = info;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _info = null;
        _loading = false;
        _loadError = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 135,
            child: Image.asset(
              'assets/images/Header Bg.png',
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              errorBuilder: (_, _, _) => Image.asset(
                'assets/images/Background.webp',
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back, color: Colors.white, size: 22),
                          onPressed: () => Navigator.pop(context),
                        ),
                        Expanded(
                          child: Text(
                            'Metode Pembayaran',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700, color: _gold),
                          ),
                        ),
                        const SizedBox(width: 48),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: const BoxDecoration(
                      color: _bg,
                      borderRadius: BorderRadius.only(topLeft: Radius.circular(28), topRight: Radius.circular(28)),
                    ),
                    child: _buildBody(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: _primaryGold),
              SizedBox(height: 14),
              Text('Memuat info pembayaran...', style: TextStyle(fontSize: 12, color: _muted)),
            ],
          ),
        ),
      );
    }

    if (_loadError != null) {
      return Center(
        key: const Key('payment-methods-error'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, size: 48, color: Color(0xFFDC2626)),
              const SizedBox(height: 12),
              Text('Gagal memuat info pembayaran', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
              const SizedBox(height: 6),
              Text('Periksa koneksi Anda lalu coba lagi.', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 12, color: _muted)),
              const SizedBox(height: 16),
              ElevatedButton(
                key: const Key('payment-methods-retry'),
                onPressed: _load,
                style: ElevatedButton.styleFrom(backgroundColor: _primaryGold, foregroundColor: _ink, elevation: 0),
                child: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      );
    }

    final info = _info;
    if (info == null) {
      return const Center(child: Text('Info pembayaran tidak tersedia.', style: TextStyle(fontSize: 12, color: _muted)));
    }

    final online = info.hasOnlinePayment;
    final manual = info.showBankOrQris;
    if (!online && !manual) {
      return Center(
        key: const Key('payment-all-unavailable'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_clock_rounded, size: 48, color: Color(0xFFB45309)),
              const SizedBox(height: 12),
              Text('Pembayaran belum tersedia', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
              const SizedBox(height: 6),
              Text(
                'Admin belum mengaktifkan pembayaran online maupun transfer manual. Tagihan dan riwayat pesanan tetap dapat dibaca di halaman Tiket.',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(fontSize: 12, color: _muted, height: 1.45),
              ),
            ],
          ),
        ),
      );
    }

    final manualSubtitle = [
      if (info.hasBankTransfer) '${info.bankAccounts.length} rekening resmi',
      if (info.hasQris) 'QRIS',
    ].join(' · ');

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Pilih Metode Pembayaran',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: _ink),
          ),
          const SizedBox(height: 6),
          Text(
            'Pembayaran online diproses Midtrans. Pembayaran manual diverifikasi admin setelah bukti transfer diunggah.',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(fontSize: 12, color: _muted, height: 1.45),
          ),
          const SizedBox(height: 24),
          if (online)
            _buildOptionCard(
              key: const Key('payment-option-online'),
              icon: Icons.credit_score_rounded,
              title: 'Bayar Online',
              subtitle: 'VA, kartu debit/kredit, e-wallet via Midtrans',
              badge: info.midtrans!.isProduction ? 'Produksi' : 'Sandbox',
              onTap: () {
                showDialog<void>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    title: Text('Bayar Online', style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 16)),
                    content: Text(
                      'Buka halaman Tiket, pilih pesanan Anda, lalu tekan "Bayar Online". Nominal dihitung server dan Anda akan diarahkan ke halaman pembayaran resmi Midtrans.',
                      style: GoogleFonts.poppins(fontSize: 12.5, height: 1.5, color: _muted),
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Mengerti')),
                    ],
                  ),
                );
              },
            ),
          if (online && manual) const SizedBox(height: 12),
          if (manual)
            _buildOptionCard(
              key: const Key('payment-option-manual'),
              icon: Icons.account_balance_rounded,
              title: 'Transfer Bank / QRIS',
              subtitle: manualSubtitle.isEmpty ? 'Transfer bank atau scan QRIS' : manualSubtitle,
              onTap: () {
                Navigator.push(
                  context,
                  SmoothPageRoute(page: ProfileBankTransferQrisPage(api: widget.api)),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildOptionCard({
    Key? key,
    required IconData icon,
    required String title,
    required String subtitle,
    String? badge,
    required VoidCallback onTap,
  }) {
    return Material(
      key: key,
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFF1E7D5), width: 0.8),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(color: Color(0xFF1F1F1F), shape: BoxShape.circle),
                child: Icon(icon, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Text(title, style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600, color: _ink))),
                        if (badge != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(6)),
                            child: Text(badge, style: GoogleFonts.poppins(fontSize: 9, fontWeight: FontWeight.w700, color: _muted)),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: GoogleFonts.poppins(fontSize: 11, color: _muted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: _ink, size: 22),
            ],
          ),
        ),
      ),
    );
  }
}
