import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../models/assistant_models.dart';
import '../../models/models.dart';
import '../../models/muthawwif_contact_info.dart';
import '../../services/assistant_api.dart';
import '../../services/travel_api.dart';
import '../../services/whatsapp_contact_service.dart';
import 'assistant_controller.dart';

/// Lima saran awal dari frame Figma 669:1069 (dibaca visual via LUCIFER,
/// 13 Des 2026). Urutan dan redaksi disalin apa adanya; perubahan desain
/// wajib memperbarui daftar ini.
const List<String> kAssistantSuggestions = <String>[
  'Dokumen apa saja yang diperlukan?',
  'Apa saja yang termasuk dalam paket Umrah?',
  'Berapa lama durasi perjalanan Umrah?',
  'Apakah ada pemandu wisata selama perjalanan?',
  'Apakah ada manasik umrah sebelum keberangkatan?',
];

Future<void> showAssistantPanel(
  BuildContext context, {
  required TravelApi api,
  String? userName,
  VoidCallback? onViewPackages,
}) {
  // Figma 669:1069 = layar penuh, bukan bottom sheet.
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => AssistantPanel(
        api: api,
        userName: userName,
        onViewPackages: onViewPackages,
      ),
    ),
  );
}

class _Bubble {
  _Bubble.user(this.text)
      : fromUser = true,
        tone = null,
        cards = const [];
  _Bubble.assistant(this.text, {this.tone})
      : fromUser = false,
        cards = const [];
  _Bubble.cards(this.cards)
      : fromUser = false,
        tone = null,
        text = '';
  final String text;
  final bool fromUser;
  final AssistantStatus? tone;
  final List<TravelPackage> cards;
}

class AssistantPanel extends StatefulWidget {
  const AssistantPanel({
    super.key,
    required this.api,
    this.userName,
    this.onViewPackages,
  });

  final TravelApi api;
  final String? userName;
  final VoidCallback? onViewPackages;

  @override
  State<AssistantPanel> createState() => _AssistantPanelState();
}

class _AssistantPanelState extends State<AssistantPanel> {
  late final AssistantController _controller =
      AssistantController(AssistantApi(widget.api.client));
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final List<_Bubble> _messages = [];
  String? _contactNote;
  int _cardSeq = 0;

  @override
  void dispose() {
    _controller.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty || _controller.isBusy) return;
    _input.clear();
    // Pertanyaan baru membatalkan pemuatan kartu dari jawaban sebelumnya,
    // supaya kartu lama tidak muncul setelah bubble yang lebih baru.
    _cardSeq++;
    setState(() {
      _messages.add(_Bubble.user(text));
      _contactNote = null;
    });
    _scrollDown();
    await _controller.ask(text);
    if (!mounted) return;
    final reply = _controller.reply;
    setState(() {
      if (reply != null && reply.hasAnswer) {
        _messages.add(_Bubble.assistant(reply.answer!));
      } else if (_controller.state == AssistantChatState.error) {
        _messages.add(_Bubble.assistant(
          _controller.errorMessage ?? 'Jawaban belum diterima.',
          tone: AssistantStatus.unavailable,
        ));
      } else if (reply != null) {
        final tone = _fallbackTone(reply);
        final fallback = _statusText(tone);
        _messages.add(_Bubble.assistant(
          reply.message?.trim().isNotEmpty == true
              ? reply.message!.trim()
              : fallback.isNotEmpty
                  ? fallback
                  : 'Jawaban belum diterima. Coba lagi.',
          tone: tone,
        ));
      }
    });
    _scrollDown();
    if (reply != null && reply.hasAnswer) await _loadCards(reply);
  }

  /// `answered` tanpa teks jawaban adalah payload cacat: tampilkan sebagai
  /// tidak tersedia, bukan bubble kosong dan bukan eskalasi.
  AssistantStatus _fallbackTone(AssistantReply reply) {
    if (_controller.state == AssistantChatState.unavailable &&
        !reply.hasAnswer) {
      return AssistantStatus.unavailable;
    }
    return reply.status;
  }

  /// Kartu paket hanya dari katalog resmi: sumber `package-<id>` dipetakan ke
  /// id paket yang benar-benar ada di API. Tidak ada tebakan dari teks.
  Future<void> _loadCards(AssistantReply reply) async {
    final ids = <int>{};
    for (final s in reply.sources) {
      if (!s.isPackage) continue;
      final m = RegExp(r'^package-(\d+)$').firstMatch((s.id ?? '').trim());
      if (m == null) continue;
      final id = int.tryParse(m.group(1)!);
      if (id != null) ids.add(id);
    }
    if (ids.isEmpty) return;
    final seq = ++_cardSeq;
    List<TravelPackage> all;
    try {
      all = await widget.api.allPackages();
    } catch (_) {
      return; // gagal katalog: jawaban tetap, tanpa kartu palsu
    }
    if (!mounted || seq != _cardSeq) return;
    final matched = all.where((p) => ids.contains(p.id)).toList();
    if (matched.isEmpty) return;
    setState(() {
      _messages.add(_Bubble.cards(matched));
    });
    _scrollDown();
  }

  String _statusText(AssistantStatus s) {
    switch (s) {
      case AssistantStatus.unknown:
        return 'Asisten belum punya informasi resmi untuk pertanyaan ini.';
      case AssistantStatus.outOfScope:
        return 'Pertanyaan ini di luar cakupan layanan.';
      case AssistantStatus.unavailable:
        return 'Layanan asisten sedang tidak tersedia. Coba lagi nanti.';
      case AssistantStatus.answered:
        return '';
    }
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  Future<bool> _launch(Uri uri) =>
      launchUrl(uri, mode: LaunchMode.externalApplication);

  Future<void> _openWhatsApp() async {
    final service = WhatsAppContactService(widget.api.client, opener: _launch);
    MuthawwifContactInfo? info;
    try {
      info = await service.fetch();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _contactNote = e.statusCode == 401
          ? 'Sesi Anda berakhir. Silakan masuk kembali.'
          : 'Kontak muthawwif belum bisa dimuat. Periksa koneksi lalu coba lagi.');
      return;
    } catch (_) {
      info = null;
    }
    if (!mounted) return;
    if (info == null) {
      setState(() => _contactNote =
          'Kontak muthawwif belum bisa dimuat. Periksa koneksi lalu coba lagi.');
      return;
    }
    if (!info.hasUsableWhatsApp) {
      setState(() => _contactNote = info!.unavailableLabel);
      return;
    }
    final opened = await service.openWhatsApp(info);
    if (!mounted) return;
    setState(() => _contactNote = opened
        ? 'Membuka WhatsApp muthawwif. Tidak ada pesan yang dikirim otomatis.'
        : 'WhatsApp tidak bisa dibuka di perangkat ini.');
  }

  @override
  Widget build(BuildContext context) {
    // Eskalasi HANYA saat backend menyatakan status yang sah untuk itu
    // (unknown/out_of_scope/unavailable) dan meminta escalation:true.
    // Bukan karena error HTTP, timeout, status tak dikenal, atau jawaban kosong.
    final canEscalate = _controller.reply?.canEscalate == true;
    return Scaffold(
      backgroundColor: const Color(0xFFFFF8EC),
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          SafeArea(
            child: Column(
          children: [
            _header(),
            const Divider(height: 1),
            Expanded(
              child: _messages.isEmpty
                  ? _emptyState()
                  : ListView.builder(
                      controller: _scroll,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      itemCount: _messages.length + (_controller.isBusy ? 1 : 0),
                      itemBuilder: (context, i) {
                        if (i == _messages.length) return _typing();
                        return _bubble(_messages[i]);
                      },
                    ),
            ),
            if (_showPackageCta) _packageBar(),
            if (canEscalate) _whatsAppBar(),
            _composer(),
          ],
            ),
          ),
          Positioned(
            right: 12,
            bottom: 110,
            child: IgnorePointer(
              child: Image.asset('assets/images/mascot_floating.png', height: 96),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    final name = widget.userName?.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 8, 12),
      child: Row(
        children: [
          const CircleAvatar(radius: 18, child: Icon(Icons.support_agent, size: 20)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Asisten AI Doa Ibu',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                Row(
                  children: [
                    Container(width: 7, height: 7, decoration: const BoxDecoration(color: Color(0xFF34A853), shape: BoxShape.circle)),
                    const SizedBox(width: 5),
                    Text(
                      name == null || name.isEmpty ? 'Online' : 'Online · $name',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Tutup',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          widget.userName?.trim().isNotEmpty == true
              ? 'Assalamualaikum, ${widget.userName!.trim()}. Ada yang bisa dibantu?'
              : 'Ada yang bisa dibantu?',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Text(
          'Tanyakan seputar manasik, doa, jadwal, hotel, atau paket. Jangan kirim dokumen pribadi (paspor/NIK) ke asisten.',
          style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
        ),
        if (kAssistantSuggestions.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text('Pertanyaan yang sering ditanyakan',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF6F7170))),
          const SizedBox(height: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in kAssistantSuggestions)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: OutlinedButton(
                    onPressed: () => _send(s),
                    style: OutlinedButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    ),
                    child: Text(s, softWrap: true),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _bubble(_Bubble m) {
    if (m.cards.isNotEmpty) return _cardList(m.cards);
    final isUser = m.fromUser;
    final errorTone = m.tone == AssistantStatus.unavailable;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: BoxDecoration(
          color: isUser
              ? const Color(0xFF0E75BB)
              : errorTone
                  ? const Color(0xFFFFF3E0)
                  : const Color(0xFFF2F5F7),
          borderRadius: BorderRadius.circular(14),
        ),
        child: SelectableText(
          m.text,
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            color: isUser ? Colors.white : const Color(0xFF1F1F1F),
          ),
        ),
      ),
    );
  }

  Widget _cardList(List<TravelPackage> cards) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final p in cards) _packageCard(p),
      ],
    );
  }

  Widget _packageCard(TravelPackage p) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE3E8EC)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onViewPackages,
        child: Row(
          children: [
            if (p.image != null && p.image!.isNotEmpty)
              Image.network(
                p.image!,
                width: 84,
                height: 84,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const SizedBox(width: 84, height: 84),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (p.duration != null && p.duration!.isNotEmpty)
                          p.duration!,
                        p.formattedPrice,
                      ].join(' · '),
                      style: TextStyle(
                          fontSize: 11.5, color: Colors.grey.shade700),
                    ),
                    const SizedBox(height: 4),
                    const Text('Lihat Paket Umrah',
                        style: TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF0E75BB),
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _typing() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFF2F5F7),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            const Text('Asisten AI sedang mengetik...',
                style: TextStyle(fontSize: 12.5)),
          ],
        ),
      ),
    );
  }

  bool get _showPackageCta {
    final reply = _controller.reply;
    return reply != null &&
        reply.hasAnswer &&
        widget.onViewPackages != null &&
        reply.sources.any((s) => s.isPackage);
  }

  Widget _packageBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.tonalIcon(
          onPressed: () {
            Navigator.of(context).maybePop();
            widget.onViewPackages?.call();
          },
          icon: const Icon(Icons.travel_explore, size: 18),
          label: const Text('Lihat Paket Umrah'),
        ),
      ),
    );
  }

  Widget _whatsAppBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            onPressed: _openWhatsApp,
            icon: const Icon(Icons.chat, size: 18),
            label: const Text('Hubungi Muthawwif via WhatsApp'),
          ),
          if (_contactNote != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_contactNote!,
                  style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700)),
            ),
        ],
      ),
    );
  }

  Widget _composer() {
    final canSend = _input.text.trim().isNotEmpty && !_controller.isBusy;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 4,
                maxLength: 1000,
                textInputAction: TextInputAction.newline,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Tulis pertanyaan Anda...',
                  counterText: '',
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: 'Kirim',
              onPressed: canSend ? () => _send() : null,
              icon: const Icon(Icons.send, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}
