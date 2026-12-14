import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/maps_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TravelApi.currentUser = null;
    AppStorage.instance.clear();
  });

  void setupScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  TravelApi buildApi(Future<http.Response> Function(http.Request) onSos) {
    return TravelApi(
      ApiClient(
        baseUrl: 'http://test.local/api',
        httpClient: MockClient((request) async {
          if (request.url.path.contains('/me/location')) {
            return http.Response('{"data":{"id":1}}', 200);
          }
          if (request.url.path.contains('/me/tracker')) {
            return http.Response(
              '{"data":{"identity":{"name":"Zara"},"group":{"code":"A"},'
              '"last_location":{"latitude":21.4,"longitude":39.8}}}',
              200,
            );
          }
          if (request.method == 'POST' && request.url.path.endsWith('/sos')) {
            return onSos(request);
          }
          return http.Response('{"status":"error"}', 404);
        }),
      ),
    );
  }

  Future<void> openConfirmDialog(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('sos-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('sos-confirm-dialog')), findsOneWidget);
  }

  Future<void> confirmSend(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('sos-confirm-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> disposeTree(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets('A06: konfirmasi pra-kirim muncul dan Batal tidak mengirim POST',
      (tester) async {
    setupScreen(tester);
    final posts = <String>[];
    final api = buildApi((request) async {
      posts.add(request.headers['Idempotency-Key'] ?? '');
      return http.Response(
        '{"data":{"id":5,"status":"received"},"replayed":false}',
        201,
      );
    });

    await tester.pumpWidget(MaterialApp(home: MapsPage(api: api)));
    await tester.pump(const Duration(milliseconds: 300));

    await openConfirmDialog(tester);
    expect(
      find.textContaining('mengirim lokasi Anda ke petugas'),
      findsOneWidget,
    );
    expect(posts, isEmpty);

    await tester.tap(find.byKey(const Key('sos-confirm-cancel')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('sos-confirm-dialog')), findsNothing);
    expect(posts, isEmpty);
    expect(find.text('SOS TERKIRIM'), findsNothing);

    await openConfirmDialog(tester);
    await confirmSend(tester);
    expect(posts.length, 1);
    expect(find.text('SOS TERKIRIM'), findsOneWidget);
    expect(find.text('✓ Terkirim'), findsOneWidget);

    await disposeTree(tester);
  });

  testWidgets('A06: gagal menampilkan BELUM TERKIRIM + COBA LAGI, retry pakai key sama',
      (tester) async {
    setupScreen(tester);
    final keys = <String>[];
    final bodies = <String>[];
    var attempt = 0;
    final api = buildApi((request) async {
      keys.add(request.headers['Idempotency-Key'] ?? '');
      bodies.add(request.body);
      attempt++;
      if (attempt == 1) {
        return http.Response('{"message":"offline"}', 503);
      }
      return http.Response(
        '{"data":{"id":6,"status":"received"},"replayed":false}',
        201,
      );
    });

    await tester.pumpWidget(MaterialApp(home: MapsPage(api: api)));
    await tester.pump(const Duration(milliseconds: 300));

    await openConfirmDialog(tester);
    await confirmSend(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(keys.length, 1);
    expect(find.text('BELUM TERKIRIM'), findsOneWidget);
    expect(find.text('COBA LAGI'), findsOneWidget);
    expect(find.text('✓ Terkirim'), findsNothing);
    expect(find.text('SOS TERKIRIM'), findsNothing);
    expect(find.text('SOS aktif'), findsNothing);

    await tester.tap(find.text('COBA LAGI'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(keys.length, 2);
    expect(keys[0], keys[1]);
    expect(bodies[0], bodies[1]);
    expect(find.text('SOS TERKIRIM'), findsOneWidget);
    expect(find.text('✓ Terkirim'), findsOneWidget);
    expect(find.text('BELUM TERKIRIM'), findsNothing);

    await disposeTree(tester);
  });

  testWidgets('A06: Terkirim baru tampil setelah server membalas 2xx',
      (tester) async {
    setupScreen(tester);
    final completer = Completer<http.Response>();
    final api = buildApi((_) => completer.future);

    await tester.pumpWidget(MaterialApp(home: MapsPage(api: api)));
    await tester.pump(const Duration(milliseconds: 300));

    await openConfirmDialog(tester);
    await tester.tap(find.byKey(const Key('sos-confirm-send')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Masih menunggu respons: belum boleh mengklaim terkirim.
    expect(find.text('MENGIRIM SOS...'), findsOneWidget);
    expect(find.text('✓ Terkirim'), findsNothing);
    expect(find.text('SOS TERKIRIM'), findsNothing);
    expect(find.text('SOS aktif'), findsNothing);

    completer.complete(http.Response(
      '{"data":{"id":7,"status":"received"},"replayed":false}',
      201,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('SOS TERKIRIM'), findsOneWidget);
    expect(find.text('✓ Terkirim'), findsOneWidget);
    expect(find.text('Laporan darurat diterima server'), findsOneWidget);

    await disposeTree(tester);
  });

  testWidgets('A06: Batalkan setelah terkirim tidak mengklaim laporan dibatalkan',
      (tester) async {
    setupScreen(tester);
    final api = buildApi((_) async => http.Response(
          '{"data":{"id":8,"status":"received"},"replayed":false}',
          201,
        ));

    await tester.pumpWidget(MaterialApp(home: MapsPage(api: api)));
    await tester.pump(const Duration(milliseconds: 300));
    await openConfirmDialog(tester);
    await confirmSend(tester);
    expect(find.text('✓ Terkirim'), findsOneWidget);

    await tester.tap(find.text('Batalkan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('SOS TERKIRIM'), findsOneWidget);
    expect(find.text('✓ Terkirim'), findsOneWidget);
    expect(find.textContaining('tidak dapat dibatalkan'), findsOneWidget);
    expect(find.textContaining('Panggilan Darurat Dibatalkan'), findsNothing);

    await disposeTree(tester);
  });

  testWidgets('A06: Batalkan setelah gagal hanya menutup tampilan lokal',
      (tester) async {
    setupScreen(tester);
    final api = buildApi((_) async => http.Response('{"message":"offline"}', 503));

    await tester.pumpWidget(MaterialApp(home: MapsPage(api: api)));
    await tester.pump(const Duration(milliseconds: 300));
    await openConfirmDialog(tester);
    await confirmSend(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('BELUM TERKIRIM'), findsOneWidget);

    await tester.tap(find.text('Batalkan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('belum terkirim ke petugas'), findsOneWidget);
    expect(find.text('BELUM TERKIRIM'), findsNothing);
    expect(find.text('SOS'), findsOneWidget);
    expect(find.textContaining('Panggilan Darurat Dibatalkan'), findsNothing);
  });
}
