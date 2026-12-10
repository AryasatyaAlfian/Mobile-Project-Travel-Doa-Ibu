import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_project_doa_ibu/models/admin_tracking_models.dart';

/// Regresi audit kandidat 4a093f8:
/// anggota dengan koordinat tetapi TANPA jarak pembanding tidak boleh "Aman",
/// dan posisi lama tidak boleh tampil sebagai keadaan terkini.
AdminTrackingMember _member({
  double? lat,
  double? lon,
  double? distance,
  DateTime? updatedAt,
  bool sos = false,
}) =>
    AdminTrackingMember(
      id: 1,
      name: 'Zara',
      latitude: lat,
      longitude: lon,
      locationText: 'Makkah',
      updatedAt: updatedAt,
      hasActiveSos: sos,
      distanceToMuthawwifMeters: distance,
    );

void main() {
  final now = DateTime(2026, 12, 11, 1, 0);

  group('Radius tri-state', () {
    test('jarak tidak diketahui TIDAK dihitung aman', () {
      final m = _member(
        lat: -6.9,
        lon: 107.6,
        distance: null,
        updatedAt: now.subtract(const Duration(seconds: 5)),
      );
      expect(m.radiusStatus, RadiusStatus.unknown);
      expect(m.isSafeNowAt(now), isFalse);
      expect(m.statusBadgeAt(now).contains('Aman'), isFalse);
      expect(m.statusBadgeAt(now), 'Radius belum pasti');
    });

    test('koordinat tidak ada juga tidak aman', () {
      final m = _member(distance: 10, updatedAt: now);
      expect(m.radiusStatus, RadiusStatus.unknown);
      expect(m.isSafeNowAt(now), isFalse);
    });

    test('dalam radius + segar = aman', () {
      final m = _member(
        lat: -6.9,
        lon: 107.6,
        distance: 120,
        updatedAt: now.subtract(const Duration(seconds: 10)),
      );
      expect(m.radiusStatus, RadiusStatus.inRadius);
      expect(m.isSafeNowAt(now), isTrue);
      expect(m.statusBadgeAt(now), 'Aman');
    });

    test('dalam radius tetapi posisi lama bukan keadaan terkini', () {
      final m = _member(
        lat: -6.9,
        lon: 107.6,
        distance: 120,
        updatedAt: now.subtract(const Duration(days: 2)),
      );
      expect(m.isSafeNowAt(now), isFalse);
      expect(m.statusBadgeAt(now).contains('Lokasi terakhir'), isTrue);
      expect(m.statusBadgeAt(now).contains('Aman'), isFalse);
    });

    test('luar radius segar tetap bukan aman', () {
      final m = _member(
        lat: -6.9,
        lon: 107.6,
        distance: 2400,
        updatedAt: now,
      );
      expect(m.radiusStatus, RadiusStatus.outOfRadius);
      expect(m.isSafeNowAt(now), isFalse);
      expect(m.statusBadgeAt(now).startsWith('Di luar'), isTrue);
    });

    test('SOS menang atas status radius', () {
      final m = _member(
        lat: -6.9,
        lon: 107.6,
        distance: 100,
        updatedAt: now,
        sos: true,
      );
      expect(m.isSafeNowAt(now), isFalse);
      expect(m.statusBadgeAt(now), 'SOS');
    });
  });

  group('Tidak ada identitas contek', () {
    test('sumber peta muthawwif tidak memuat nama/paket/kota karangan', () {
      final src = File('lib/ui/muthawwif/muthawwif_maps_page.dart')
          .readAsStringSync();
      expect(src.contains('Ust. Felix Siauw'), isFalse);
      expect(src.contains('Umrah Plus Turki'), isFalse);
      expect(src.contains("city: 'Makkah'"), isFalse);
      expect(src.contains('?? 10'), isFalse);
    });
  });
}
