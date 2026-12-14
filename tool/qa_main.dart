// QA harness — TIDAK ikut dipaketkan ke build produksi.
//
// Dipakai untuk mengambil tangkapan layar S1-S7 di perangkat nyata tanpa
// backend: `flutter run -t tool/qa_main.dart --dart-define=QA_SCREEN=chat`.
// Mode `--dart-define=QA_SCREEN=cycle` memaksa S1-S7 berurutan (S2 menahan
// request agar indikator mengetik terlihat, S4/S5 menampilkan CTA, S7K
// memfokuskan input agar keyboard sistem muncul). Tiap state siap ditandai
// lewat logcat `QA_READY:S<n>`.
// Semua jawaban di bawah adalah fixture visual dari reference_spec.json,
// bukan kebijakan perjalanan resmi.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/app_theme.dart';
import 'package:mobile_project_doa_ibu/main.dart' show MainScreen;
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/assistant_panel.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/responsive_shell.dart';

const String _screen = String.fromEnvironment('QA_SCREEN', defaultValue: 'home');

/// State aktif untuk fixture (dibaca handler MockClient di bawah).
String _activeState = 'S1';

const String _documentsAnswer =
    'Tergantung jenis perjalanan:\n'
    '- Domestik: KTP/SIM.\n'
    '- Internasional: Paspor minimal berlaku 6 bulan.\n'
    '- Umrah: Paspor, buku nikah (jika pasangan), dan dokumen pendukung '
    'lainnya.';

const String _packageAnswer =
    'Paket Umrah kami umumnya mencakup:\n'
    '- Tiket pesawat PP\n'
    '- Visa umrah\n'
    '- Akomodasi hotel dekat Haram/Nabawi\n'
    '- Transportasi selama di tanah suci\n'
    '- Makan 3x sehari\n'
    '- Mutawif berpengalaman\n'
    '- Manasik umrah\n'
    '- Perlengkapan umrah\n'
    '- Asuransi perjalanan';

const String _durationAnswer =
    'Tersedia berbagai pilihan durasi mulai dari **9 hari**, **12 hari**, '
    'hingga **15 hari**. Silakan pilih sesuai kebutuhan dan kenyamanan Anda.'
    '\n\nTersedia juga paket Umrah plus wisata.';

const String _guideAnswer =
    'Ya, setiap grup perjalanan didampingi oleh Tour Leader (TL) atau pemandu '
    'lokal yang berpengalaman dan berbahasa Indonesia.';

const String _manasikAnswer =
    'Ya, setiap jamaah akan mendapatkan sesi manasik umrah lengkap sebelum '
    'keberangkatan yang dipandu oleh mutawif berpengalaman. Manasik dilakukan '
    '**2-3 kali** sebelum berangkat.';

http.Response _json(Object body, [int code = 200]) => http.Response(
      jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
    );

TravelApi _fixtureApi() {
  final client = MockClient((request) async {
    final path = request.url.path;
    if (path.contains('/assistant/chat')) {
      if (_activeState == 'S2') {
        // Tahan request agar indikator "sedang mengetik" bisa difoto.
        return Completer<http.Response>().future;
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
      final raw = jsonDecode(request.body) as Map<String, dynamic>;
      final text = (raw['message'] as String? ?? '').toLowerCase();
      if (text.contains('dokumen')) {
        return _json({
          'data': {'status': 'answered', 'answer': _documentsAnswer, 'sources': []}
        });
      }
      if (text.contains('paket')) {
        return _json({
          'data': {
            'status': 'answered',
            'answer': _packageAnswer,
            'sources': [
              {'id': 'package-13', 'type': 'package', 'title': 'Paket Umrah'}
            ],
          }
        });
      }
      if (text.contains('durasi')) {
        return _json({
          'data': {
            'status': 'answered',
            'answer': _durationAnswer,
            'sources': [
              {'id': 'package-13', 'type': 'package', 'title': 'Paket Umrah'}
            ],
          }
        });
      }
      if (text.contains('pemandu')) {
        return _json({
          'data': {'status': 'answered', 'answer': _guideAnswer, 'sources': []}
        });
      }
      if (text.contains('manasik')) {
        return _json({
          'data': {'status': 'answered', 'answer': _manasikAnswer, 'sources': []}
        });
      }
      return _json({
        'data': {
          'status': 'unknown',
          'message': 'Belum ada informasi resmi untuk pertanyaan ini.',
          'escalation': true,
        }
      });
    }
    if (path.contains('/packages')) {
      // Frame S4/S5 hanya menampilkan CTA di dalam bubble; kartu katalog
      // tambahan tidak ada di referensi, jadi katalog fixture dikosongkan.
      return _json({
        'data': [],
        'meta': {'current_page': 1, 'last_page': 1, 'total': 0},
      });
    }
    if (path.contains('muthawwif/contact')) {
      return _json({
        'data': {'available': false, 'reason': 'no_contact'}
      });
    }
    return _json({'data': null}, 404);
  });
  return TravelApi(
    ApiClient(httpClient: client, baseUrl: 'https://qa.local/api/v1'),
  );
}

void main() {
  final api = _fixtureApi();
  runApp(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      builder: ResponsiveShell.builder,
      home: _screen == 'cycle'
          ? const _QaCycle()
          : _screen == 'chat'
              ? AssistantPanel(
                  api: api,
                  userName: 'Zara',
                  onViewPackages: () {},
                )
              : MainScreen(api: api),
    ),
  );
}

/// Memaksa S1-S7 pada widget AssistantPanel yang sama dengan aplikasi.
/// State dinaikkan tiap 14 detik; `QA_READY:<state>` dicetak agar host bisa
/// menjadwalkan `screencap`.
class _QaCycle extends StatefulWidget {
  const _QaCycle();

  @override
  State<_QaCycle> createState() => _QaCycleState();
}

class _QaCycleState extends State<_QaCycle> {
  static const List<String> _states = [
    'S1',
    'S2',
    'S3',
    'S4',
    'S5',
    'S6',
    'S7',
    'S7K',
  ];
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    for (var i = 0; i < _states.length; i++) {
      final state = _states[i];
      if (!mounted) return;
      _activeState = state;
      setState(() {
        _gen++;
      });
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (!mounted) return;
      _drive(state);
      await Future<void>.delayed(
        Duration(milliseconds: state == 'S7K' ? 2600 : 1600),
      );
      if (!mounted) return;
      debugPrint('QA_READY:$state');
      await Future<void>.delayed(const Duration(seconds: 14));
    }
  }

  void _drive(String state) {
    switch (state) {
      case 'S2':
      case 'S3':
        _tapSuggestion(kAssistantSuggestions[0]);
        break;
      case 'S4':
        _tapSuggestion(kAssistantSuggestions[1]);
        break;
      case 'S5':
        _tapSuggestion(kAssistantSuggestions[2]);
        break;
      case 'S6':
        _tapSuggestion(kAssistantSuggestions[3]);
        break;
      case 'S7':
        _tapSuggestion(kAssistantSuggestions[4]);
        break;
      case 'S7K':
        _tapSuggestion(kAssistantSuggestions[4]);
        _focusInputAfter();
        break;
    }
  }

  void _focusInputAfter() {
    Future<void>.delayed(const Duration(milliseconds: 1300), () {
      final el = _findByKey('assistant-input');
      final w = el?.widget;
      if (w is TextField) w.focusNode?.requestFocus();
    });
  }

  Element? _findByKey(String key) {
    Element? found;
    void visit(Element e) {
      if (found != null) return;
      final k = e.widget.key;
      if (k is ValueKey<String> && k.value == key) {
        found = e;
        return;
      }
      e.visitChildren(visit);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visit(root);
    return found;
  }

  void _tapSuggestion(String label) {
    final el = _findByKey('assistant-chip-$label');
    if (el == null) return;
    el.visitAncestorElements((ancestor) {
      final w = ancestor.widget;
      if (w is InkWell && w.onTap != null) {
        w.onTap!();
        return false;
      }
      return true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AssistantPanel(
      key: ValueKey('qa-panel-$_gen'),
      api: _fixtureApi(),
      userName: 'Zara',
      onViewPackages: () {},
    );
  }
}
