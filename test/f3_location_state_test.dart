import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_project_doa_ibu/services/location_tracking_service.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/tracker_freshness.dart';

/// F-3 (audit 4a093f8): status server yang lama tidak boleh mengalahkan
/// observasi lokal yang lebih baru pada perangkat sendiri.
void main() {
  final now = DateTime(2026, 12, 11, 2, 0);

  test('server gps_disabled lama + device acquiring -> bukan "GPS nonaktif"', () {
    final issue = locationIssueLabel(
      serverState: 'gps_disabled',
      serverStateAt: now.subtract(const Duration(minutes: 30)),
      deviceState: LocationTrackingState.acquiring,
      forSelf: true,
      now: now,
    );
    expect(issue, isNull);
  });

  test('server tanpa timestamp tidak menimpa observasi lokal', () {
    final issue = locationIssueLabel(
      serverState: 'gps_disabled',
      serverStateAt: null,
      deviceState: LocationTrackingState.acquiring,
      forSelf: true,
      now: now,
    );
    expect(issue, isNull);
  });

  test('GPS benar-benar mati -> "GPS nonaktif"', () {
    expect(
      locationIssueLabel(
        deviceState: LocationTrackingState.gpsDisabled,
        forSelf: true,
        now: now,
      ),
      'GPS nonaktif',
    );
  });

  test('izin dicabut -> "Izin lokasi ditolak"', () {
    expect(
      locationIssueLabel(
        deviceState: LocationTrackingState.permissionDenied,
        forSelf: true,
        now: now,
      ),
      'Izin lokasi ditolak',
    );
  });

  test('GPS pulih tanpa fix (acquiring) tidak dilaporkan sebagai gangguan', () {
    expect(
      locationIssueLabel(
        serverState: 'gps_disabled',
        serverStateAt: now,
        deviceState: LocationTrackingState.acquiring,
        forSelf: true,
        now: now,
      ),
      isNull,
    );
  });

  test('fix ada tapi pengiriman gagal (server segar) -> terlihat', () {
    expect(
      locationIssueLabel(
        serverState: 'send_failed',
        serverStateAt: now.subtract(const Duration(seconds: 20)),
        deviceState: LocationTrackingState.running,
        forSelf: true,
        now: now,
      ),
      'Lokasi belum terkirim ke server',
    );
  });

  test('status server segar tetap dipakai bila lokal tidak spesifik', () {
    expect(
      locationIssueLabel(
        serverState: 'gps_disabled',
        serverStateAt: now.subtract(const Duration(seconds: 30)),
        deviceState: LocationTrackingState.idle,
        forSelf: true,
        now: now,
      ),
      'GPS nonaktif',
    );
  });

  test('anggota lain memakai status server apa adanya', () {
    expect(
      locationIssueLabel(serverState: 'gps_disabled'),
      'GPS nonaktif',
    );
    expect(locationIssueLabel(serverState: 'available'), isNull);
  });
}
