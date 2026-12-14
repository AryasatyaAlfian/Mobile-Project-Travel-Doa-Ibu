// QA harness — TIDAK ikut dipaketkan ke build produksi.
//
// Dipakai untuk mengambil tangkapan layar S1-S7 di perangkat nyata tanpa
// backend: `flutter run -t tool/qa_main.dart --dart-define=QA_SCREEN=chat`.
// Semua jawaban di bawah adalah fixture visual dari reference_spec.json,
// bukan kebijakan perjalanan resmi.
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
      await Future<void>.delayed(const Duration(milliseconds: 1800));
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
      return _json({
        'data': [
          {
            'id': 13,
            'name': 'Paket Umrah 9 Hari',
            'slug': 'paket-umrah-9-hari',
            'formatted_price': 'Rp 32.500.000',
            'duration': '9 Hari',
            'excerpt': 'Umrah nyaman bersama mutawif berpengalaman.',
            'category': {'id': 1, 'name': 'Umrah', 'slug': 'umrah'},
          }
        ],
        'meta': {'current_page': 1, 'last_page': 1, 'total': 1},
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
      home: _screen == 'chat'
          ? AssistantPanel(api: api, userName: 'Zara')
          : MainScreen(api: api),
    ),
  );
}
