import 'travel_api.dart';

/// Sumber data minimal yang dibutuhkan untuk menemukan grup tracker.
///
/// Dipisah dari [TravelApi] agar penemuan grup bisa diuji tanpa HTTP dan
/// tanpa membangun seluruh client.
abstract class TrackerGroupSource {
  /// `/departures` dengan `month` null = bulan berjalan.
  Future<List<Map<String, dynamic>>> departuresForMonth(String? month);

  /// Jemaah bimbingan muthawwif (`/jemaah`).
  Future<List<Map<String, dynamic>>> assignedJemaah();
}

/// Implementasi produksi di atas [TravelApi].
class TravelApiGroupSource implements TrackerGroupSource {
  TravelApiGroupSource(this.api);

  final TravelApi api;

  @override
  Future<List<Map<String, dynamic>>> departuresForMonth(String? month) =>
      api.getDeparturesStrict(month: month);

  @override
  Future<List<Map<String, dynamic>>> assignedJemaah() =>
      api.getMuthawwifJemaahStrict();
}
