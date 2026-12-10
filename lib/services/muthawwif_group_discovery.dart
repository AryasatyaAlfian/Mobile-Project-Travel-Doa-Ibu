import 'muthawwif_group_source.dart';

/// Hasil penemuan grup tracker muthawwif.
class GroupDiscoveryResult {
  const GroupDiscoveryResult({
    required this.groups,
    required this.historyFailed,
    required this.jemaahFailed,
    required this.assignedGroupIds,
    required this.monthsQueried,
    required this.fallbackIds,
  });

  /// Grup yang boleh ditampilkan, sudah dideduplikasi berdasarkan id.
  final List<Map<String, dynamic>> groups;

  /// Request `/departures` bulan berjalan gagal (bukan kosong).
  final bool historyFailed;

  /// Request `/jemaah` gagal; penemuan hanya bersandar pada riwayat.
  final bool jemaahFailed;

  /// Id grup yang benar-benar diberikan backend lewat daftar jemaah.
  final Set<int> assignedGroupIds;

  /// Bulan yang benar-benar diminta ke `/departures?month=...`.
  final List<String> monthsQueried;

  /// Id yang tidak ditemukan di riwayat mana pun dan dipakai langsung.
  final List<int> fallbackIds;

  bool get isEmpty => groups.isEmpty;
}

/// Bulan keberangkatan (format `YYYY-MM`) dari setiap jemaah bimbingan.
///
/// `/departures` tanpa parameter hanya mengembalikan bulan berjalan, sehingga
/// grup yang berangkat bulan lalu tidak pernah ditemukan. Daftar jemaah
/// membawa `departure_group.departure_date` yang menjadi sumber bulan aktual.
List<String> muthawwifAssignedMonths(List<Map<String, dynamic>> jemaah) {
  final months = <String>{};
  for (final j in jemaah) {
    final dg = (j['departure_group'] as Map?)?.cast<String, dynamic>();
    if (dg == null) continue;
    final raw = dg['departure_date'] as String?;
    if (raw != null && raw.length >= 7) months.add(raw.substring(0, 7));
  }
  final list = months.toList()..sort();
  return list;
}

/// Metadata grup yang benar-benar tersedia pada daftar jemaah (id, name,
/// departure_date). Dipakai saat fallback id supaya nama/tanggal tidak hilang
/// dan tidak dikarang.
Map<int, Map<String, dynamic>> muthawwifAssignedGroupMeta(
  List<Map<String, dynamic>> jemaah,
) {
  final meta = <int, Map<String, dynamic>>{};
  for (final j in jemaah) {
    final dg = (j['departure_group'] as Map?)?.cast<String, dynamic>();
    if (dg == null) continue;
    final gid = (dg['id'] as num?)?.toInt();
    if (gid == null || meta.containsKey(gid)) continue;
    meta[gid] = <String, dynamic>{
      'id': gid,
      if ((dg['name'] as String?)?.trim().isNotEmpty == true)
        'name': (dg['name'] as String).trim(),
      if ((dg['departure_date'] as String?)?.trim().isNotEmpty == true)
        'departure_date': (dg['departure_date'] as String).trim(),
    };
  }
  return meta;
}

/// Id grup keberangkatan yang ditugaskan ke muthawwif ini.
Set<int> muthawwifAssignedGroupIds(List<Map<String, dynamic>> jemaah) {
  final ids = <int>{};
  for (final j in jemaah) {
    final dg = (j['departure_group'] as Map?)?.cast<String, dynamic>();
    if (dg == null) continue;
    final gid = (dg['id'] as num?)?.toInt();
    if (gid != null) ids.add(gid);
  }
  return ids;
}

/// Menemukan grup keberangkatan yang boleh dibuka muthawwif.
///
/// Urutan:
/// 1. riwayat bulan berjalan (kontrak MBE-011),
/// 2. bulan keberangkatan aktual dari daftar jemaah bimbingan,
/// 3. fallback memakai id yang diberikan backend bila grup tetap tak muncul.
class GroupDiscovery {
  GroupDiscovery(this.source);

  final TrackerGroupSource source;

  Future<GroupDiscoveryResult> discover() async {
    final groups = <Map<String, dynamic>>[];
    final seen = <int>{};
    final monthsQueried = <String>[];
    var historyFailed = false;
    var jemaahFailed = false;

    void merge(List<Map<String, dynamic>> list) {
      for (final g in list) {
        final gid = (g['id'] as num?)?.toInt();
        if (gid == null || !seen.add(gid)) continue;
        groups.add(g);
      }
    }

    try {
      merge(await source.departuresForMonth(null));
    } catch (_) {
      historyFailed = true;
    }

    var assignedIds = <int>{};
    var assignedMonths = <String>[];
    var assignedMeta = <int, Map<String, dynamic>>{};
    try {
      final jemaah = await source.assignedJemaah();
      assignedIds = muthawwifAssignedGroupIds(jemaah);
      assignedMonths = muthawwifAssignedMonths(jemaah);
      assignedMeta = muthawwifAssignedGroupMeta(jemaah);
    } catch (_) {
      jemaahFailed = true;
    }

    for (final month in assignedMonths) {
      if (assignedIds.isNotEmpty && seen.containsAll(assignedIds)) break;
      monthsQueried.add(month);
      try {
        merge(await source.departuresForMonth(month));
      } catch (_) {
        // Bulan ini gagal; bulan lain atau fallback id masih bisa dipakai.
      }
    }

    final fallbackIds = <int>[];
    for (final gid in assignedIds) {
      if (seen.contains(gid)) continue;
      // Bawa metadata yang memang tersedia dari backend; jangan buang nama
      // dan tanggal lalu mengarang nilai lain di UI.
      groups.add(<String, dynamic>{
        'id': gid,
        if (assignedMeta[gid]?['name'] != null)
          'name': assignedMeta[gid]!['name'],
        if (assignedMeta[gid]?['departure_date'] != null)
          'departure_date': assignedMeta[gid]!['departure_date'],
      });
      seen.add(gid);
      fallbackIds.add(gid);
    }

    return GroupDiscoveryResult(
      groups: groups,
      historyFailed: historyFailed,
      jemaahFailed: jemaahFailed,
      assignedGroupIds: assignedIds,
      monthsQueried: monthsQueried,
      fallbackIds: fallbackIds,
    );
  }
}
