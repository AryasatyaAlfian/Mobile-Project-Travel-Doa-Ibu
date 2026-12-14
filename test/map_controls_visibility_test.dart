import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/maps_page.dart';

/// Regresi untuk cacat kontrol peta (Sprint 3, temuan audit Figma).
///
/// Sebelum perbaikan, `MapsCanvasView` memakai `Positioned(top: 130)` untuk
/// kolom tombol layers/zoom-in/zoom-out/recenter. Di [MapsPage] header
/// (chip profil + kartu alamat + opsional kartu tracker) tingginya ±182 px
/// tanpa kartu tracker dan ±254 px dengannya, sehingga keempat tombol
/// berada DI DALAM area header. Karena header adalah child Stack berikutnya,
/// tombol tertutup dan tidak menerima hit test.
///
/// Test ini mengunci dua hal:
/// 1. keempat kontrol ada di tree,
/// 2. kotak hit-test masing-masing berada SELURUHNYA di bawah header
///    (top >= tinggi header), jadi tidak mungkin tertutup.
TravelApi _apiWithTracker({bool withAddress = true, bool withMembers = true}) {
  return TravelApi(
    ApiClient(
      baseUrl: 'http://test.local/api',
      httpClient: MockClient((request) async {
        if (request.url.path.contains('/me/tracker')) {
          final data = <String, dynamic>{
            'identity': {'name': 'Zara Anselma'},
            'group': {'id': 1, 'code': 'AGR8598'},
            'last_location': <String, dynamic>{
              'latitude': 21.4225,
              'longitude': 39.8262,
              'updated_at': '2026-12-01T00:00:00Z',
              if (withAddress) 'address': 'Ibrahim Al Khalil St, Ajyad, Makkah',
            },
          };
          if (withMembers) {
            data['members'] = [
              {
                'identity': {'name': 'Budi Santoso'},
                'last_location': {
                  'latitude': 21.4230,
                  'longitude': 39.8270,
                  'updated_at': '2026-12-01T00:00:00Z',
                },
              },
            ];
          }
          return http.Response(
            jsonEncode({'status': 'success', 'data': data}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.contains('/me/muthawwif')) {
          return http.Response(
            '{"data":{"id":2,"name":"Ust. Ahmad Fauzi","phone":"081234567890"}}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"status":"error"}', 404);
      }),
    ),
  );
}

void _setScreen(WidgetTester tester) {
  // Viewport desain Figma Sprint 3: 402 x 874.
  tester.view.physicalSize = const Size(402, 874);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

Future<void> _pump(WidgetTester tester, TravelApi api) async {
  await tester.pumpWidget(MaterialApp(home: MapsPage(api: api)));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 200));
  // Satu frame lagi agar postFrameCallback pengukur header sudah jalan.
  await tester.pump(const Duration(milliseconds: 100));
}

const _controlKeys = <String>[
  'map-control-layers',
  'map-control-zoom-in',
  'map-control-zoom-out',
  'map-control-recenter',
];

/// Kotak global untuk seluruh isi header.
Rect _headerRect(WidgetTester tester) {
  // Header adalah Column dengan key yang dipasang _MapsPageState.
  final finder = find.byKey(const Key('maps-header-column'));
  if (finder.evaluate().isEmpty) return Rect.zero;
  return tester.getRect(finder);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('keempat kontrol peta ada di tree', (tester) async {
    _setScreen(tester);
    await _pump(tester, _apiWithTracker());

    for (final k in _controlKeys) {
      expect(
        find.byKey(Key(k)),
        findsOneWidget,
        reason: 'kontrol peta "$k" harus ada',
      );
    }
  });

  testWidgets('kontrol peta tidak berada di dalam area header', (tester) async {
    _setScreen(tester);
    await _pump(tester, _apiWithTracker());

    final header = _headerRect(tester);
    expect(
      header,
      isNot(Rect.zero),
      reason: 'header harus terukur (key terpasang)',
    );

    for (final k in _controlKeys) {
      final f = find.byKey(Key(k));
      expect(f, findsOneWidget);
      final r = tester.getRect(f);
      expect(
        r.top,
        greaterThanOrEqualTo(header.bottom - 0.5),
        reason:
            'kontrol "$k" top=${r.top} harus >= bottom header=${header.bottom} '
            'agar tidak tertutup header',
      );
    }
  });

  testWidgets('kontrol peta tidak bertabrakan dengan tombol SOS', (
    tester,
  ) async {
    _setScreen(tester);
    await _pump(tester, _apiWithTracker());

    // Tombol SOS berada di container krem bawah. Cari label 'SOS'.
    final sos = find.text('SOS');
    expect(sos, findsWidgets);
    final sosRect = tester.getRect(sos.first);

    for (final k in _controlKeys) {
      final r = tester.getRect(find.byKey(Key(k)));
      expect(
        r.bottom,
        lessThanOrEqualTo(sosRect.top + 0.5),
        reason: 'kontrol "$k" tidak boleh menutupi area tombol SOS',
      );
    }
  });

  testWidgets('kontrol peta tetap terlihat saat kartu tracker muncul', (
    tester,
  ) async {
    _setScreen(tester);
    await _pump(tester, _apiWithTracker(withMembers: true, withAddress: true));

    final header = _headerRect(tester);
    for (final k in _controlKeys) {
      final r = tester.getRect(find.byKey(Key(k)));
      expect(
        r.top,
        greaterThanOrEqualTo(header.bottom - 0.5),
        reason: 'kontrol "$k" harus bergeser mengikuti header yang lebih tinggi',
      );
      // Dan masih di dalam layar.
      expect(r.bottom, lessThanOrEqualTo(874.0));
    }
  });

  // Regresi lapangan (10 Des 2026): pada perangkat fisik 360x640 dp
  // (Samsung SM-G610F) header ±320 dp + panel krem ±253 dp menyisakan pita
  // peta ±67 dp. Kolom 222 dp tidak muat, dan baris horizontal pun tertimpa
  // pil Check In. Widget harus menyediakan satu tombol kompak yang membuka
  // sheet overlay berisi keempat kontrol.
  testWidgets('layar kecil 360x640: kontrol peta terjangkau via tombol kompak', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await _pump(tester, _apiWithTracker());

    final header = _headerRect(tester);
    expect(header, isNot(Rect.zero), reason: 'header harus terukur');
    final panelTop = tester.getRect(find.text('SOS').first).top;

    final compact = find.byKey(const Key('map-controls-compact'));
    expect(compact, findsOneWidget, reason: 'tombol kompak harus ada');

    final rc = tester.getRect(compact);
    expect(
      rc.top,
      greaterThanOrEqualTo(header.bottom - 0.5),
      reason: 'tombol kompak top=${rc.top} tertutup header',
    );
    expect(
      rc.bottom,
      lessThanOrEqualTo(panelTop + 0.5),
      reason: 'tombol kompak bottom=${rc.bottom} tertutup panel bawah',
    );
    expect(rc.right, lessThanOrEqualTo(360.0));

    // Membuka sheet harus memunculkan keempat kontrol, semuanya di dalam layar.
    await tester.tap(compact);
    await tester.pumpAndSettle();

    for (final k in _controlKeys) {
      final f = find.byKey(Key(k));
      expect(f, findsOneWidget, reason: 'kontrol "$k" harus tersedia di sheet');
      final r = tester.getRect(f);
      expect(r.top, greaterThanOrEqualTo(0.0), reason: '"$k" keluar layar atas');
      expect(r.bottom, lessThanOrEqualTo(640.0), reason: '"$k" keluar layar bawah');
      expect(r.left, greaterThanOrEqualTo(0.0));
      expect(r.right, lessThanOrEqualTo(360.0));
    }
  });
}
