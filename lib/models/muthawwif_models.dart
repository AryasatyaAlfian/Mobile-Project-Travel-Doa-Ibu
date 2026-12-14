/// Model representasi data untuk Modul Muthawwif (Detail Rombongan, Anggota, & Jadwal Kegiatan).
class MuthawwifGroupInfo {
  const MuthawwifGroupInfo({
    required this.id,
    required this.name,
    required this.code,
    required this.departureDate,
    required this.returnDate,
    required this.durationDays,
    required this.airline,
    required this.hotelMakkah,
    required this.hotelMadinah,
    required this.muthawwifName,
    this.muthawwifPhone,
    this.muthawwifWhatsapp,
    required this.membersCount,
    this.safeCount = 0,
    this.outOfRadiusCount = 0,
    this.sosActiveCount = 0,
  });

  final int id;
  final String name;
  final String code;
  final String departureDate;
  final String returnDate;
  final int durationDays;
  final String airline;
  final String hotelMakkah;
  final String hotelMadinah;

  /// Null bila grup belum punya muthawwif di backend. UI wajib menampilkan
  /// "Belum ada muthawwif" — jangan pernah mengarang nama orang.
  final String? muthawwifName;
  final String? muthawwifPhone;
  final String? muthawwifWhatsapp;
  final int membersCount;
  final int safeCount;
  final int outOfRadiusCount;
  final int sosActiveCount;

  /// Nama muthawwif yang aman ditampilkan (tanpa fallback fiktif).
  String get muthawwifDisplayName {
    final value = muthawwifName?.trim() ?? '';
    return value.isEmpty ? 'Belum ada muthawwif' : value;
  }

  bool get hasMuthawwif => (muthawwifName?.trim() ?? '').isNotEmpty;

  /// Inisial muthawwif; "—" bila grup belum punya muthawwif.
  String get muthawwifInitials {
    final name = muthawwifName?.replaceAll('Ust.', '').trim() ?? '';
    if (name.isEmpty) return '—';
    final parts = name.split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }


  factory MuthawwifGroupInfo.fromBackend({
    required Map<String, dynamic> groupData,
    String? fallbackMuthawwifName,
    String? fallbackMuthawwifPhone,
  }) {
    // Tidak ada nilai karangan: field yang tidak dikirim backend dibiarkan
    // sebagai label netral ("Belum ditentukan"), bukan tanggal/hotel fiktif.
    String textOr(String key, String fallback) {
      final value = (groupData[key] as String?)?.trim() ?? '';
      return value.isEmpty ? fallback : value;
    }

    final rawName = (groupData['name'] as String?)?.trim() ?? '';
    final name = rawName.isEmpty ? 'Grup tanpa nama' : rawName;
    final code = textOr('code', '-');
    final muthawwif = groupData['muthawwif'] as Map<String, dynamic>?;
    final muthName = (muthawwif?['name'] as String?)?.trim();
    final muthPhone = (muthawwif?['phone'] as String?)?.trim();
    final count = groupData['members_count'] as int? ??
        (groupData['members'] as List?)?.length ??
        0;

    return MuthawwifGroupInfo(
      id: groupData['id'] as int? ?? 0,
      name: name,
      code: code,
      departureDate: textOr('departure_date', 'Belum ditentukan'),
      returnDate: textOr('return_date', 'Belum ditentukan'),
      durationDays: groupData['duration_days'] as int? ?? 0,
      airline: textOr('airline', 'Belum ditentukan'),
      hotelMakkah: textOr('hotel_makkah', 'Belum ditentukan'),
      hotelMadinah: textOr('hotel_madinah', 'Belum ditentukan'),
      muthawwifName: (muthName == null || muthName.isEmpty)
          ? ((fallbackMuthawwifName?.trim().isEmpty ?? true)
              ? null
              : fallbackMuthawwifName!.trim())
          : muthName,
      muthawwifPhone: (muthPhone == null || muthPhone.isEmpty)
          ? fallbackMuthawwifPhone
          : muthPhone,
      muthawwifWhatsapp: groupData['whatsapp_group_url'] as String?,
      membersCount: count,
      // Hitungan aman/luar radius hanya boleh berasal dari data tracker;
      // model ini tidak mengarang 22/2 seperti preset demo.
      safeCount: 0,
      outOfRadiusCount: 0,
      sosActiveCount: 0,
    );
  }
}

/// Anggota rombongan yang dibimbing oleh muthawwif.
class MuthawwifMemberInfo {
  const MuthawwifMemberInfo({
    required this.id,
    required this.name,
    this.roleLabel = 'Anggota',
    this.isLeader = false,
    this.phone,
    this.roomMakkah,
    this.roomMadinah,
    this.avatarUrl,
    this.locationText,
    this.lastSeenMinutes,
    this.distanceMeters,
    this.isOutOfRadius = false,
    this.isSosActive = false,
    this.latitude,
    this.longitude,
  });

  final int id;
  final String name;
  final String roleLabel;
  final bool isLeader;
  final String? phone;
  final String? roomMakkah;
  final String? roomMadinah;
  final String? avatarUrl;
  final String? locationText;
  final int? lastSeenMinutes;
  final double? distanceMeters;
  final bool isOutOfRadius;
  final bool isSosActive;
  final double? latitude;
  final double? longitude;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return parts.first.isNotEmpty ? parts.first[0].toUpperCase() : 'J';
  }

  factory MuthawwifMemberInfo.fromBackendJson(Map<String, dynamic> json) {
    final lastLoc = json['last_location'] as Map<String, dynamic>?;
    final id = json['id'] as int? ?? 0;
    final name = (json['name'] as String?) ?? 'Jemaah';
    final isLeader = json['is_leader'] == true;

    return MuthawwifMemberInfo(
      id: id,
      name: name,
      roleLabel: isLeader ? 'Ketua Rombongan' : 'Anggota',
      isLeader: isLeader,
      // Nomor paspor & tanggal lahir sengaja tidak dibaca: field itu bukan
      // kewenangan role muthawwif (lihat catatan backend di FIX_NOTES).
      phone: json['phone'] as String?,
      roomMakkah: json['room_makkah'] as String?,
      roomMadinah: json['room_madinah'] as String?,
      latitude: _asDouble(lastLoc?['latitude']),
      longitude: _asDouble(lastLoc?['longitude']),
    );
  }

  static double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

}

/// Item checklist kegiatan jadwal harian muthawwif.
class ItineraryChecklistItem {
  ItineraryChecklistItem({
    required this.time,
    required this.title,
    this.isCompleted = false,
  });

  final String time;
  final String title;
  bool isCompleted;
}

/// Satu hari perjalanan manasik / ibadah.
class ItineraryDayItem {
  ItineraryDayItem({
    required this.dayNumber,
    required this.dayName,
    required this.dateLabel,
    required this.title,
    required this.activities,
  });

  final int dayNumber;
  final String dayName;
  final String dateLabel;
  final String title;
  final List<ItineraryChecklistItem> activities;

  int get completedCount => activities.where((a) => a.isCompleted).length;
  int get totalCount => activities.length;
  bool get isAllCompleted => totalCount > 0 && completedCount == totalCount;
  double get progress => totalCount > 0 ? (completedCount / totalCount) : 0.0;

  static List<ItineraryDayItem> defaultPreset() {
    return [
      ItineraryDayItem(
        dayNumber: 1,
        dayName: 'Sen',
        dateLabel: '12 Jan',
        title: 'Keberangkatan ke Jeddah',
        activities: [
          ItineraryChecklistItem(time: '08.00', title: 'Kumpul di Bandara Soekarno Hatta', isCompleted: true),
          ItineraryChecklistItem(time: '11.30', title: 'Penerbangan GA-980 ke Jeddah', isCompleted: true),
          ItineraryChecklistItem(time: '18.00', title: 'Mendarat di Bandara King Abdul Aziz', isCompleted: true),
          ItineraryChecklistItem(time: '20.00', title: 'Perjalanan Bus ke Hotel Makkah', isCompleted: true),
        ],
      ),
      ItineraryDayItem(
        dayNumber: 2,
        dayName: 'Sel',
        dateLabel: '13 Jan',
        title: 'Tiba di Makkah & Check-in Hotel',
        activities: [
          ItineraryChecklistItem(time: '06.00', title: 'Sarapan Pagi Bersama di Restoran Hotel', isCompleted: true),
          ItineraryChecklistItem(time: '09.00', title: 'Pembagian Kunci Kamar & Istirahat', isCompleted: true),
          ItineraryChecklistItem(time: '16.00', title: 'Briefing Persiapan Thawaf & Sa\'i', isCompleted: true),
        ],
      ),
      ItineraryDayItem(
        dayNumber: 3,
        dayName: 'Rab',
        dateLabel: '14 Jan',
        title: 'Umrah Pertama',
        activities: [
          ItineraryChecklistItem(time: '03.30', title: 'Shalat Tahajud (Mandiri)', isCompleted: true),
          ItineraryChecklistItem(time: '04.30', title: 'Persiapan & Sarapan', isCompleted: true),
          ItineraryChecklistItem(time: '06.00', title: 'Briefing Umrah', isCompleted: true),
          ItineraryChecklistItem(time: '07.00', title: 'Berangkat ke Masjidil Haram', isCompleted: false),
          ItineraryChecklistItem(time: '07.30', title: 'Pelaksanaan Umrah', isCompleted: false),
          ItineraryChecklistItem(time: '10.30', title: 'Istirahat & Kegiatan Bebas', isCompleted: false),
        ],
      ),
      ItineraryDayItem(
        dayNumber: 4,
        dayName: 'Kam',
        dateLabel: '15 Jan',
        title: 'Kajian & Ziarah Sekitar Makkah',
        activities: [
          ItineraryChecklistItem(time: '07.00', title: 'Ziarah Jabal Tsur & Jabal Rahmah', isCompleted: false),
          ItineraryChecklistItem(time: '13.30', title: 'Kajian Manasik Pasca Umrah', isCompleted: false),
          ItineraryChecklistItem(time: '16.00', title: 'Ibadah Shalat Ashar & Maghrib di Haram', isCompleted: false),
        ],
      ),
      ItineraryDayItem(
        dayNumber: 5,
        dayName: 'Jum',
        dateLabel: '16 Jan',
        title: 'Shalat Jumat di Masjidil Haram',
        activities: [
          ItineraryChecklistItem(time: '09.30', title: 'Berangkat Awal ke Masjidil Haram', isCompleted: false),
          ItineraryChecklistItem(time: '12.30', title: 'Pelaksanaan Shalat Jumat Berjamaah', isCompleted: false),
          ItineraryChecklistItem(time: '15.30', title: 'Kumpul di Lobby Hotel', isCompleted: false),
        ],
      ),
    ];
  }
}

