/// Normalisasi label grup agar prefiks "Rombongan" tidak berulang
/// (mis. data backend sudah bernama "Rombongan A").
///
/// Label mentah dari backend bisa berupa nama grup ("Rombongan A") atau kode
/// ("AGR-12"). Fungsi ini menambah prefiks hanya bila belum ada, sehingga UI
/// tidak pernah menampilkan "Rombongan Rombongan A".
String groupDisplayLabel(String? raw) {
  final label = raw?.trim() ?? '';
  if (label.isEmpty) return 'Rombongan';
  final lower = label.toLowerCase();
  const prefixes = ['rombongan', 'grup', 'group', 'kloter'];
  for (final prefix in prefixes) {
    if (lower == prefix || lower.startsWith('$prefix ')) return label;
  }
  return 'Rombongan $label';
}
