import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/main.dart';
import 'package:mobile_project_doa_ibu/models/models.dart';
import 'package:mobile_project_doa_ibu/services/location_tracking_service.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/maps_page.dart';
import 'package:mobile_project_doa_ibu/ui/profile_page.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/floating_nav_metrics.dart';

class MemoryStorage implements AppStorage {
  final Map<String, String> _values = {};

  @override
  Future<void> init() async {}

  @override
  Future<void> flush() async {}

  @override
  String? get(String key) => _values[key];

  @override
  void set(String key, String value) => _values[key] = value;

  @override
  void remove(String key) => _values.remove(key);

  @override
  void clear() => _values.clear();
}

class _FakeApi extends TravelApi {
  _FakeApi()
      : super(ApiClient(
          httpClient: MockClient((_) async => http.Response('{}', 200)),
          baseUrl: 'http://test/api/v1',
        ));

  @override
  Future<TrackerResult> getTracker() async => TrackerResult.empty();

  @override
  Future<Muthawwif?> myMuthawwif() async => null;

  @override
  Future<Map<String, dynamic>> sendLocation({
    required double latitude,
    required double longitude,
    double? accuracyM,
    DateTime? recordedAt,
  }) async =>
      {'received_at': DateTime.now().toUtc().toIso8601String()};

  @override
  Future<Map<String, dynamic>> sendLocationStatus({
    required String state,
    DateTime? reportedAt,
  }) async =>
      {'state': state};

  @override
  Future<AppUser?> me() async => TravelApi.currentUser;

  @override
  Future<Map<String, dynamic>> getProfile() async => {};
}

Position _position(double latitude) => Position(
      longitude: 39.8262,
      latitude: latitude,
      timestamp: DateTime.now(),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );

Future<void> _settle() async {
  for (var i = 0; i < 12; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late AppStorage originalStorage;

  setUp(() {
    originalStorage = AppStorage.instance;
    AppStorage.instance = MemoryStorage();
    TravelApi.currentUser = null;
  });

  tearDown(() {
    TravelApi.currentUser = null;
    AppStorage.instance = originalStorage;
  });

  testWidgets('sesi dipulihkan dari token + profil tersimpan tanpa ke landing', (tester) async {
    AppStorage.instance.set('auth_token', 'token-dari-proses-sebelumnya');
    AppStorage.instance.set(
      'user_profile',
      jsonEncode(AppUser(
        id: 4,
        name: 'Nadia Putri',
        email: 'nadia@traveldoaibu.test',
        isAdmin: false,
        role: 'jemaah',
        roleLabel: 'Jemaah',
      ).toJson()),
    );

    final api = TravelApi(ApiClient(
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('/auth/me')) {
          return http.Response(
            jsonEncode({
              'data': {
                'id': 4,
                'name': 'Nadia Putri',
                'email': 'nadia@traveldoaibu.test',
                'role': 'jemaah',
              }
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.url.path.endsWith('/packages')) {
          return http.Response(
            jsonEncode({
              'data': [],
              'meta': {'current_page': 1, 'last_page': 1, 'total': 0},
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{}', 200, headers: {'content-type': 'application/json'});
      }),
      baseUrl: 'http://test/api/v1',
    ));

    expect(api.client.token, 'token-dari-proses-sebelumnya');
    expect(TravelApi.currentUser?.name, 'Nadia Putri');

    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MyApp(api: api));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('initial_landing_page')), findsNothing);
    expect(find.text('Hi, Nadia Putri'), findsOneWidget);
  });

  test('token dan profil ditulis ke storage persisten saat login', () async {
    final storage = MemoryStorage();
    AppStorage.instance = storage;
    final api = TravelApi(ApiClient(
      httpClient: MockClient((request) async => http.Response(
            jsonEncode({
              'token': 'token-baru',
              'user': {
                'id': 3,
                'name': 'Zara Anselma',
                'email': 'zara@traveldoaibu.test',
                'role': 'jemaah',
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          )),
      baseUrl: 'http://test/api/v1',
    ));

    await api.login('zara@traveldoaibu.test', 'rahasia');

    expect(storage.get('auth_token'), 'token-baru');
    expect(storage.get('user_profile'), contains('Zara Anselma'));
  });

  test('stream GPS dibuka ulang setelah layanan dimatikan lalu dinyalakan', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final serviceStatus = StreamController<ServiceStatus>.broadcast();
    final positionControllers = <StreamController<Position>>[];
    final reported = <String>[];
    var serviceEnabled = true;

    final service = LocationTrackingService.forTest(
      serviceEnabled: () async => serviceEnabled,
      permissionAccess: ({required bool request}) async => LocationPermissionState.allowed,
      serviceStatusStream: () => serviceStatus.stream,
      positionStream: (_) {
        final controller = StreamController<Position>.broadcast();
        positionControllers.add(controller);
        return controller.stream;
      },
      reportStatus: (state) async => reported.add(state),
      retryBaseDelay: const Duration(milliseconds: 5),
    );
    addTearDown(() async {
      await service.stop();
      await serviceStatus.close();
      for (final controller in positionControllers) {
        await controller.close();
      }
    });

    await service.start(_FakeApi());
    await _settle();
    expect(positionControllers, hasLength(1));
    expect(service.state.value, LocationTrackingState.acquiring);

    positionControllers.last.add(_position(21.42));
    await _settle();
    expect(service.state.value, LocationTrackingState.running);

    serviceEnabled = false;
    serviceStatus.add(ServiceStatus.disabled);
    await _settle();
    expect(service.state.value, LocationTrackingState.gpsDisabled);
    expect(service.isRunning, isFalse);
    expect(reported, contains('gps_disabled'));

    serviceEnabled = true;
    serviceStatus.add(ServiceStatus.enabled);
    await _settle();
    expect(positionControllers, hasLength(2));
    expect(service.state.value, LocationTrackingState.acquiring);

    positionControllers.last.add(_position(21.43));
    await _settle();
    expect(service.state.value, LocationTrackingState.running);
    expect(service.lastPosition.value?.latitude, 21.43);
  });

  test('error stream GPS tidak permanen: retry membuka stream baru', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final serviceStatus = StreamController<ServiceStatus>.broadcast();
    final positionControllers = <StreamController<Position>>[];
    final reported = <String>[];

    final service = LocationTrackingService.forTest(
      serviceEnabled: () async => true,
      permissionAccess: ({required bool request}) async => LocationPermissionState.allowed,
      serviceStatusStream: () => serviceStatus.stream,
      positionStream: (_) {
        final controller = StreamController<Position>.broadcast();
        positionControllers.add(controller);
        return controller.stream;
      },
      reportStatus: (state) async => reported.add(state),
      retryBaseDelay: const Duration(milliseconds: 5),
    );
    addTearDown(() async {
      await service.stop();
      await serviceStatus.close();
      for (final controller in positionControllers) {
        await controller.close();
      }
    });

    await service.start(_FakeApi());
    await _settle();
    expect(positionControllers, hasLength(1));

    positionControllers.last.addError(StateError('gps hilang'));
    await _settle();

    expect(service.state.value, LocationTrackingState.failed);
    expect(reported, contains('acquisition_failed'));
    expect(positionControllers.length, 1);

    await Future<void>.delayed(const Duration(milliseconds: 40));
    await _settle();
    expect(positionControllers.length, greaterThanOrEqualTo(2));
  });

  testWidgets('padding bawah Profil mengikuti viewPadding + tinggi nav', (tester) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(
          size: Size(402, 874),
          padding: EdgeInsets.only(top: 24, bottom: 34),
          viewPadding: EdgeInsets.only(top: 24, bottom: 34),
        ),
        child: ProfilePage(
          api: _FakeApi(),
          onLogout: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Ruang nav (tinggi + margin + inset + gutter) direservasi di luar scroll
    // view; di dalam scroll view tersisa gutter + tail padding agar subtitle
    // kartu terakhir dapat berhenti penuh di atas nav (D-2a).
    final safeArea = tester.widget<Padding>(
      find.byKey(const Key('profile-nav-safe-area')),
    );
    expect(
      (safeArea.padding as EdgeInsets).bottom,
      kFloatingNavHeight + kFloatingNavMargin + 34 + kFloatingNavGutter,
    );
    final scroll = tester.widget<SingleChildScrollView>(
      find.byKey(const Key('profile-scroll-view')),
    );
    expect(
      scroll.padding,
      const EdgeInsets.only(
        bottom: kFloatingNavGutter + kFloatingNavTailPadding,
      ),
    );
  });

  test('label Nadia membedakan tanpa grup dan grup tanpa muthawwif', () {
    expect(
      assignmentLabelFor(
        status: TrackerStatus.ok,
        groupId: 'Rombongan A',
        muthawwifName: '',
      ),
      'Rombongan A · belum ada muthawwif',
    );
    expect(
      assignmentLabelFor(
        status: TrackerStatus.empty,
        groupId: '',
        muthawwifName: '',
      ),
      'Belum ada grup',
    );
    expect(
      assignmentLabelFor(
        status: TrackerStatus.ok,
        groupId: 'Rombongan A',
        muthawwifName: 'Ust. Felix',
      ),
      'Rombongan A',
    );
  });
}
