// Render QA: menghasilkan PNG 804x1748 untuk tiap state S1-S7 dari widget tree
// yang sama dengan aplikasi (bukan mockup).
//
// Jalankan di mesin dengan Flutter:
//   flutter test test/qa_render_test.dart --dart-define=QA_EMIT=true \
//     --dart-define=QA_FONT_DIR=C:/Users/syahr/fonts
//
// Tanpa QA_EMIT test ini langsung lulus tanpa menulis file, sehingga aman ikut
// `flutter test` biasa. Font Poppins (OFL) dimuat dari QA_FONT_DIR agar teks
// tidak dirender dengan font fallback test.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:google_fonts/google_fonts.dart';
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/app_theme.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/assistant_panel.dart';

const bool _emit = bool.fromEnvironment('QA_EMIT');
const String _fontDir = String.fromEnvironment('QA_FONT_DIR');
const double _w = 402;
const double _h = 874;

final GlobalKey _boundary = GlobalKey();

http.Response _json(Object body) => http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json'},
    );

Future<void> _loadIconFont() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final file = File(
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (!file.existsSync()) return;
  final bytes = await file.readAsBytes();
  await (FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.view(bytes.buffer))))
      .load();
}

Future<void> _loadFonts() async {
  if (_fontDir.isEmpty) return;
  const files = {
    'Poppins-Regular.ttf': FontWeight.w400,
    'Poppins-SemiBold.ttf': FontWeight.w600,
    'Poppins-Bold.ttf': FontWeight.w700,
  };
  // google_fonts mendaftarkan keluarga sebagai `Poppins_regular`; semua face
  // (400/600/700) didaftarkan pada keluarga yang sama supaya berat font benar.
  for (final entry in files.entries) {
    final file = File('$_fontDir/${entry.key}');
    if (!file.existsSync()) continue;
    final bytes = await file.readAsBytes();
    for (final family in const ['Poppins_regular', 'Poppins']) {
      final loader = FontLoader(family)
        ..addFont(Future.value(ByteData.view(bytes.buffer)));
      await loader.load();
    }
  }
}

TravelApi _api(Future<http.Response> Function(http.Request) handler) => TravelApi(
      ApiClient(
        httpClient: MockClient(handler),
        baseUrl: 'https://qa.local/api/v1',
      ),
    );

Future<void> _pump(
  WidgetTester tester,
  TravelApi api, {
  required Size surface,
  VoidCallback? onViewPackages,
}) async {
  await tester.runAsync(() async {
    await _loadFonts();
    await _loadIconFont();
  });
  tester.view.physicalSize = surface;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: RepaintBoundary(
        key: _boundary,
        child: AssistantPanel(
          api: api,
          userName: 'Zara',
          onViewPackages: onViewPackages,
        ),
      ),
    ),
  );
  await tester.pump();
  // Biarkan codec gambar (avatar/maskot) menyelesaikan decode sebelum capture.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 250)),
  );
  await tester.pump();
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (!_emit) return;
  final boundary =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final dir = Directory('build/qa-screens')..createSync(recursive: true);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('S1 panel awal', (tester) async {
    await _pump(
      tester,
      _api((_) async => _json({'data': {}})),
      surface: const Size(_w * 2, _h * 2),
    );
    await _capture(tester, 'S1_panel_awal');
  });

  testWidgets('S2 indikator mengetik', (tester) async {
    final reply = Completer<http.Response>();
    await _pump(tester, _api((_) => reply.future), surface: const Size(_w * 2, _h * 2));
    await tester.enterText(find.byType(TextField), 'Dokumen apa saja yang diperlukan?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pump(const Duration(milliseconds: 200));
    await _capture(tester, 'S2_typing');
    reply.complete(_json({'data': {'status': 'answered', 'answer': 'x'}}));
    await tester.pumpAndSettle();
  });

  testWidgets('S3 jawaban dokumen', (tester) async {
    final api = _api((_) async => _json({
          'data': {
            'status': 'answered',
            'answer': 'Tergantung jenis perjalanan:\n'
                '- Domestik: KTP/SIM.\n'
                '- Internasional: Paspor minimal berlaku 6 bulan.\n'
                '- Umrah: Paspor, buku nikah (jika pasangan), dan dokumen '
                'pendukung lainnya.',
          }
        }));
    await _pump(tester, api, surface: const Size(_w * 2, _h * 2));
    await tester.enterText(find.byType(TextField), 'Dokumen apa saja yang diperlukan?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    await _capture(tester, 'S3_jawaban_dokumen');
  });

  testWidgets('S4 daftar paket + CTA', (tester) async {
    final api = _api((req) async {
      if (req.url.path.contains('/packages')) {
        return _json({
          'data': [
            {
              'id': 13,
              'name': 'Paket Umrah 9 Hari',
              'slug': 'paket-umrah-9-hari',
              'formatted_price': 'Rp 32.500.000',
              'duration': '9 Hari',
            }
          ],
          'meta': {'current_page': 1, 'last_page': 1},
        });
      }
      return _json({
        'data': {
          'status': 'answered',
          'answer': 'Paket Umrah kami umumnya mencakup:\n'
              '- Tiket pesawat PP\n- Visa umrah\n'
              '- Akomodasi hotel dekat Haram/Nabawi\n'
              '- Transportasi selama di tanah suci\n'
              '- Makan 3x sehari\n- Mutawif berpengalaman\n'
              '- Manasik umrah\n- Perlengkapan umrah\n'
              '- Asuransi perjalanan',
          'sources': [
            {'id': 'package-13', 'type': 'package', 'title': 'Paket Umrah'}
          ],
        }
      });
    });
    await _pump(tester, api,
        surface: const Size(_w * 2, _h * 2), onViewPackages: () {});
    await tester.enterText(find.byType(TextField), 'Apa saja yang termasuk dalam paket Umrah?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    await _capture(tester, 'S4_daftar_dan_cta');
  });

  testWidgets('S5 durasi + CTA', (tester) async {
    final api = _api((req) async {
      if (req.url.path.contains('/packages')) {
        return _json({'data': [], 'meta': {}});
      }
      return _json({
        'data': {
          'status': 'answered',
          'answer': 'Tersedia berbagai pilihan durasi mulai dari **9 hari**, '
              '**12 hari**, hingga **15 hari**. Silakan pilih sesuai kebutuhan '
              'dan kenyamanan Anda.\n\nTersedia juga paket Umrah plus wisata.',
          'sources': [
            {'id': 'package-13', 'type': 'package', 'title': 'Paket Umrah'}
          ],
        }
      });
    });
    await _pump(tester, api,
        surface: const Size(_w * 2, _h * 2), onViewPackages: () {});
    await tester.enterText(find.byType(TextField), 'Berapa lama durasi perjalanan Umrah?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    await _capture(tester, 'S5_durasi_dan_cta');
  });

  testWidgets('S6 jawaban pemandu', (tester) async {
    final api = _api((_) async => _json({
          'data': {
            'status': 'answered',
            'answer': 'Ya, setiap grup perjalanan didampingi oleh Tour Leader '
                '(TL) atau pemandu lokal yang berpengalaman dan berbahasa '
                'Indonesia.',
          }
        }));
    await _pump(tester, api, surface: const Size(_w * 2, _h * 2));
    await tester.enterText(find.byType(TextField), 'Apakah ada pemandu wisata selama perjalanan?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    await _capture(tester, 'S6_jawaban_pemandu');
  });

  testWidgets('S7 jawaban manasik + keyboard', (tester) async {
    final api = _api((_) async => _json({
          'data': {
            'status': 'answered',
            'answer': 'Ya, setiap jamaah akan mendapatkan sesi manasik umrah '
                'lengkap sebelum keberangkatan yang dipandu oleh mutawif '
                'berpengalaman. Manasik dilakukan **2-3 kali** sebelum berangkat.',
          }
        }));
    await _pump(tester, api, surface: const Size(_w * 2, _h * 2));
    await tester.enterText(find.byType(TextField), 'Apakah ada manasik umrah sebelum keberangkatan?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    await _capture(tester, 'S7_manasik_keyboard');
    tester.view.resetViewInsets();
  });
}
