import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/main.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/homepage_jemaah.dart';
import 'package:mobile_project_doa_ibu/ui/register_page.dart';

/// Registrasi dari halaman awal: `TravelApi.register` langsung menyimpan sesi,
/// sehingga RootNavigation mengganti InitialLandingPage dengan beranda saat
/// dialog "Pendaftaran Berhasil!" masih tampil. Tombol "Masuk Sekarang" tidak
/// boleh memakai context State halaman awal yang sudah tidak aktif — ia harus
/// menutup rute daftar dan memperlihatkan beranda.
void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });
  tearDownAll(() {
    GoogleFonts.config.allowRuntimeFetching = true;
  });
  setUp(() {
    AppStorage.instance.clear();
    TravelApi.currentUser = null;
  });
  tearDown(() {
    TravelApi.currentUser = null;
    AppStorage.instance.clear();
  });

  Map<String, dynamic> jemaahJson() => {
        'id': 41,
        'name': 'Siti Uji',
        'email': 'siti.uji@traveldoaibu.test',
        'phone': '081234560077',
        'role': 'jemaah',
        'role_label': 'Jemaah',
        'is_admin': false,
      };

  testWidgets(
      'Daftar dari halaman awal: "Masuk Sekarang" menutup form daftar dan masuk ke beranda',
      (tester) async {
    tester.view.physicalSize = const Size(414, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = ApiClient(
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/register')) {
          return http.Response(
            jsonEncode({'token': 'register_session_token', 'user': jemaahJson()}),
            201,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/auth/me')) {
          return http.Response(
            jsonEncode({'data': jemaahJson()}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (path.endsWith('/packages')) {
          return http.Response(
            jsonEncode({
              'data': [],
              'meta': {'current_page': 1, 'last_page': 1, 'total': 0},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200,
            headers: {'content-type': 'application/json'});
      }),
      baseUrl: 'http://test',
    );
    final api = TravelApi(client);

    await tester.pumpWidget(MaterialApp(home: RootNavigation(api: api)));
    await tester.pumpAndSettle();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    await tester.tap(find.text('Daftar'));
    await tester.pumpAndSettle();
    expect(find.byType(RegisterPage), findsOneWidget);

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Siti Uji');
    await tester.enterText(fields.at(1), 'siti.uji@traveldoaibu.test');
    await tester.enterText(fields.at(2), '081234560077');
    await tester.enterText(fields.at(3), 'Rahasia12345');
    await tester.enterText(fields.at(4), 'Rahasia12345');
    await tester.tap(find.text('DAFTAR'));
    await tester.pumpAndSettle();

    expect(find.text('Pendaftaran Berhasil!'), findsOneWidget);
    await tester.tap(find.text('Masuk Sekarang'));
    await tester.pumpAndSettle();

    expect(find.text('Pendaftaran Berhasil!'), findsNothing);
    expect(find.byType(RegisterPage), findsNothing);
    expect(find.byType(HomepageJemaah), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump();
  });
}
