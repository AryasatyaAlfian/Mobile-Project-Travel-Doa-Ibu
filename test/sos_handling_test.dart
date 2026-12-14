import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/models/admin_tracking_models.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/sos/sos_pages.dart';

AdminSosAlert _alert({String status = 'received'}) => AdminSosAlert(
      id: 7,
      jemaahId: 3,
      jemaahName: 'Aminah',
      groupName: 'Rombongan A',
      muthawwifName: 'Ust. Fauzi',
      locationText: 'Lokasi terkirim',
      createdAt: DateTime.now().subtract(const Duration(minutes: 2)),
      status: status,
    );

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
  testWidgets('status received menjelaskan belum ditanggapi petugas', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SosHandlingActions(api: _api((_) async => _json({})), report: _alert())),
    ));
    expect(find.text('Tangani Laporan'), findsOneWidget);
    expect(find.text('Selesaikan Laporan'), findsNothing);
  });

  testWidgets('409 konflik tampil sebagai error, bukan sukses', (tester) async {
    final api = _api((_) async => _json({'message': 'Conflict'}, 409));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SosHandlingActions(api: api, report: _alert())),
    ));
    await tester.tap(find.text('Tangani Laporan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ya'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sudah diubah petugas lain'), findsOneWidget);
    expect(find.textContaining('ditandai ditanggapi'), findsNothing);
  });

  testWidgets('sukses mengirim action + expected_status yang benar', (tester) async {
    late Map<String, dynamic> sent;
    final api = _api((req) async {
      sent = jsonDecode(req.body) as Map<String, dynamic>;
      return _json({'data': {'id': 7, 'status': 'acknowledged'}});
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SosHandlingActions(api: api, report: _alert())),
    ));
    await tester.tap(find.text('Tangani Laporan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ya'));
    await tester.pumpAndSettle();
    expect(sent['action'], 'acknowledge');
    expect(sent['expected_status'], 'received');
    expect(find.textContaining('ditandai ditanggapi'), findsOneWidget);
  });

  testWidgets('resolve hanya untuk status acknowledged', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SosHandlingActions(
          api: _api((_) async => _json({})),
          report: _alert(status: 'acknowledged'),
        ),
      ),
    ));
    expect(find.text('Selesaikan Laporan'), findsOneWidget);
    expect(find.text('Tangani Laporan'), findsNothing);
  });

  testWidgets('resolved tidak menampilkan aksi', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SosHandlingActions(
          api: _api((_) async => _json({})),
          report: _alert(status: 'resolved'),
        ),
      ),
    ));
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('daftar SOS gagal memuat menampilkan retry, bukan daftar kosong', (tester) async {
    final api = _api((_) async => _json({'message': 'error'}, 500));
    await tester.pumpWidget(MaterialApp(home: SosListPage(api: api)));
    await tester.pumpAndSettle();
    expect(find.textContaining('gagal dimuat'), findsOneWidget);
    expect(find.text('Coba lagi'), findsOneWidget);
    expect(find.text('Belum ada laporan SOS.'), findsNothing);
  });
}
