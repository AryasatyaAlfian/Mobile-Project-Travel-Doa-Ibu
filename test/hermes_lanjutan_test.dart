import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/models/models.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/assistant_panel.dart';
import 'package:mobile_project_doa_ibu/ui/homepage_jemaah.dart';
import 'package:mobile_project_doa_ibu/ui/maps_page.dart';
import 'package:mobile_project_doa_ibu/ui/profile_page.dart';
import 'package:mobile_project_doa_ibu/ui/sos/sos_pages.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/mascot_launcher.dart';

TravelApi _api(Future<http.Response> Function(http.Request) handler) => TravelApi(
      ApiClient(httpClient: MockClient(handler), baseUrl: 'https://staging.test/api/v1'),
    );

http.Response _json(Object body, [int code = 200]) => http.Response(
      jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
    );

String _nowIso() => DateTime.now().toUtc().toIso8601String();

/// Mock standar MapsPage: tracker pribadi punya grup (kontrak backend nyata).
TravelApi _mapsApi({
  required List<String> sosCalls,
  int Function()? sosAttempts,
  bool failFirstSos = false,
}) =>
    _api((req) async {
      final path = req.url.path;
      if (path.endsWith('/sos')) {
        sosCalls.add(path);
        final attempt = sosAttempts == null ? 0 : sosAttempts();
        if (failFirstSos && attempt == 1) {
          return _json({'message': 'Server Error'}, 500);
        }
        return _json({'data': {'id': 99, 'status': 'received'}}, 201);
      }
      if (path.contains('/me/location/status')) {
        return _json({'data': {'state': 'available'}});
      }
      if (path.contains('/me/location')) {
        return _json({'data': {'id': 1}});
      }
      if (path.contains('/me/group/tracker')) {
        return _json({'data': {'group': {'id': 5, 'name': 'Rombongan A'}, 'members': []}});
      }
      if (path.contains('/me/tracker')) {
        return _json({
          'data': {
            'identity': {'id': 1, 'name': 'Zara Anselma'},
            'group': {'id': 5, 'name': 'Rombongan A'},
            'last_location': null,
            'location_status': null,
          }
        });
      }
      if (path.contains('/me/muthawwif')) {
        return _json({'data': null});
      }
      return _json({'status': 'success', 'data': {}});
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    TravelApi.currentUser = AppUser(
      id: 1,
      name: 'Zara Anselma',
      email: 'zara@traveldoaibu.test',
      isAdmin: false,
      role: 'jemaah',
      roleLabel: 'Jemaah',
    );
  });

  tearDown(() {
    TravelApi.currentUser = null;
  });

  group('MapsPage — konfirmasi & kegagalan SOS (MFE-023)', () {
    void phoneViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
    }

    testWidgets('menekan SOS membuka konfirmasi; Batal tidak mengirim permintaan', (tester) async {
      phoneViewport(tester);
      final calls = <String>[];
      final api = _mapsApi(sosCalls: calls);

      await tester.pumpWidget(MaterialApp(home: MapsPage(api: api)));
      await tester.pump(const Duration(milliseconds: 300));

      // Membuka layar tracker tidak pernah mengirim SOS.
      expect(calls, isEmpty, reason: 'membuka layar tidak boleh mengirim SOS');

      await tester.tap(find.text('SOS'));
      await tester.pumpAndSettle();

      expect(find.text('Kirim panggilan darurat?'), findsOneWidget);
      expect(calls, isEmpty, reason: 'belum boleh ada POST /sos sebelum konfirmasi');

      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();

      expect(find.text('Kirim panggilan darurat?'), findsNothing);
      expect(calls, isEmpty);
      expect(find.text('SOS TERKIRIM'), findsNothing);
      expect(find.text('SOS'), findsOneWidget);
    });

    testWidgets('kegagalan server tidak ditampilkan sebagai terkirim dan bisa dicoba lagi', (tester) async {
      phoneViewport(tester);
      final calls = <String>[];
      var attempts = 0;
      final api = _mapsApi(
        sosCalls: calls,
        sosAttempts: () => ++attempts,
        failFirstSos: true,
      );

      await tester.pumpWidget(MaterialApp(home: MapsPage(api: api)));
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('SOS'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kirim SOS'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(calls.length, 1);
      expect(find.text('SOS TERKIRIM'), findsNothing, reason: 'gagal tidak boleh tampil sebagai terkirim');
      expect(find.text('Coba lagi'), findsOneWidget);

      // Coba lagi: konfirmasi muncul lagi lalu kirim ulang → berhasil.
      await tester.tap(find.text('Coba lagi'));
      // MapsPage punya timer latar; pakai pump berdurasi seperti test peta lain.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Kirim panggilan darurat?'), findsOneWidget);
      await tester.tap(find.text('Kirim SOS'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(calls.length, 2);
      expect(find.text('SOS TERKIRIM'), findsOneWidget);
    });
  });

  group('SosListPage — daftar & detail SOS petugas (MFE-027)', () {
    testWidgets('menampilkan pelapor, grup, status, dan lokasi tidak tersedia tanpa mengarang', (tester) async {
      final api = _api((req) async {
        if (req.method == 'GET' && req.url.path.endsWith('/sos')) {
          return _json({
            'data': [
              {
                'id': 7,
                'status': 'received',
                'reporter': {'id': 3, 'name': 'Zara Anselma', 'phone': '081200000003'},
                'group': {'departure_group': 'Rombongan A'},
                'delivery': {'received_at': _nowIso()},
                'location': {'available': false, 'latitude': null, 'longitude': null, 'unavailable_reason': 'unavailable'},
              },
              {
                'id': 8,
                'status': 'resolved',
                'reporter': {'id': 4, 'name': 'Nadia Putri', 'phone': '081200000004'},
                'group': {'departure_group': 'Rombongan B'},
                'delivery': {'received_at': _nowIso()},
                'location': {'available': true, 'latitude': 21.4225, 'longitude': 39.8262, 'recorded_at': _nowIso()},
              },
            ],
          });
        }
        return _json({'data': {}});
      });

      await tester.pumpWidget(MaterialApp(home: SosListPage(api: api)));
      await tester.pumpAndSettle();

      expect(find.text('Zara Anselma · Rombongan A'), findsOneWidget);
      expect(find.textContaining('lokasi tidak tersedia'), findsOneWidget);
      expect(find.text('Nadia Putri · Rombongan B'), findsOneWidget);
      // Chip filter status 'Selesai' + subtitle baris 'Baru saja · Selesai'.
      expect(find.textContaining('Selesai'), findsWidgets);

      // Buka laporan pertama: rincian & aksi Tangani (belum ditanggapi).
      await tester.tap(find.text('Zara Anselma · Rombongan A'));
      await tester.pumpAndSettle();
      expect(find.text('SOS · Zara Anselma'), findsOneWidget);
      expect(find.text('Lokasi: tidak tersedia'), findsOneWidget);
      expect(find.text('Diterima server'), findsWidgets);
      expect(find.text('Tangani'), findsOneWidget);
      expect(find.text('Selesaikan'), findsNothing);
    });
  });

  group('AssistantPanel — indikator proses & jawaban panjang (MFE-016 / 4328)', () {
    testWidgets('lima saran awal tampil, indikator mengetik diganti bubble jawaban', (tester) async {
      final completer = Completer<http.Response>();
      final api = _api((req) async {
        if (req.url.path.endsWith('/assistant/chat')) return completer.future;
        return _json({'data': {}});
      });

      await tester.pumpWidget(MaterialApp(home: Scaffold(body: AssistantPanel(api: api, userName: 'Zara'))));
      expect(kAssistantSuggestions.length, 5);
      for (final s in kAssistantSuggestions) {
        expect(find.text(s), findsOneWidget);
      }
      expect(find.textContaining('Zara'), findsWidgets);

      await tester.enterText(find.byType(TextField), 'Kapan manasik umrah?');
      await tester.pump();
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pump();

      expect(find.text('Asisten AI sedang mengetik...'), findsOneWidget);

      completer.complete(_json({
        'data': {
          'status': 'answered',
          'answer': 'Manasik dilakukan 2-3 kali sebelum keberangkatan.',
          'sources': [],
          'message': 'Jawaban disusun AI.',
        }
      }));
      await tester.pumpAndSettle();

      expect(find.text('Asisten AI sedang mengetik...'), findsNothing);
      expect(find.textContaining('Manasik dilakukan 2-3 kali'), findsOneWidget);
    });

    testWidgets('jawaban panjang tidak menutupi kolom input dan tetap bisa digulir', (tester) async {
      final longAnswer = List.generate(60, (i) => 'Baris jawaban panjang ke-${i + 1}.').join('\n');
      final api = _api((req) async {
        if (req.url.path.endsWith('/assistant/chat')) {
          return _json({
            'data': {
              'status': 'answered',
              'answer': longAnswer,
              'sources': [],
              'message': 'Jawaban disusun AI.',
            }
          });
        }
        return _json({'data': {}});
      });

      await tester.pumpWidget(MaterialApp(home: Scaffold(body: AssistantPanel(api: api))));
      await tester.enterText(find.byType(TextField), 'Ceritakan manasik?');
      await tester.pump();
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byTooltip('Kirim'), findsOneWidget);
      // Bubble jawaban ada di daftar dan kolom input tetap terlihat di layar.
      expect(find.textContaining('Baris jawaban panjang ke-1.'), findsOneWidget);
      expect(tester.getRect(find.byType(TextField)).bottom, lessThanOrEqualTo(tester.view.physicalSize.height));
    });
  });

  group('HomepageJemaah — launcher Asisten AI (4328)', () {
    testWidgets('tombol Tanya Asisten di beranda membuka panel Asisten AI', (tester) async {
      final api = _api((req) async {
        if (req.url.path.endsWith('/packages')) {
          return _json({
            'data': [
              {
                'id': 1,
                'name': 'Paket Umrah Spesial',
                'slug': 'paket-umrah-spesial',
                'formatted_price': 'Rp 28.000.000',
                'excerpt': 'Perjalanan umrah barokah',
                'category': {'id': 1, 'name': 'Umrah', 'slug': 'umrah'},
              }
            ],
            'meta': {'current_page': 1, 'last_page': 1, 'total': 1},
          });
        }
        return _json({'data': {}});
      });

      await tester.pumpWidget(MaterialApp(home: Scaffold(body: HomepageJemaah(api: api))));
      await tester.pumpAndSettle();

      expect(find.byType(MascotLauncher), findsOneWidget);
      await tester.tap(find.byType(MascotLauncher));
      await tester.pumpAndSettle();

      expect(find.byType(AssistantPanel), findsOneWidget);
      expect(find.text('Dokumen apa saja yang diperlukan?'), findsOneWidget);
    });
  });

  group('ProfilePage — profil staf/muthawwif yang sedang login (MFE-029)', () {
    testWidgets('menampilkan identitas akun muthawwif dari sesi aktif', (tester) async {
      TravelApi.currentUser = AppUser(
        id: 2,
        name: 'Ust. Ahmad Fauzi',
        email: 'ahmad.fauzi@traveldoaibu.test',
        isAdmin: false,
        role: 'muthawwif',
        roleLabel: 'Muthawwif',
        phone: '081234567890',
      );
      final api = _api((req) async {
        if (req.url.path.endsWith('/me/profile')) {
          return _json({
            'data': {
              'id': 2,
              'name': 'Ust. Ahmad Fauzi',
              'email': 'ahmad.fauzi@traveldoaibu.test',
              'phone': '081234567890',
              'role': 'muthawwif',
              'profile': {'bio': 'Pembimbing umrah', 'specialization': 'Manasik'},
              'guided_jemaah_count': 12,
            }
          });
        }
        return _json({'data': {}});
      });

      await tester.pumpWidget(MaterialApp(home: ProfilePage(api: api, onLogout: () {}, isMuthawwif: true)));
      await tester.pumpAndSettle();

      expect(find.text('Ust. Ahmad Fauzi'), findsOneWidget);
      expect(find.text('ahmad.fauzi@traveldoaibu.test'), findsOneWidget);
      expect(find.text('Kelola Jemaah per Grup'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });
  });
}
