import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart' hide ServiceStatus;

import 'travel_api.dart';

enum LocationTrackingState {
  idle,
  permissionDenied,
  gpsDisabled,
  acquiring,
  running,
  failed,
}

/// Mengelola izin, pembacaan GPS, dan pengiriman lokasi berkala.
///
/// Stream memakai foreground notification Android; saat aplikasi di background
/// proses tetap hidup dan interval pengiriman dijaga sekitar 20 detik.
///
/// Pemulihan: status layanan GPS selalu didengarkan. Saat GPS dimatikan,
/// subscription posisi dibuang (bukan dibiarkan mati diam-diam); saat GPS
/// dinyalakan lagi atau izin berubah, stream dibuka ulang. Error stream tidak
/// lagi menjadi `acquisition_failed` permanen — ada retry berjenjang, dan
/// aplikasi yang kembali ke foreground memaksa akuisisi ulang bila perlu.
class LocationTrackingService with WidgetsBindingObserver {
  LocationTrackingService._()
      : _serviceEnabledCheck = _defaultServiceEnabledCheck,
        _ensurePermissions = _defaultEnsurePermissions,
        _serviceStatusStreamFactory = _defaultServiceStatusStream,
        _positionStreamFactory = _defaultPositionStream,
        _reportStatus = null,
        retryBaseDelay = const Duration(seconds: 5);

  /// Konstruktor untuk unit test: seluruh akses platform di-inject.
  @visibleForTesting
  LocationTrackingService.forTest({
    required Future<bool> Function() serviceEnabled,
    required Future<bool> Function() ensurePermissions,
    required Stream<ServiceStatus> Function() serviceStatusStream,
    required Stream<Position> Function(LocationSettings settings) positionStream,
    required Future<void> Function(String state) reportStatus,
    this.retryBaseDelay = const Duration(milliseconds: 10),
  })  : _serviceEnabledCheck = serviceEnabled,
        _ensurePermissions = ensurePermissions,
        _serviceStatusStreamFactory = serviceStatusStream,
        _positionStreamFactory = positionStream,
        _reportStatus = reportStatus;

  static final LocationTrackingService instance = LocationTrackingService._();

  final ValueNotifier<LocationTrackingState> state =
      ValueNotifier<LocationTrackingState>(LocationTrackingState.idle);
  final ValueNotifier<DateTime?> lastSentAt = ValueNotifier<DateTime?>(null);
  final ValueNotifier<Position?> lastPosition = ValueNotifier<Position?>(null);
  final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);
  final ValueNotifier<Position?> lastFix = ValueNotifier<Position?>(null);
  final ValueNotifier<DateTime?> lastServerAt = ValueNotifier<DateTime?>(null);

  final Future<bool> Function() _serviceEnabledCheck;
  final Future<bool> Function() _ensurePermissions;
  final Stream<ServiceStatus> Function() _serviceStatusStreamFactory;
  final Stream<Position> Function(LocationSettings settings) _positionStreamFactory;
  final Future<void> Function(String state)? _reportStatus;

  final Duration retryBaseDelay;

  StreamSubscription<Position>? _subscription;
  StreamSubscription<ServiceStatus>? _serviceSubscription;
  Timer? _retryTimer;
  TravelApi? _api;
  bool _started = false;
  bool _starting = false;
  bool _pendingAcquire = false;
  int _generation = 0;
  int _retryAttempt = 0;
  DateTime? _lastAttempt;
  bool _observingLifecycle = false;

  bool get isRunning => _subscription != null;

  Future<bool> requestPermissions() async {
    final service = await Permission.location.serviceStatus;
    if (!service.isEnabled) {
      state.value = LocationTrackingState.gpsDisabled;
      return false;
    }
    var status = await Permission.location.status;
    if (!status.isGranted) status = await Permission.location.request();
    if (!status.isGranted) {
      state.value = LocationTrackingState.permissionDenied;
      return false;
    }
    // Android 10+ memisahkan izin background; jangan paksa bila ditolak.
    if (await Permission.locationAlways.isDenied) {
      await Permission.locationAlways.request();
    }
    if (await Permission.notification.isDenied) {
      await Permission.notification.request();
    }
    return true;
  }

  Future<void> start(TravelApi api) async {
    _api = api;
    _started = true;
    _ensureServiceStatusListener();
    _ensureLifecycleObserver();
    await _acquire();
  }

  void _ensureServiceStatusListener() {
    if (_serviceSubscription != null) return;
    _serviceSubscription = _serviceStatusStreamFactory().listen(
      _onServiceStatus,
      onError: (Object error) {
        // Status layanan bukan alur kritis; stream posisi tetap dicoba.
        lastError.value = error.toString();
      },
      cancelOnError: false,
    );
  }

  void _ensureLifecycleObserver() {
    if (_observingLifecycle) return;
    WidgetsBinding.instance.addObserver(this);
    _observingLifecycle = true;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_started || state != AppLifecycleState.resumed) return;
    // Kembali dari pengaturan izin/GPS: paksa stream baru bila belum ada fix
    // segar. Ini juga memulihkan stream yang dibekukan OS saat background.
    final fix = lastFix.value?.timestamp;
    final fresh = fix != null && DateTime.now().difference(fix) < const Duration(seconds: 60);
    if (isRunning && fresh) return;
    _requestAcquire(immediate: true);
  }

  Future<void> _acquire() async {
    if (!_started) return;
    if (_starting) {
      _pendingAcquire = true;
      return;
    }
    _starting = true;
    final generation = ++_generation;
    try {
      if (!await _serviceEnabledCheck()) {
        if (!_started || generation != _generation) return;
        state.value = LocationTrackingState.gpsDisabled;
        _lastAttempt = null;
        await _emitStatus('gps_disabled');
        return;
      }
      if (!await _ensurePermissions()) {
        if (!_started || generation != _generation) return;
        state.value = LocationTrackingState.permissionDenied;
        _lastAttempt = null;
        await _emitStatus('permission_denied');
        return;
      }
      if (!_started || generation != _generation) return;

      await _cancelPositionStream();
      if (!_started || generation != _generation) return;

      state.value = LocationTrackingState.acquiring;
      _subscription = _positionStreamFactory(
        AndroidSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          forceLocationManager: true,
          distanceFilter: 0,
          intervalDuration: const Duration(seconds: 20),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Doa Ibu — lokasi aktif',
            notificationText: 'Lokasi dikirim berkala untuk keselamatan jemaah.',
            notificationChannelName: 'Pelacakan Lokasi',
            enableWakeLock: true,
            setOngoing: true,
          ),
        ),
      ).listen(_onPosition, onError: _onStreamError, cancelOnError: false);
    } catch (e) {
      if (!_started || generation != _generation) return;
      lastError.value = e.toString();
      state.value = LocationTrackingState.failed;
      await _emitStatus('acquisition_failed');
      _scheduleRetry();
    } finally {
      _starting = false;
      if (_pendingAcquire) {
        _pendingAcquire = false;
        if (_started) unawaited(_acquire());
      }
    }
  }

  void _onServiceStatus(ServiceStatus status) {
    if (status == ServiceStatus.disabled) {
      _generation++;
      state.value = LocationTrackingState.gpsDisabled;
      _lastAttempt = null;
      _retryTimer?.cancel();
      _retryTimer = null;
      unawaited(_cancelPositionStream());
      unawaited(_emitStatus('gps_disabled'));
      return;
    }
    if (!_started) return;
    // Saat start awal, stream status sering langsung mengirim "enabled".
    // Jangan buka stream kedua bila akuisisi sedang berjalan atau sudah ada.
    if (_starting || isRunning) return;
    // GPS/permission kembali aktif: reset backoff lalu buka stream baru.
    _retryAttempt = 0;
    _lastAttempt = null;
    _requestAcquire(immediate: true);
  }

  void _requestAcquire({required bool immediate}) {
    _retryTimer?.cancel();
    _retryTimer = null;
    if (immediate) {
      if (_starting) {
        _pendingAcquire = true;
      } else {
        unawaited(_acquire());
      }
      return;
    }
    _scheduleRetry();
  }

  void _scheduleRetry() {
    if (!_started || _retryTimer?.isActive == true) return;
    _retryAttempt = math.min<int>(_retryAttempt + 1, 6);
    final baseMs = math.max<int>(1, retryBaseDelay.inMilliseconds);
    final delayMs = math.min<int>(30000, baseMs * (1 << (_retryAttempt - 1)));
    _retryTimer = Timer(Duration(milliseconds: delayMs), () {
      _retryTimer = null;
      if (_started) unawaited(_acquire());
    });
  }

  Future<void> _onPosition(Position position) async {
    _retryAttempt = 0;
    _retryTimer?.cancel();
    _retryTimer = null;
    lastPosition.value = position;
    lastFix.value = position;
    if (state.value != LocationTrackingState.running) {
      state.value = LocationTrackingState.running;
    }
    final now = DateTime.now();
    if (_lastAttempt != null && now.difference(_lastAttempt!) < const Duration(seconds: 15)) {
      return;
    }
    _lastAttempt = now;
    try {
      final response = await _api?.sendLocation(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyM: position.accuracy,
        recordedAt: position.timestamp,
      );
      if (response == null || response.isEmpty) {
        throw StateError('Server tidak mengonfirmasi penerimaan lokasi.');
      }
      lastSentAt.value = DateTime.now();
      final ack = response['received_at'] ?? response['updated_at'] ?? response['recorded_at'];
      if (ack is String) {
        final parsed = DateTime.tryParse(ack)?.toLocal();
        if (parsed != null) lastServerAt.value = parsed;
      }
      lastError.value = null;
    } catch (e) {
      lastError.value = e.toString();
    }
  }

  Future<void> _onStreamError(Object error) async {
    lastError.value = error.toString();
    state.value = LocationTrackingState.failed;
    _lastAttempt = null;
    await _cancelPositionStream();
    await _emitStatus('acquisition_failed');
    _scheduleRetry();
  }

  Future<void> _emitStatus(String stateName) async {
    final report = _reportStatus;
    if (report != null) {
      await report(stateName);
      return;
    }
    try {
      await _api?.sendLocationStatus(state: stateName);
    } catch (_) {}
  }

  Future<void> _cancelPositionStream() async {
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
  }

  Future<void> stop() async {
    _started = false;
    _generation++;
    _retryTimer?.cancel();
    _retryTimer = null;
    _pendingAcquire = false;
    await _subscription?.cancel();
    await _serviceSubscription?.cancel();
    _subscription = null;
    _serviceSubscription = null;
    if (_observingLifecycle) {
      WidgetsBinding.instance.removeObserver(this);
      _observingLifecycle = false;
    }
    state.value = LocationTrackingState.idle;
  }
}

Future<bool> _defaultServiceEnabledCheck() => Geolocator.isLocationServiceEnabled();

Future<bool> _defaultEnsurePermissions() =>
    LocationTrackingService.instance.requestPermissions();

Stream<ServiceStatus> _defaultServiceStatusStream() => Geolocator.getServiceStatusStream();

Stream<Position> _defaultPositionStream(LocationSettings settings) =>
    Geolocator.getPositionStream(locationSettings: settings);
