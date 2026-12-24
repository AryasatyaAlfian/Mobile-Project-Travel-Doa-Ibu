import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/guest_session.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/main.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/mascot_launcher.dart';
import 'package:mobile_project_doa_ibu/ui/homepage_jemaah.dart';
import 'package:mobile_project_doa_ibu/ui/initial_landing_page.dart';
import 'package:mobile_project_doa_ibu/ui/login_page.dart';
import 'package:mobile_project_doa_ibu/ui/maps_page.dart';
import 'package:mobile_project_doa_ibu/ui/profile_page.dart';
import 'package:mobile_project_doa_ibu/ui/ticket_page.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/guest_gate.dart';

/// Mode tamu: jelajah tanpa akun, fitur khusus akun meminta masuk/daftar.
void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  tearDownAll(() => GoogleFonts.config.allowRuntimeFetching = true);
  setUp(() {
    AppStorage.instance.clear();
    TravelApi.currentUser = null;
  });

  final requests = <String>[];

  TravelApi guestApi() {
    requests.clear();
    return TravelApi(ApiClient(
      baseUrl: 'http://test/api/v1',
      httpClient: MockClient((request) async {
        requests.add(request.url.path);
        return http.Response(
          jsonEncode({'data': [], 'meta': {'current_page': 1, 'last_page': 1, 'total': 0}}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    ));
  }

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(414, 896);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('layar pembuka menampilkan "Jelajahi tanpa akun" tanpa menghilangkan LOGIN & Daftar', (tester) async {
    await phone(tester);
    var explored = 0;
    await tester.pumpWidget(MaterialApp(
      home: InitialLandingPage(api: guestApi(), onStart: () {}, onExploreAsGuest: () => explored++),
    ));
    await tester.pumpAndSettle();

    expect(find.text('LOGIN'), findsOneWidget);
    expect(find.text('Daftar'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('explore_as_guest')));
    expect(explored, 1);
  });

  testWidgets('tanpa callback tamu, layar pembuka tetap seperti desain asli', (tester) async {
    await phone(tester);
    await tester.pumpWidget(MaterialApp(home: InitialLandingPage(api: guestApi(), onStart: () {})));
    await tester.pumpAndSettle();
    expect(find.text('Jelajahi tanpa akun'), findsNothing);
  });

  testWidgets('tamu bisa melihat beranda; Tiket, Peta, Profil terkunci tanpa memanggil API pribadi', (tester) async {
    await phone(tester);
    final api = guestApi();
    await tester.pumpWidget(MaterialApp(home: MainScreen(api: api, isGuest: true, onBackToWelcome: () {})));
    await tester.pumpAndSettle();

    expect(find.byType(HomepageJemaah), findsOneWidget);
    expect(find.textContaining('Tamu'), findsWidgets);

    await tester.tap(find.byIcon(Icons.confirmation_num_outlined));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('guest_ticket_tab')), findsOneWidget);
    expect(find.byType(TicketPage), findsNothing);

    await tester.tap(find.byIcon(Icons.map_outlined).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('guest_maps_tab')), findsOneWidget);
    expect(find.byType(MapsPage), findsNothing);

    await tester.tap(find.byIcon(Icons.person_outline).last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('guest_profile_tab')), findsOneWidget);
    expect(find.byType(ProfilePage), findsNothing);
    expect(find.text('Hubungi Kami'), findsOneWidget);

    // Endpoint pribadi tidak pernah dipanggil dalam mode tamu.
    for (final path in requests) {
      expect(path, isNot(anyOf(contains('/me/'), contains('/sos'), contains('/documents'))));
    }
  });

  testWidgets('maskot AI di beranda tamu meminta masuk, tidak membuka chat', (tester) async {
    await phone(tester);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: HomepageJemaah(api: guestApi(), isGuest: true))));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(MascotLauncher));
    await tester.pumpAndSettle();
    expect(find.text('Masuk untuk bertanya ke Asisten AI'), findsOneWidget);
    expect(requests.where((p) => p.contains('/assistant')), isEmpty);
  });

  testWidgets('tombol MASUK di tab terkunci membuka halaman login', (tester) async {
    await phone(tester);
    await tester.pumpWidget(MaterialApp(home: MainScreen(api: guestApi(), isGuest: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.confirmation_num_outlined));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('guest_login_button')));
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
  });

  testWidgets('GuestGate.require: tamu melihat ajakan masuk, pengguna login langsung lanjut', (tester) async {
    await phone(tester);
    final api = guestApi();
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await GuestGate.require(context, api, title: 'Masuk untuk memesan paket', message: 'Uji'),
            child: const Text('Pesan'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Pesan'));
    await tester.pumpAndSettle();
    expect(find.text('Masuk untuk memesan paket'), findsOneWidget);
    expect(find.byKey(const ValueKey('guest_register_link')), findsOneWidget);
    Navigator.of(tester.element(find.text('Masuk untuk memesan paket'))).pop();
    await tester.pumpAndSettle();
    expect(result, isFalse);

    api.client.token = 'token-uji';
    await tester.tap(find.text('Pesan'));
    await tester.pumpAndSettle();
    expect(find.text('Masuk untuk memesan paket'), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('pilihan tamu diingat: aplikasi dibuka lagi langsung ke beranda tamu', (tester) async {
    await phone(tester);
    GuestSession.enter();
    await tester.pumpWidget(MyApp(api: guestApi()));
    await tester.pumpAndSettle();

    expect(find.byType(InitialLandingPage), findsNothing);
    final main = tester.widget<MainScreen>(find.byType(MainScreen));
    expect(main.isGuest, isTrue);

    // "Kembali ke halaman awal" menghapus mode tamu.
    await tester.tap(find.byIcon(Icons.person_outline).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kembali ke halaman awal'));
    await tester.pumpAndSettle();
    expect(find.byType(InitialLandingPage), findsOneWidget);
    expect(GuestSession.isActive, isFalse);
  });
}
