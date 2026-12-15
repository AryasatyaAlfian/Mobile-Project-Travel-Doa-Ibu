/// Kebijakan perubahan nama dari `GET /me/profile` (`data.name_change`).
///
/// Backend hanya mengizinkan perubahan nama sekali dalam 30 hari. Klien wajib
/// membaca `allowed` dan `available_at`; nilai selain `allowed == true`
/// diperlakukan terkunci agar UI tidak membuka formulir yang pasti ditolak.
class NameChangePolicy {
  const NameChangePolicy({required this.allowed, this.availableAt});

  final bool allowed;
  final DateTime? availableAt;

  static const NameChangePolicy locked = NameChangePolicy(allowed: false);

  factory NameChangePolicy.fromProfile(Map<String, dynamic> profile) {
    final raw = profile['name_change'];
    if (raw is! Map) return locked;

    final allowed = raw['allowed'] == true;
    final rawAt = raw['available_at'];
    DateTime? availableAt;
    if (rawAt is String && rawAt.trim().isNotEmpty) {
      availableAt = DateTime.tryParse(rawAt.trim());
    }
    return NameChangePolicy(allowed: allowed, availableAt: availableAt);
  }

  bool get isEditable => allowed;

  /// Pesan aman untuk pengguna saat nama terkunci; null bila boleh diubah.
  String? get lockedMessage {
    if (isEditable) return null;
    final at = availableAt;
    if (at != null) {
      return 'Nama lengkap hanya dapat diubah sekali dalam 30 hari. '
          'Anda dapat mengubahnya lagi mulai ${formatIndonesianDate(at)}.';
    }
    return 'Nama lengkap belum dapat diubah. Hubungi admin travel untuk koreksi data.';
  }

  static const List<String> _months = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  static String formatIndonesianDate(DateTime date) {
    final local = date.toLocal();
    return '${local.day} ${_months[local.month - 1]} ${local.year}';
  }
}
