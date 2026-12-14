import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../models/payment_models.dart';
import '../services/travel_api.dart';

/// Halaman Transfer Bank / QRIS.
///
/// Seluruh rekening, QRIS, DP, cicilan, dan petunjuk berasal dari
/// `GET /payment-info`. Tidak ada rekening/QR/nominal statis di halaman ini.
/// Bila `manual_payment_available == false`, route langsung pun diblokir.
class ProfileBankTransferQrisPage extends StatefulWidget {
  const ProfileBankTransferQrisPage({
    super.key,
    required this.api,
    this.initialTab = 0,
  });

  final TravelApi api;

  /// 0 = Transfer Bank, 1 = QRIS.
  final int initialTab;

  @override
  State<ProfileBankTransferQrisPage> createState() => _ProfileBankTransferQrisPageState();
}

class _ProfileBankTransferQrisPageState extends State<ProfileBankTransferQrisPage> {
  static const Color _gold = Color(0xFFECC485);
  static const Color _bg = Color(0xFFFFF8EC);
  static const Color _ink = Color(0xFF1F1F1F);
  static const Color _muted = Color(0xFF64748B);
  static const Color _primaryGold = Color(0xFFDCAE68);

  PaymentInfo? _info;
  String? _loadError;
  bool _loading = true;
  int _selectedTab = 0;
  int _selectedAccount = 0;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTab == 1 ? 1 : 0;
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
        _selectedAccount = 0;
        if (info.hasBankTransfer) {
          _selectedTab = 0;
        } else if (info.hasQris) {
          _selectedTab = 1;
        } else {
          _selectedTab = widget.initialTab == 1 ? 1 : 0;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _info = null;
        _loadError = e.toString();
      });
    }
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label berhasil disalin ke papan klip.', style: GoogleFonts.poppins(fontSize: 13)),
        backgroundColor: const Color(0xFF22C55E),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showBankPicker(PaymentInfo info) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 30),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: const Color(0xFFE2E8F0), borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 18),
                Text('Pilih Rekening Tujuan', style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: _ink)),
                const SizedBox(height: 14),
                for (var i = 0; i < info.bankAccounts.length; i++)
                  ListTile(
                    key: ValueKey('payment-bank-option-$i'),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    leading: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(10)),
                      alignment: Alignment.center,
                      child: Text(
                        info.bankAccounts[i].bank,
                        style: GoogleFonts.poppins(fontSize: 10, fontWeight: FontWeight.w800, color: const Color(0xFF003087)),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    title: Text(
                      '${info.bankAccounts[i].bank} · ${info.bankAccounts[i].accountNumber}',
                      style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600, color: _ink),
                    ),
                    subtitle: Text(
                      info.bankAccounts[i].accountHolder,
                      style: GoogleFonts.poppins(fontSize: 11, color: _muted),
                    ),
                    trailing: _selectedAccount == i ? const Icon(Icons.check_circle_rounded, color: Color(0xFF22C55E)) : null,
                    onTap: () {
                      setState(() => _selectedAccount = i);
                      Navigator.pop(ctx);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatRupiah(int amount) {
    final str = amount.abs().toString();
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

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final showBank = info != null && info.showBankOrQris && info.hasBankTransfer;
    final showQris = info != null && info.showBankOrQris && info.hasQris;
    final activeTab = showBank && !showQris ? 0 : (showQris && !showBank ? 1 : _selectedTab);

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
                            activeTab == 0 && showBank ? 'Transfer Bank / QRIS' : (showQris ? 'QRIS' : 'Transfer Bank / QRIS'),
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
                    child: _buildBody(info, showBank, showQris, activeTab),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(PaymentInfo? info, bool showBank, bool showQris, int activeTab) {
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
      return _buildLoadError();
    }

    if (info == null || !info.showBankOrQris) {
      return _buildUnavailable();
    }

    final accounts = info.bankAccounts;
    final selected = accounts.isNotEmpty ? accounts[_selectedAccount.clamp(0, accounts.length - 1)] : null;

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showBank && showQris) ...[
            Container(
              height: 46,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: const Color(0xFFF1E9DB), borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      key: const Key('payment-tab-bank'),
                      onTap: () => setState(() => _selectedTab = 0),
                      child: Container(
                        decoration: BoxDecoration(
                          color: activeTab == 0 ? const Color(0xFFECC485) : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'Transfer Bank',
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: activeTab == 0 ? FontWeight.w700 : FontWeight.w500,
                            color: activeTab == 0 ? _ink : _muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      key: const Key('payment-tab-qris'),
                      onTap: () => setState(() => _selectedTab = 1),
                      child: Container(
                        decoration: BoxDecoration(
                          color: activeTab == 1 ? const Color(0xFFECC485) : Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'QRIS',
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: activeTab == 1 ? FontWeight.w700 : FontWeight.w500,
                            color: activeTab == 1 ? _ink : _muted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
          ],
          if (activeTab == 0 && showBank && selected != null) ..._buildBankContent(info, selected, accounts),
          if (activeTab == 1 && showQris) ..._buildQrisContent(info),
          const SizedBox(height: 18),
          _buildExtraInfo(info),
        ],
      ),
    );
  }

  Widget _buildLoadError() {
    return Center(
      key: const Key('payment-load-error'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_rounded, size: 48, color: Color(0xFFDC2626)),
            const SizedBox(height: 12),
            Text('Gagal memuat info pembayaran', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
            const SizedBox(height: 6),
            Text(
              'Periksa koneksi Anda lalu coba lagi. Data rekening tidak ditampilkan sampai server berhasil dimuat.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 12, color: _muted, height: 1.45),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              key: const Key('payment-retry'),
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Coba Lagi'),
              style: ElevatedButton.styleFrom(
                backgroundColor: _primaryGold,
                foregroundColor: _ink,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnavailable() {
    return Center(
      key: const Key('payment-blocked'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_clock_rounded, size: 48, color: Color(0xFFB45309)),
            const SizedBox(height: 12),
            Text('Pembayaran transfer/QRIS belum tersedia', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 15, fontWeight: FontWeight.w700, color: _ink)),
            const SizedBox(height: 6),
            Text(
              'Admin belum mengisi rekening atau QRIS resmi. Silakan hubungi admin Travel Doa Ibu untuk informasi pembayaran.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(fontSize: 12, color: _muted, height: 1.45),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildBankContent(PaymentInfo info, BankAccount selected, List<BankAccount> accounts) {
    return [
      Text('Pilih Bank', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
      const SizedBox(height: 8),
      InkWell(
        key: const Key('payment-bank-picker'),
        onTap: () => _showBankPicker(info),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFFEBF5FF), borderRadius: BorderRadius.circular(8)),
                child: Text(selected.bank, style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w800, color: const Color(0xFF003087))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  accounts.length > 1 ? '${accounts.length} rekening resmi' : selected.accountHolder,
                  style: GoogleFonts.poppins(fontSize: 13, color: _ink),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.keyboard_arrow_down_rounded, color: _ink, size: 22),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFEBF5FF),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFBFDBFE)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Nomor Rekening', style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFF2563EB), fontWeight: FontWeight.w500)),
                IconButton(
                  key: const Key('payment-copy-account'),
                  icon: const Icon(Icons.copy_rounded, size: 18, color: Color(0xFF2563EB)),
                  onPressed: () => _copyToClipboard(selected.accountNumber, 'Nomor rekening'),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            Text(
              selected.accountNumber,
              key: const Key('payment-account-number'),
              style: GoogleFonts.poppins(fontSize: 18, fontWeight: FontWeight.w800, color: _ink),
            ),
            const SizedBox(height: 10),
            Text('Nama Penerima', style: GoogleFonts.poppins(fontSize: 11, color: _muted)),
            Text(selected.accountHolder, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
            const SizedBox(height: 10),
            Text('Bank', style: GoogleFonts.poppins(fontSize: 11, color: _muted)),
            Text(selected.bank, style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (info.instructions.isNotEmpty) _buildInstructionsCard(info.instructions),
    ];
  }

  List<Widget> _buildQrisContent(PaymentInfo info) {
    final imageUrl = info.qris!.imageUrl;
    return [
      Center(child: Text('QRIS', style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.w800, color: _ink))),
      const SizedBox(height: 14),
      Center(
        child: Container(
          width: 220,
          height: 220,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFF1E7D5), width: 1.5),
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 16, offset: const Offset(0, 4)),
            ],
          ),
          child: Image.network(
            imageUrl,
            key: const Key('payment-qris-image'),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.broken_image_outlined, size: 40, color: _muted),
                  const SizedBox(height: 8),
                  Text('Gambar QRIS gagal dimuat', textAlign: TextAlign.center, style: GoogleFonts.poppins(fontSize: 11, color: _muted)),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      Text(
        'Scan QR code resmi di atas dengan aplikasi pembayaran Anda.',
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(fontSize: 11, color: _muted, height: 1.4),
      ),
      const SizedBox(height: 18),
      if (info.instructions.isNotEmpty) _buildInstructionsCard(info.instructions),
    ];
  }

  Widget _buildInstructionsCard(String instructions) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 20,
                height: 20,
                decoration: const BoxDecoration(color: Color(0xFFD97706), shape: BoxShape.circle),
                child: const Icon(Icons.info_outline, color: Colors.white, size: 13),
              ),
              const SizedBox(width: 8),
              Text('Petunjuk Pembayaran', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
            ],
          ),
          const SizedBox(height: 10),
          Text(instructions, style: GoogleFonts.poppins(fontSize: 11.5, color: _muted, height: 1.5)),
          const SizedBox(height: 8),
          Text(
            'Setelah transfer, unggah bukti pembayaran melalui halaman pesanan Anda. Pembayaran dianggap lunas setelah diverifikasi admin.',
            style: GoogleFonts.poppins(fontSize: 11.5, color: _muted, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildExtraInfo(PaymentInfo info) {
    final rows = <Widget>[];
    if (info.downPayment != null) {
      rows.add(_infoRow('DP per orang', 'Rp ${_formatRupiah(info.downPayment!.amountPerPerson)}'));
    }
    if (info.installment.hasNote) {
      rows.add(_infoRow('Cicilan', info.installment.note!));
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFF1E7D5)),
      ),
      child: Column(children: rows),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: GoogleFonts.poppins(fontSize: 11, color: _muted)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w600, color: _ink),
            ),
          ),
        ],
      ),
    );
  }
}
