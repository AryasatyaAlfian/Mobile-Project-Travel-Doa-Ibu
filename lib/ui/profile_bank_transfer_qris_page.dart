import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/travel_api.dart';

class ProfileBankTransferQrisPage extends StatefulWidget {
  const ProfileBankTransferQrisPage({super.key, this.api});

  final TravelApi? api;

  @override
  State<ProfileBankTransferQrisPage> createState() => _ProfileBankTransferQrisPageState();
}

class _ProfileBankTransferQrisPageState extends State<ProfileBankTransferQrisPage> {
  Map<String, dynamic>? _info;
  String? _error;
  bool _loading = true;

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
    });
    try {
      final info = await api.paymentInfo();
      if (!mounted) return;
      setState(() {
        _info = info;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts =
        (_info?['bank_accounts'] as List?)
            ?.whereType<Map>()
            .map((item) => item.cast<String, dynamic>())
            .toList() ??
        const <Map<String, dynamic>>[];
    final qris = (_info?['qris'] as Map?)?.cast<String, dynamic>();
    final manualAvailable = _info?['manual_payment_available'] == true;
    final onlineAvailable = _info?['online_payment_available'] == true;

    return Scaffold(
      backgroundColor: const Color(0xFFFFF8EC),
      appBar: AppBar(
        title: Text(
          'Informasi Pembayaran', style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700),
        ),
                  backgroundColor: const Color(0xFFFFF8EC),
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
                    _stateMessage(
                      'Metode pembayaran belum dikonfigurasi admin.',
            ),
                  if (accounts.isNotEmpty) ...[
                    _sectionTitle('Rekening resmi'),
                    for (final account in accounts)
                      _bankCard(
                        bank: account['bank']?.toString() ?? '',
                        number: account['account_number']?.toString() ?? '',
                        holder: account['account_holder']?.toString() ?? '',
          ),
        ],
                  if (qris?['image_url'] is String) ...[
                    _sectionTitle('QRIS resmi'),
                    Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Image.network(
                          qris!['image_url'] as String,
                          height: 220,
                          errorBuilder: (_, _, _) => const Text(
                            'QRIS tidak dapat ditampilkan. Coba muat ulang.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (_info?['instructions'] is String) ...[
                    _sectionTitle('Petunjuk'),
                    Card(child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(_info!['instructions'] as String),
                      ),
                    ),
                  ],
                  if (onlineAvailable)
                    const Card(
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
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
              ],
            ),
          ),
        );
      }

  Widget _sectionTitle(String title) => Padding(
                  padding: const EdgeInsets.only(top: 14, bottom: 8),
                                child: Text(
      title, style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700),
    ),
  );

  Widget _bankCard({
    required String bank,
    required String number,
    required String holder,
  }) {
    return Card(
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
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Nomor rekening disalin.')),
                    );
                  }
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
            if (retry) ...[
              const SizedBox(height: 12),
              FilledButton(onPressed: _load,
                              child: const Text('Coba lagi')),
                          ],
                        ],
                      ),
                    ),
                  );
  }
}
