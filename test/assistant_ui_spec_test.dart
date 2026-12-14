import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/assistant_panel.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/assistant_tokens.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/mascot_launcher.dart';
import 'package:mobile_project_doa_ibu/ui/homepage_jemaah.dart';

TravelApi _api(Future<http.Response> Function(http.Request) handler) => TravelApi(
      ApiClient(
        httpClient: MockClient(handler),
        baseUrl: 'https://staging.test/api/v1',
      ),
    );

http.Response _json(Object body, [int code = 200]) => http.Response(
      jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
    );

Widget _panel(TravelApi api, {String? userName, VoidCallback? onViewPackages}) {
  return MaterialApp(
    home: AssistantPanel(
      api: api,
      userName: userName,
      onViewPackages: onViewPackages,
    ),
  );
}

void main() {
  testWidgets('S1: header, pemisah Hari ini, sapaan, dan lima saran awal',
      (tester) async {
    await tester.pumpWidget(_panel(
      _api((_) async => _json({'data': {}})),
      userName: 'Zara',
    ));

    expect(find.text('Asisten AI Doa Ibu'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Hari ini'), findsOneWidget);
    expect(find.textContaining('Zara'), findsWidgets);
    expect(find.text('Pertanyaan yang sering ditanyakan'), findsOneWidget);

    for (final s in kAssistantSuggestions) {
      expect(find.text(s), findsOneWidget, reason: 'chip awal "$s"');
    }

    // Header emas, chip memakai border emas #ECC485 dengan radius 16.
    final header = tester.widget<Container>(
      find.byKey(const ValueKey('assistant-header')),
    );
    expect(header.color, AssistantTokens.gold);

    final chip = tester.widget<Container>(
      find.byKey(const ValueKey('assistant-chip-Dokumen apa saja yang diperlukan?')),
    );
    final chipDecoration = chip.decoration! as BoxDecoration;
    expect(chipDecoration.border!.top.color, AssistantTokens.gold);
    expect(chipDecoration.border!.top.width, 1.2);
    expect(
      chipDecoration.borderRadius,
      BorderRadius.circular(AssistantTokens.chipRadius),
    );

    final date = tester.widget<Container>(
      find.byKey(const ValueKey('assistant-date')),
    );
    expect((date.decoration! as BoxDecoration).color, AssistantTokens.surface);
  });

  testWidgets('S1: tidak ada overlay maskot di dalam layar chat',
      (tester) async {
    await tester.pumpWidget(_panel(
      _api((_) async => _json({'data': {}})),
      userName: 'Zara',
    ));
    final images = tester.widgetList<Image>(find.byType(Image));
    final hasMascot = images.any((image) {
      final provider = image.image;
      return provider is AssetImage && provider.assetName.contains('mascot');
    });
    expect(hasMascot, isFalse, reason: 'maskot tidak boleh menutupi chat');
  });

  testWidgets('S2: bubble tiga titik dan label mengetik tampil saat menunggu',
      (tester) async {
    final reply = Completer<http.Response>();
    final api = _api((_) => reply.future);

    await tester.pumpWidget(_panel(api));
    await tester.enterText(find.byType(TextField), 'Apa itu manasik?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.byKey(const ValueKey('assistant-typing')), findsOneWidget);
    expect(find.text('Asisten AI sedang mengetik...'), findsOneWidget);

    reply.complete(_json({
      'data': {'status': 'answered', 'answer': 'Manasik adalah bimbingan.'}
    }));
    await tester.pumpAndSettle();
    expect(find.text('Asisten AI sedang mengetik...'), findsNothing);
  });

  testWidgets('S3: jawaban pengguna memakai bubble emas dengan sudut rapat',
      (tester) async {
    final api = _api((_) async => _json({
          'data': {
            'status': 'answered',
            'answer': 'Tergantung jenis perjalanan:\n- Domestik: KTP/SIM.\n'
                '- Internasional: Paspor minimal 6 bulan.',
          }
        }));

    await tester.pumpWidget(_panel(api));
    await tester.enterText(find.byType(TextField), 'Dokumen apa saja?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();

    final bubble = tester.widget<Container>(
      find.byKey(const ValueKey('assistant-user-bubble')),
    );
    final decoration = bubble.decoration! as BoxDecoration;
    expect(decoration.color, AssistantTokens.gold);
    expect(
      decoration.borderRadius,
      AssistantTokens.bubbleCorners(fromUser: true),
    );
    expect(
      (decoration.borderRadius! as BorderRadius).topRight,
      const Radius.circular(AssistantTokens.bubbleTail),
    );

    // Daftar "- " dirender sebagai baris checklist, bukan teks mentah.
    expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
    expect(
      find.textContaining('Domestik: KTP/SIM', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('- Domestik', findRichText: true), findsNothing);
  });

  testWidgets('S4: CTA emas berada di dalam bubble jawaban',
      (tester) async {
    var opened = false;
    final api = _api((req) async {
      if (req.url.path.contains('/packages')) {
        return _json({'data': [], 'meta': {}});
      }
      return _json({
        'data': {
          'status': 'answered',
          'answer': 'Paket Umrah kami umumnya mencakup:\n- Tiket pesawat PP\n'
              '- Visa umrah',
          'sources': [
            {'id': 'package-13', 'type': 'package', 'title': 'Paket Umrah'}
          ],
        }
      });
    });

    await tester.pumpWidget(_panel(
      api,
      onViewPackages: () => opened = true,
    ));
    await tester.enterText(find.byType(TextField), 'Apa saja paket Umrah?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();

    expect(find.text('Lihat Paket Umrah'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));

    await tester.tap(find.text('Lihat Paket Umrah'));
    await tester.pumpAndSettle();
    expect(opened, isTrue);
  });

  testWidgets('S2-S7: follow-up tampil sebagai baris horizontal di atas input',
      (tester) async {
    final api = _api((_) async => _json({
          'data': {'status': 'answered', 'answer': 'Jawaban singkat.'}
        }));

    await tester.pumpWidget(_panel(api));
    await tester.tap(find.text('Dokumen apa saja yang diperlukan?'));
    await tester.pumpAndSettle();

    final row = find.byKey(const ValueKey('assistant-followups'));
    expect(row, findsOneWidget);
    expect(tester.widget<ListView>(row).scrollDirection, Axis.horizontal);

    // Saran yang sudah ditanyakan tidak diulang.
    expect(find.byKey(const ValueKey('assistant-chip-Dokumen apa saja yang diperlukan?')),
        findsNothing);
    expect(find.byKey(const ValueKey('assistant-chip-Berapa lama durasi perjalanan Umrah?')),
        findsOneWidget);
  });

  testWidgets('keyboard terbuka: composer tetap di atas keyboard, tanpa overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(_panel(
      _api((_) async => _json({'data': {}})),
      userName: 'Zara',
    ));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final sendBottom =
        tester.getBottomLeft(find.byKey(const ValueKey('assistant-send'))).dy;
    expect(sendBottom, lessThanOrEqualTo(780 - 300));
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('launcher maskot di beranda membuka chat layar penuh',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: HomepageJemaah(
        api: _api((_) async => _json({'data': [], 'meta': {}})),
      ),
    ));

    expect(find.byType(MascotLauncher), findsOneWidget);
    expect(find.text('Tanya Asisten'), findsNothing);

    await tester.tap(find.byType(MascotLauncher));
    await tester.pumpAndSettle();

    expect(find.byType(AssistantPanel), findsOneWidget);
    expect(find.text('Asisten AI Doa Ibu'), findsOneWidget);
    expect(find.text('Hari ini'), findsOneWidget);
  });

  testWidgets('launcher punya label aksesibilitas Buka Asisten AI',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MascotLauncher(onOpen: () {}),
      ),
    ));
    expect(find.bySemanticsLabel('Buka Asisten AI'), findsWidgets);
    handle.dispose();
  });
}
