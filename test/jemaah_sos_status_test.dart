import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/models/models.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/profile_page.dart';
import 'package:mobile_project_doa_ibu/ui/sos/sos_pages.dart';

const String _receivedIso = '2026-12-14T10:00:00Z';
const String _ackIso = '2026-12-14T10:05:00Z';
const String _resolvedIso = '2026-12-14T10:20:00Z';

Map<String, dynamic> _report(
  int id, {
  String status = 'received',
  String message = 'Panggilan Darurat Jemaah Lapangan',
  String? ackNote,
  int? reporterId,
  String reporterName = 'Jemaah',
}) {
  final updates = <Map<String, dynamic>>[];
  if (status == 'acknowledged' || status == 'resolved') {
    updates.add({
      'action': 'acknowledge',
      'from_status': 'received',
      'to_status': 'acknowledged',
      'note': ackNote,
      'actor': {
        'id': 2,
        'name': 'Ust. Felix',
        'role': 'muthawwif',
        'role_label': 'Muthawwif',
      },
      'created_at': _ackIso,
    });
  }
  if (status == 'resolved') {
    updates.add({
      'action': 'resolve',
      'from_status': 'acknowledged',
      'to_status': 'resolved',
      'note': null,
      'actor': {
        'id': 2,
        'name': 'Ust. Felix',
        'role': 'muthawwif',
        'role_label': 'Muthawwif',
      },
      'created_at': _resolvedIso,
    });
  }
  return {
    'id': id,
    'status': status,
    'status_label': status,
    'message': message,
    'delivery': {'stored': true, 'received_at': _receivedIso},
    'handling': {
      'responded': status != 'received',
      'acknowledged_at': status == 'received' ? null : _ackIso,
      'acknowledged_by': status == 'received'
          ? null
          : {'id': 2, 'name': 'Ust. Felix', 'role': 'muthawwif'},
      'resolved_at': status == 'resolved' ? _resolvedIso : null,
      'resolved_by': status == 'resolved'
          ? {'id': 2, 'name': 'Ust. Felix', 'role': 'muthawwif'}
          : null,
      'updates': updates,
    },
    'location': {
      'available': true,
      'latitude': -6.2,
      'longitude': 106.8,
      'accuracy_m': 5.0,
      'recorded_at': _receivedIso,
      'unavailable_reason': null,
    },
    'group': {'group_name': 'Rombongan A'},
    if (reporterId != null)
      'reporter': {'id': reporterId, 'name': reporterName, 'phone': null},
  };
}

http.Response _json(Object body, [int code = 200]) => http.Response(
      jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
    );

TravelApi _api(Future<http.Response> Function(http.Request) handler) =>
    TravelApi(ApiClient(
      httpClient: MockClient(handler),
      baseUrl: 'https://staging.test/api/v1',
    ));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppStorage.instance.clear();
    TravelApi.currentUser = AppUser(
      id: 3,
      name: 'Zara Anselma',
      email: 'zara@test.local',
      isAdmin: false,
      role: 'jemaah',
      roleLabel: 'Jemaah',
    );
  });

  tearDown(() {
    TravelApi.currentUser = null;
  });

  testWidgets('A07: status received/acknowledged/resolved, waktu, dan catatan petugas tampil jujur',
      (tester) async {
    final api = _api((req) async {
      expect(req.method, 'GET');
      expect(req.url.path.endsWith('/sos'), isTrue);
      return _json({
        'data': [
          _report(10),
          _report(11, status: 'acknowledged', ackNote: 'Sedang diarahkan ke tenda medis'),
          _report(12, status: 'resolved', ackNote: 'Sudah ditangani tim medis'),
        ],
      });
    });

    await tester.pumpWidget(MaterialApp(home: SosStatusPage(api: api)));
    await tester.pumpAndSettle();

    final receivedCard = find.byKey(const Key('sos-status-card-10'));
    final ackCard = find.byKey(const Key('sos-status-card-11'));
    final resolvedCard = find.byKey(const Key('sos-status-card-12'));
    expect(receivedCard, findsOneWidget);
    expect(ackCard, findsOneWidget);
    expect(resolvedCard, findsOneWidget);

    expect(
      find.descendant(of: receivedCard, matching: find.text('Diterima server')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: receivedCard,
        matching: find.textContaining('belum tentu sudah menanggapi'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: receivedCard, matching: find.text('Dilaporkan')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: receivedCard,
        matching: find.text(sosDateTimeLabel(DateTime.parse(_receivedIso))),
      ),
      findsOneWidget,
    );
    // Laporan received tidak boleh menampilkan catatan/tanda tangan petugas.
    expect(
      find.descendant(of: receivedCard, matching: find.text('Catatan petugas')),
      findsNothing,
    );
    expect(
      find.descendant(of: receivedCard, matching: find.text('Ditanggapi')),
      findsNothing,
    );

    expect(
      find.descendant(
        of: ackCard,
        matching: find.text('Ditanggapi petugas'),
      ),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: ackCard,
        matching: find.text(sosDateTimeLabel(DateTime.parse(_ackIso))),
      ),
      findsWidgets,
    );
    expect(
      find.descendant(
        of: ackCard,
        matching: find.text('Catatan petugas'),
      ),
      findsOneWidget,
    );
    expect(find.text('Sedang diarahkan ke tenda medis'), findsOneWidget);

    expect(
      find.descendant(of: resolvedCard, matching: find.text('Selesai')),
      findsWidgets,
    );
    expect(find.text('Sudah ditangani tim medis'), findsOneWidget);
    expect(find.text('Catatan petugas'), findsNWidgets(2));

    // Detail menampilkan pesan & riwayat penanganan dari payload server.
    await tester.tap(ackCard);
    await tester.pumpAndSettle();
    expect(find.text('Detail Laporan SOS #11'), findsOneWidget);
    expect(find.text('Riwayat penanganan'), findsOneWidget);
    expect(find.text('Pesan'), findsOneWidget);
  });

  testWidgets('A07: tombol refresh memuat ulang status terbaru dari server',
      (tester) async {
    var calls = 0;
    final api = _api((req) async {
      calls++;
      if (calls == 1) {
        return _json({
          'data': [_report(20)],
        });
      }
      return _json({
        'data': [_report(20, status: 'resolved')],
      });
    });

    await tester.pumpWidget(MaterialApp(home: SosStatusPage(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Diterima server'), findsOneWidget);
    expect(find.text('Selesai'), findsNothing);

    await tester.tap(find.byKey(const Key('sos-status-refresh')));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('Diterima server'), findsNothing);
    expect(find.text('Selesai'), findsWidgets);
  });

  testWidgets('A07: empty state jujur saat belum ada laporan',
      (tester) async {
    final api = _api((_) async => _json({'data': []}));

    await tester.pumpWidget(MaterialApp(home: SosStatusPage(api: api)));
    await tester.pumpAndSettle();

    expect(find.text('Belum ada laporan SOS.'), findsOneWidget);
    expect(find.byKey(const Key('sos-status-refresh')), findsOneWidget);
    expect(find.text('Coba lagi'), findsNothing);
  });

  testWidgets('A07: error state tidak menjadi empty state dan bisa dicoba lagi',
      (tester) async {
    var calls = 0;
    final api = _api((_) async {
      calls++;
      if (calls == 1) return _json({'message': 'Server error'}, 500);
      return _json({
        'data': [_report(30)],
      });
    });

    await tester.pumpWidget(MaterialApp(home: SosStatusPage(api: api)));
    await tester.pumpAndSettle();

    expect(find.textContaining('gagal dimuat'), findsOneWidget);
    expect(find.text('Belum ada laporan SOS.'), findsNothing);
    expect(find.byKey(const Key('sos-status-retry')), findsOneWidget);

    await tester.tap(find.byKey(const Key('sos-status-retry')));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.textContaining('gagal dimuat'), findsNothing);
    expect(find.text('Diterima server'), findsOneWidget);
  });

  testWidgets('A07: laporan akun lain tidak ditampilkan', (tester) async {
    final api = _api((_) async => _json({
          'data': [
            _report(40), // milik sendiri: server tidak mengirim reporter
            _report(41, status: 'resolved', reporterId: 99, reporterName: 'Orang Lain'),
          ],
        }));

    await tester.pumpWidget(MaterialApp(home: SosStatusPage(api: api)));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sos-status-card-40')), findsOneWidget);
    expect(find.byKey(const Key('sos-status-card-41')), findsNothing);
    expect(find.text('Diterima server'), findsOneWidget);
    expect(find.text('Selesai'), findsNothing);
  });

  testWidgets('A07: menu profil jemaah membuka halaman Status SOS Saya',
      (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    var sosRequests = 0;
    final api = _api((req) async {
      if (req.url.path.endsWith('/me/profile')) {
        return _json({
          'name': 'Zara Anselma',
          'email': 'zara@test.local',
          'phone': '08123456789',
        });
      }
      if (req.url.path.endsWith('/sos')) {
        sosRequests++;
        return _json({'data': [_report(50)]});
      }
      return _json({'status': 'success', 'data': {}});
    });

    await tester.pumpWidget(MaterialApp(
      home: ProfilePage(api: api, onLogout: () {}),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final menu = find.text('Status SOS Saya');
    expect(menu, findsOneWidget);
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();

    expect(find.byType(SosStatusPage), findsOneWidget);
    expect(sosRequests, 1);
    expect(find.text('Diterima server'), findsOneWidget);
  });
}
