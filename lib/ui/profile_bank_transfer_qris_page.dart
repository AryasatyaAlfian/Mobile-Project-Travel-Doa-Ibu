import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/api_client.dart';
import '../services/travel_api.dart';
import 'payment_manual/payment_manual_core.dart';

class ProfileBankTransferQrisPage extends StatefulWidget {
  const ProfileBankTransferQrisPage({super.key, this.api});

  final TravelApi? api;

  @override
  State<ProfileBankTransferQrisPage> createState() => _ProfileBankTransferQrisPageState();
}

class _ProfileBankTransferQrisPageState extends State<ProfileBankTransferQrisPage> {
  ManualPaymentOptions _options = const ManualPaymentOptions.empty();
  String? _error;
  bool _loading = true;
  int _qrisRetry = 0;
  bool _qrisFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = widget.api;
    if (api == null) {
      setState(() {
        _loading = false;
        _error = 'Informasi pembayaran belum dapat dimuat.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _options = const ManualPaymentOptions.empty();
      _qrisFailed = false;
      _qrisRetry = 0;
    });
    try {
      final info = await api.paymentInfo();
      if (!mounted) return;
      setState(() {
        _options = ManualPaymentOptions.fromMap(info);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is ApiException
            ? manualPaymentErrorMessage(error)
            : 'Informasi pembayaran gagal dimuat.';
      });
    }
  }

  void _markQrisFailed() {
    if (_qrisFailed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _qrisFailed) return;
      setState(() => _qrisFailed = true);
    });
  }

  void _retryQris() {
    setState(() {
      _qrisFailed = false;
      _qrisRetry++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accounts = _options.bankAccounts;
    final qris = _options.qris;
    final showQris = _options.qrisConfigured && qris != null;
    final manualAvailable = _options.manualPaymentAvailable;
    final onlineAvailable = _options.onlinePaymentAvailable;

    return Scaffold(
      backgroundColor: const Color(0xFFFFF8EC),
      appBar: AppBar(
        title: Text(
          'Informasi Pembayaran',
          style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        backgroundColor: const Color(0xFFFFF8EC),
        surfaceTintColor: Colors.transparent,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? _stateMessage(_error!, retry: true)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(18),
                children: [
                  if (!manualAvailable && !onlineAvailable)
                    _stateMessage('Metode pembayaran belum dikonfigurasi admin.'),
                  if (manualAvailable && !_options.hasAnyManual && !onlineAvailable)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Rekening bank dan QRIS resmi belum dikonfigurasi admin.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(fontSize: 12, color: Colors.black54),
                      ),
                    ),
                  if (_options.bankTransferAvailable) ...{
                    _sectionTitle('Rekening resmi'),
                    for (final account in accounts)
                      _bankCard(
                        bank: account.bank,
                        number: account.accountNumber,
                        holder: account.accountHolder,
                      ),
                  },
                  if (showQris) ...{
                    _sectionTitle('QRIS resmi'),
                    Card(
                      color: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: _qrisFailed
                            ? Column(
                                children: [
                                  const Icon(
                                    Icons.qr_code_2_rounded,
                                    size: 56,
                                    color: Colors.black26,
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'QRIS tidak dapat ditampilkan. Coba muat ulang.',
                                    textAlign: TextAlign.center,
                                  ),
                                  const SizedBox(height: 10),
                                  FilledButton.icon(
                                    key: const Key('profile-qris-retry'),
                                    onPressed: _retryQris,
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: const Text('Coba Lagi'),
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Gunakan transfer bank di atas bila QRIS belum dapat dibuka.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 12, color: Colors.black54),
                                  ),
                                ],
                              )
                            : Image.network(
                                qris.imageUrl,
                                key: ValueKey('profile-qris-${qris.imageUrl}#$_qrisRetry'),
                                fit: BoxFit.contain,
                                height: 240,
                                gaplessPlayback: false,
                                errorBuilder: (_, _, _) {
                                  _markQrisFailed();
                                  return const SizedBox(height: 60);
                                },
                              ),
                      ),
                    ),
                  },
                  if (_options.instructions.isNotEmpty) ...{
                    _sectionTitle('Petunjuk'),
                    Card(
                      color: Colors.white,
                      elevation: 0,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(_options.instructions),
                      ),
                    ),
                  },
                  if (onlineAvailable)
                    const Card(
                      color: Colors.white,
                      elevation: 0,
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Midtrans tersedia untuk pesanan yang memenuhi syarat. Mulai pembayaran dari Detail Order.',
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  const Text(
                    'Halaman ini hanya menampilkan instruksi dari server. Kirim bukti transfer melalui Detail Order agar pembayaran tercatat dan menunggu verifikasi admin.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Text(
          title,
          style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      );

  Widget _bankCard({
    required String bank,
    required String number,
    required String holder,
  }) {
    return Card(
      color: Colors.white,
      elevation: 0,
      child: ListTile(
        title: Text(bank, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text('$number\n$holder'),
        isThreeLine: true,
        trailing: IconButton(
          tooltip: 'Salin nomor rekening',
          icon: const Icon(Icons.copy_rounded),
          onPressed: number.isEmpty
              ? null
              : () async {
                  await Clipboard.setData(ClipboardData(text: number));
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Nomor rekening disalin.')),
                  );
                },
        ),
      ),
    );
  }

  Widget _stateMessage(String message, {bool retry = false}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            if (retry) ...{
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Coba lagi')),
            },
          ],
        ),
      ),
    );
  }
}
