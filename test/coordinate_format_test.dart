import 'package:flutter_test/flutter_test.dart';

import 'package:mobile_project_doa_ibu/core/coordinates.dart';

void main() {
  group('GeoCoordinate.format — payload tracker', () {
    test('21.4225 / 39.8262 tampil sebagai 21.4225 N, 39.8262 E', () {
      expect(
        formatCoordinate(21.4225, 39.8262),
        equals('21.4225 N, 39.8262 E'),
      );
      expect(
        const GeoCoordinate(21.4225, 39.8262).label,
        equals('21.4225 N, 39.8262 E'),
      );
    });

    test('nilai negatif memakai hemisphere S/W, bukan N/E', () {
      expect(
        formatCoordinate(-6.2088, -106.8456),
        equals('6.2088 S, 106.8456 W'),
      );
      expect(
        formatCoordinate(-33.8688, 151.2093),
        equals('33.8688 S, 151.2093 E'),
      );
      expect(
        formatCoordinate(40.7128, -74.0060),
        equals('40.7128 N, 74.0060 W'),
      );
    });

    test('null / field tidak lengkap → Belum diketahui', () {
      expect(formatCoordinate(null, 39.8262), equals('Belum diketahui'));
      expect(formatCoordinate(21.4225, null), equals('Belum diketahui'));
      expect(formatCoordinate(null, null), equals('Belum diketahui'));
      expect(formatCoordinate('', '39.8262'), equals('Belum diketahui'));
    });

    test('nilai di luar rentang geografis tidak pernah ditampilkan', () {
      expect(formatCoordinate(91.0, 39.8262), equals('Belum diketahui'));
      expect(formatCoordinate(-91.0, 39.8262), equals('Belum diketahui'));
      expect(formatCoordinate(21.4225, 181.0), equals('Belum diketahui'));
      expect(formatCoordinate(double.nan, 39.8262), equals('Belum diketahui'));
      expect(
        formatCoordinate(double.infinity, 39.8262),
        equals('Belum diketahui'),
      );
    });

    test('menerima angka berbentuk string dari JSON', () {
      expect(
        formatCoordinate('21.4225', '39.8262'),
        equals('21.4225 N, 39.8262 E'),
      );
    });

    test('fromJson membaca pasangan latitude/longitude', () {
      final coordinate = GeoCoordinate.fromJson(const {
        'latitude': 21.4224983,
        'longitude': 39.8262,
      });
      expect(coordinate, isNotNull);
      expect(coordinate!.label, equals('21.4225 N, 39.8262 E'));

      expect(GeoCoordinate.fromJson(null), isNull);
      expect(
        GeoCoordinate.fromJson(const {'latitude': null, 'longitude': 39.8262}),
        isNull,
      );
    });
  });
}
