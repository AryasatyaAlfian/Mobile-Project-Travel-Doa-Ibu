/// Format koordinat GPS untuk ditampilkan ke pengguna.
///
/// Aturan:
/// * Nilai selalu berasal dari sumber data (payload tracker), tidak pernah
///   diisi nilai contoh/default.
/// * Hemisphere diturunkan dari tanda nilai, bukan hardcode "N"/"E".
/// * Nilai yang hilang atau di luar rentang geografis ditampilkan sebagai
///   [unknownCoordinateLabel] — bukan 0,0 atau titik contoh.
class GeoCoordinate {
  const GeoCoordinate(this.latitude, this.longitude);

  final double latitude;
  final double longitude;

  static const String unknownLabel = 'Belum diketahui';

  /// Membaca pasangan latitude/longitude dari payload JSON.
  ///
  /// Menerima num maupun string numerik. Mengembalikan `null` bila salah
  /// satu nilai tidak ada, bukan angka, bukan finite, atau di luar rentang.
  static GeoCoordinate? tryParse(Object? latitude, Object? longitude) {
    final lat = _toDouble(latitude);
    final lon = _toDouble(longitude);
    if (lat == null || lon == null) return null;
    if (!lat.isFinite || !lon.isFinite) return null;
    if (lat < -90 || lat > 90) return null;
    if (lon < -180 || lon > 180) return null;
    return GeoCoordinate(lat, lon);
  }

  /// Membaca `latitude`/`longitude` dari map `last_location`.
  static GeoCoordinate? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    return tryParse(json['latitude'], json['longitude']);
  }

  static double? _toDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return null;
      return double.tryParse(trimmed);
    }
    return null;
  }

  /// Label desimal empat angka di belakang koma, mis. `21.4225 N, 39.8262 E`.
  String get label {
    final latHemisphere = latitude >= 0 ? 'N' : 'S';
    final lonHemisphere = longitude >= 0 ? 'E' : 'W';
    return '${latitude.abs().toStringAsFixed(4)} $latHemisphere, '
        '${longitude.abs().toStringAsFixed(4)} $lonHemisphere';
  }

  @override
  String toString() => label;
}

/// Format cepat untuk widget: selalu mengembalikan teks, tidak pernah melempar.
String formatCoordinate(Object? latitude, Object? longitude) {
  return GeoCoordinate.tryParse(latitude, longitude)?.label ??
      GeoCoordinate.unknownLabel;
}
