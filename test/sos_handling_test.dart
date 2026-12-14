import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/models/admin_tracking_models.dart';
import 'package:mobile_project_doa_ibu/services/sos_intent.dart';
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
    expect(find.textContaining('Status laporan diperbarui server: Ditanggapi petugas'), findsOneWidget);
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

  testWidgets('daftar SOS 403 menampilkan pesan akses, bukan daftar kosong', (tester) async {
    final api = _api((_) async => _json({'message': 'Forbidden'}, 403));
    await tester.pumpWidget(MaterialApp(home: SosListPage(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Anda tidak punya akses ke laporan SOS ini.'), findsOneWidget);
    expect(find.text('Belum ada laporan SOS.'), findsNothing);
  });

  testWidgets('menangani laporan tanpa hak (403) tidak tampil sebagai sukses', (tester) async {
    final api = _api((_) async => _json({'message': 'Forbidden'}, 403));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SosHandlingActions(api: api, report: _alert())),
    ));
    await tester.tap(find.text('Tangani Laporan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ya'));
    await tester.pumpAndSettle();
    expect(find.text('Anda tidak berhak mengubah laporan ini.'), findsOneWidget);
    expect(find.textContaining('ditandai ditanggapi'), findsNothing);
  });

  testWidgets('409 memicu onConflict agar pemanggil memuat ulang data', (tester) async {
    var conflicts = 0;
    final api = _api((_) async => _json({'message': 'Conflict'}, 409));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SosHandlingActions(
          api: api,
          report: _alert(),
          onConflict: () => conflicts++,
        ),
      ),
    ));
    await tester.tap(find.text('Tangani Laporan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ya'));
    await tester.pumpAndSettle();
    expect(conflicts, 1);
    expect(find.textContaining('sudah diubah petugas lain'), findsOneWidget);
  });

  test('label status received, acknowledged, resolved berbeda dan jelas', () {
    expect(sosStatusLabel('received'), 'Diterima server');
    expect(sosStatusLabel('acknowledged'), 'Ditanggapi petugas');
    expect(sosStatusLabel('resolved'), 'Selesai');
    expect(sosStatusExplanation('received'), contains('belum tentu'));
    expect(sosStatusExplanation('acknowledged'), contains('sudah menanggapi'));
    expect(sosStatusExplanation('resolved'), contains('diselesaikan'));
    expect(sosStatusIcon('received'), isNot(sosStatusIcon('acknowledged')));
    expect(sosStatusIcon('acknowledged'), isNot(sosStatusIcon('resolved')));
    expect(sosStatusColor('received'), isNot(sosStatusColor('acknowledged')));
  });

  group('konfirmasi resume SOS', () {
    SosIntent pending() => SosIntent(
          key: 'sos-confirm-key',
          payload: const {
            'location': {'latitude': -6.2, 'longitude': 106.8},
          },
          userId: 3,
          createdAt: DateTime.utc(2026, 12, 14, 12, 0),
        );

    testWidgets('Abaikan mengembalikan false (tidak mengirim)', (tester) async {
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await confirmResumeSos(
                  context,
                  pending(),
                  now: DateTime.utc(2026, 12, 14, 12, 5),
                );
              },
              child: const Text('Buka'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      expect(find.text('SOS belum terkonfirmasi terkirim'), findsOneWidget);
      expect(find.textContaining('TIDAK dikirim otomatis'), findsOneWidget);
      expect(find.textContaining('5 menit lalu'), findsOneWidget);
      await tester.tap(find.text('Abaikan'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });

    testWidgets('Kirim ulang SOS mengembalikan true secara eksplisit',
        (tester) async {
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await confirmResumeSos(
                  context,
                  pending(),
                  now: DateTime.utc(2026, 12, 14, 12, 5),
                );
              },
              child: const Text('Buka'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kirim ulang SOS'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('payload tanpa lokasi menjelaskan alasannya', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SosResumeConfirmationSheet(
            intent: SosIntent(
              key: 'sos-confirm-key-2',
              payload: const {
                'location_unavailable_reason': 'gps_disabled',
              },
              userId: 3,
              createdAt: DateTime.utc(2026, 12, 14, 12, 0),
            ),
            now: DateTime.utc(2026, 12, 14, 12, 2),
          ),
        ),
      ));
      expect(
        find.textContaining('Lokasi tidak tersedia saat SOS dibuat (gps_disabled)'),
        findsOneWidget,
      );
    });
  });
}
