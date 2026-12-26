import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/sos/sos_pages.dart';

Map<String, dynamic> _report(
  int id, {
  String status = 'received',
  String name = 'Jemaah',
}) =>
    {
      'id': id,
      'status': status,
      'delivery': {
        'received_at': DateTime.now().toUtc().toIso8601String(),
      },
      'location': {
        'available': true,
        'latitude': -6.2,
        'longitude': 106.8,
        'recorded_at': DateTime.now().toUtc().toIso8601String(),
      },
      'group': {'group_name': 'Rombongan A'},
      'reporter': {'id': 1000 + id, 'name': name, 'phone': null},
    };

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

Future<void> _scrollToFooter(WidgetTester tester) async {
  // Footer adalah item lazy di ujung ListView; ia belum ada di tree sampai
  // digulir. Jangan memakai scrollUntilVisible karena finder-nya belum ada.
  final list = find.byType(ListView).last;
  for (var i = 0; i < 12; i++) {
    if (find.text('Muat lebih banyak').evaluate().isNotEmpty) return;
    await tester.drag(list, const Offset(0, -600));
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('halaman 2 gagal: halaman 1 tetap tampil dan bisa dicoba lagi',
      (tester) async {
    final pages = <String?>[];
    var attempt = 0;
    final api = _api((req) async {
      final page = req.url.queryParameters['page'];
      pages.add(page);
      if (page == '1') {
        return _json({
          'data': [
            for (var i = 1; i <= 20; i++) _report(i, name: 'Jemaah $i'),
          ],
        });
      }
      attempt++;
      if (attempt == 1) {
        return _json({'message': 'server down'}, 500);
      }
      return _json({
        'data': [_report(21, name: 'Jemaah 21')],
      });
    });

    await tester.pumpWidget(MaterialApp(home: SosListPage(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Jemaah 1 · Rombongan A'), findsOneWidget);

    await _scrollToFooter(tester);
    await tester.tap(find.text('Muat lebih banyak'));
    await tester.pumpAndSettle();

    // Data halaman 1 tetap ada; kegagalan hanya muncul sebagai footer.
    expect(find.textContaining('gagal dimuat'), findsOneWidget);
    expect(find.text('Jemaah 20 · Rombongan A'), findsOneWidget);
    expect(find.text('Belum ada laporan SOS.'), findsNothing);

    // Tombol retry meminta halaman yang sama (2), bukan halaman 3.
    await tester.tap(find.text('Muat lebih banyak'));
    await tester.pumpAndSettle();
    expect(pages, ['1', '2', '2']);
    expect(find.text('Jemaah 21 · Rombongan A'), findsOneWidget);
  });

  testWidgets('halaman berikutnya yang berisi id sama tidak diduplikasi',
      (tester) async {
    final api = _api((req) async {
      if (req.url.queryParameters['page'] == '1') {
        return _json({
          'data': [
            for (var i = 1; i <= 20; i++) _report(i, name: 'Jemaah $i'),
          ],
        });
      }
      return _json({
        'data': [
          _report(20, name: 'DUPLIKAT'),
          _report(21, name: 'Jemaah 21'),
          _report(22, name: 'Jemaah 22'),
        ],
      });
    });

    await tester.pumpWidget(MaterialApp(home: SosListPage(api: api)));
    await tester.pumpAndSettle();
    await _scrollToFooter(tester);
    await tester.tap(find.text('Muat lebih banyak'));
    await tester.pumpAndSettle();

    expect(find.textContaining('DUPLIKAT'), findsNothing);
    expect(find.text('Jemaah 20 · Rombongan A'), findsOneWidget);
    expect(find.text('Jemaah 21 · Rombongan A'), findsOneWidget);
  });

  testWidgets('ganti filter mereset halaman ke 1 dan mengganti data',
      (tester) async {
    final requests = <Uri>[];
    final api = _api((req) async {
      requests.add(req.url);
      final status = req.url.queryParameters['status'];
      if (status == 'resolved') {
        return _json({
          'data': [_report(99, status: 'resolved', name: 'Jemaah 99')],
        });
      }
      if (req.url.queryParameters['page'] == '1') {
        return _json({
          'data': [
            for (var i = 1; i <= 20; i++) _report(i, name: 'Jemaah $i'),
          ],
        });
      }
      return _json({
        'data': [
          for (var i = 21; i <= 40; i++) _report(i, name: 'Jemaah $i'),
        ],
      });
    });

    await tester.pumpWidget(MaterialApp(home: SosListPage(api: api)));
    await tester.pumpAndSettle();
    await _scrollToFooter(tester);
    await tester.tap(find.text('Muat lebih banyak'));
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['page'], '2');

    // Filter bar tidak ikut ter-scroll karena berada di luar ListView.
    await tester.tap(find.text('Selesai'));
    await tester.pumpAndSettle();

    final filtered = requests.last;
    expect(filtered.queryParameters['status'], 'resolved');
    expect(filtered.queryParameters['page'], '1');
    expect(filtered.queryParameters['per_page'], '20');
    expect(find.text('Jemaah 99 · Rombongan A'), findsOneWidget);
    expect(find.textContaining('Jemaah 1 ·'), findsNothing);
  });

  testWidgets('filter tanpa hasil menampilkan pesan khusus, bukan daftar kosong palsu',
      (tester) async {
    final api = _api((req) async {
      final status = req.url.queryParameters['status'];
      if (status != null) return _json({'data': []});
      return _json({
        'data': [_report(1, name: 'Jemaah 1')],
      });
    });

    await tester.pumpWidget(MaterialApp(home: SosListPage(api: api)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ditanggapi'));
    await tester.pumpAndSettle();

    expect(find.text('Tidak ada laporan SOS dengan status ini.'), findsOneWidget);
    expect(find.text('Belum ada laporan SOS.'), findsNothing);
  });

  testWidgets('status received/acknowledged/resolved tampil dengan label berbeda',
      (tester) async {
    final api = _api((_) async => _json({
          'data': [
            _report(1, name: 'A'),
            _report(2, status: 'acknowledged', name: 'B'),
            _report(3, status: 'resolved', name: 'C'),
          ],
        }));

    await tester.pumpWidget(MaterialApp(home: SosListPage(api: api)));
    await tester.pumpAndSettle();

    expect(find.textContaining('Diterima server'), findsOneWidget);
    expect(find.textContaining('Ditanggapi petugas'), findsOneWidget);
    expect(find.textContaining('· Selesai'), findsOneWidget);
    expect(find.byIcon(sosStatusIcon('received')), findsOneWidget);
    expect(find.byIcon(sosStatusIcon('acknowledged')), findsOneWidget);
    expect(find.byIcon(sosStatusIcon('resolved')), findsOneWidget);
  });
}
