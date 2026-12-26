import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/services/location_tracking_service.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/maps_page.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/maps_canvas_view.dart';

/// Perbaikan delay lokasi di peta (komentar QA): marker memakai posisi terbaru,
/// Fused Location, interval cepat saat peta tampil, posisi cepat, lokasi perkiraan.

class _RecordingApi extends TravelApi {
  final sent = <Map<String, double>>[];

  @override
  Future<Map<String, dynamic>> sendLocation({
    required double latitude,
    required double longitude,
    double? accuracyM,
    DateTime? recordedAt,
  }) async {
    sent.add({'lat': latitude, 'lng': longitude});
    return {'received_at': DateTime.now().toIso8601String()};
  }

  @override
  Future<Map<String, dynamic>> sendLocationStatus({required String state, DateTime? reportedAt}) async => {};
}

Position _position(double lat, double lng, {DateTime? at}) => Position(
      latitude: lat,
      longitude: lng,
      timestamp: at ?? DateTime.now(),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );

Future<void> _settle() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(const Duration(milliseconds: 5));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocationTrackingService', () {
    late StreamController<ServiceStatus> serviceStatus;
    late List<LocationSettings> settings;
    late List<StreamController<Position>> streams;

    LocationTrackingService build({
      Future<Position?> Function()? lastKnown,
      Future<Position?> Function()? current,
      Future<LocationAccuracyStatus> Function()? accuracy,
    }) {
      serviceStatus = StreamController<ServiceStatus>.broadcast();
      settings = [];
      streams = [];
      final service = LocationTrackingService.forTest(
        serviceEnabled: () async => true,
        permissionAccess: ({required bool request}) async => LocationPermissionState.allowed,
        serviceStatusStream: () => serviceStatus.stream,
        positionStream: (s) {
          settings.add(s);
          final c = StreamController<Position>.broadcast();
          streams.add(c);
          return c.stream;
        },
        reportStatus: (_) async {},
        lastKnownPosition: lastKnown,
        currentPosition: current,
        accuracyStatus: accuracy,
      );
      addTearDown(() async {
        await service.stop();
        await serviceStatus.close();
        for (final c in streams) {
          await c.close();
        }
      });
      return service;
    }

    test('memakai Fused Location (bukan GPS murni) dan interval cepat hanya saat peta tampil', () async {
      final service = build();
      await service.start(_RecordingApi(), userInitiated: true);
      await _settle();

      final first = settings.single as AndroidSettings;
      expect(first.forceLocationManager, isFalse, reason: 'GPS murni membuat fix pertama sangat lambat');
      expect(first.intervalDuration, LocationTrackingService.normalInterval);
      expect(first.distanceFilter, 0, reason: 'tetap berkala walau jemaah diam');

      streams.last.add(_position(-6.9175, 107.6191));
      await _settle();
      expect(service.state.value, LocationTrackingState.running);

      service.setHighFrequency(true);
      await _settle();
      expect((settings.last as AndroidSettings).intervalDuration, const Duration(seconds: 5));

      // Memanggil ulang dengan nilai sama tidak membuka stream baru.
      service.setHighFrequency(true);
      await _settle();
      final count = settings.length;

      service.setHighFrequency(false);
      await _settle();
      expect(settings.length, count + 1);
      expect((settings.last as AndroidSettings).intervalDuration, LocationTrackingService.normalInterval);
      expect(service.state.value, LocationTrackingState.running,
          reason: 'ganti interval tidak boleh membuat status kembali "mencari lokasi"');
    });

    test('posisi cepat: posisi terakhir tampil seketika (tidak dikirim), posisi saat ini dikirim', () async {
      final api = _RecordingApi();
      final old = _position(-6.91, 107.61, at: DateTime.now().subtract(const Duration(minutes: 3)));
      final service = build(
        lastKnown: () async => old,
        current: () async => _position(-6.9175, 107.6191),
      );
      await service.start(api, userInitiated: true);
      await _settle();
      await _settle();

      expect(service.lastFix.value?.latitude, -6.9175);
      expect(api.sent, hasLength(1));
      expect(api.sent.single['lat'], -6.9175, reason: 'posisi lama dari cache tidak dikirim sebagai lokasi terkini');
      expect(service.state.value, LocationTrackingState.running);
    });

    test('izin "Lokasi perkiraan" terdeteksi', () async {
      final service = build(accuracy: () async => LocationAccuracyStatus.reduced);
      await service.start(_RecordingApi(), userInitiated: true);
      await _settle();
      expect(service.approximateOnly.value, isTrue);
    });
  });

  group('MapsPage marker', () {
    TravelApi apiWithServerLocation(String updatedAt) => TravelApi(ApiClient(
          baseUrl: 'http://test.local/api',
          httpClient: MockClient((request) async {
            if (request.url.path.contains('/me/tracker')) {
              return http.Response(
                jsonEncode({
                  'data': {
                    'identity': {'name': 'Zara Anselma'},
                    'last_location': {'latitude': 21.4225, 'longitude': 39.8262, 'updated_at': updatedAt},
                  },
                }),
                200,
                headers: {'content-type': 'application/json'},
              );
            }
            return http.Response('{"data":null}', 200, headers: {'content-type': 'application/json'});
          }),
        ));

    tearDown(() {
      LocationTrackingService.instance.lastPosition.value = null;
      LocationTrackingService.instance.state.value = LocationTrackingState.idle;
    });

    Future<MapsCanvasView> pump(WidgetTester tester, TravelApi api) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: MapsPage(api: api)));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));
      return tester.widget<MapsCanvasView>(find.byType(MapsCanvasView));
    }

    testWidgets('GPS perangkat yang lebih baru langsung menggerakkan titik "Anda"', (tester) async {
      final api = apiWithServerLocation('2026-12-01T00:00:00Z');
      var canvas = await pump(tester, api);
      expect(canvas.userLat, 21.4225, reason: 'sebelum ada GPS: lokasi terakhir dari server');

      LocationTrackingService.instance.lastPosition.value = _position(-6.9175, 107.6191);
      await tester.pump();
      canvas = tester.widget<MapsCanvasView>(find.byType(MapsCanvasView));
      expect(canvas.userLat, -6.9175);
      expect(canvas.userLng, 107.6191);
    });

    testWidgets('server lebih baru dari cache GPS: tetap memakai server', (tester) async {
      final api = apiWithServerLocation(DateTime.now().toUtc().toIso8601String());
      await pump(tester, api);
      LocationTrackingService.instance.lastPosition.value =
          _position(-6.9, 107.6, at: DateTime.now().subtract(const Duration(hours: 2)));
      await tester.pump();
      expect(tester.widget<MapsCanvasView>(find.byType(MapsCanvasView)).userLat, 21.4225);
    });

    testWidgets('izin ditolak: tidak ada titik lama yang ditampilkan sebagai posisi saat ini (A-41)', (tester) async {
      final api = apiWithServerLocation('2026-12-01T00:00:00Z');
      await pump(tester, api);
      LocationTrackingService.instance.state.value = LocationTrackingState.permissionDenied;
      await tester.pump();
      final canvas = tester.widget<MapsCanvasView>(find.byType(MapsCanvasView));
      expect(canvas.userLat, isNull);
      expect(canvas.userLng, isNull);
    });
  });
}
