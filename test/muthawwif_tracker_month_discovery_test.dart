import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_project_doa_ibu/services/muthawwif_group_discovery.dart';
import 'package:mobile_project_doa_ibu/services/muthawwif_group_source.dart';

/// Regresi lapangan 10 Des 2026.
///
/// `/departures` tanpa parameter hanya mengembalikan keberangkatan bulan
/// berjalan. Grup uji (Rombongan A) berangkat 2026-11-07, sehingga daftar
/// selalu kosong dan muthawwif melihat "Belum ada grup bimbingan yang
/// ditugaskan" padahal ia membimbing 2 jemaah. Fallback lama mengulang bulan
/// yang sama, jadi tidak pernah menemukan grup.
class _FakeSource implements TrackerGroupSource {
  _FakeSource({
    this.history = const [],
    this.jemaah = const [],
    this.byMonth = const {},
    this.historyError,
    this.jemaahError,
    this.monthErrors = const {},
  });

  final List<Map<String, dynamic>> history;
  final List<Map<String, dynamic>> jemaah;
  final Map<String, List<Map<String, dynamic>>> byMonth;
  final Object? historyError;
  final Object? jemaahError;
  final Map<String, Object> monthErrors;

  final List<String?> monthCalls = [];
  int jemaahCalls = 0;

  @override
  Future<List<Map<String, dynamic>>> departuresForMonth(String? month) async {
    monthCalls.add(month);
    if (month == null && historyError != null) throw historyError!;
    if (month != null && monthErrors.containsKey(month)) {
      throw monthErrors[month]!;
    }
    return month == null ? history : (byMonth[month] ?? const []);
  }

  @override
  Future<List<Map<String, dynamic>>> assignedJemaah() async {
    jemaahCalls++;
    if (jemaahError != null) throw jemaahError!;
    return jemaah;
  }
}

Map<String, dynamic> _jemaah({
  int id = 3,
  int? groupId,
  String? departureDate,
}) {
  final row = <String, dynamic>{
    'id': id,
    'identity': {'id': id, 'name': 'Jemaah $id'},
  };
  if (groupId != null) {
    final group = <String, dynamic>{'id': groupId};
    if (departureDate != null) group['departure_date'] = departureDate;
    row['departure_group'] = group;
  }
  return row;
}

Map<String, dynamic> _group(int id, {String? name}) {
  final row = <String, dynamic>{
    'id': id,
    'departure_date': '2026-11-07',
  };
  if (name != null) row['name'] = name;
  return row;
}

void main() {
  group('muthawwifAssignedMonths', () {
    test('mengambil bulan dari departure_date, bukan bulan berjalan', () {
      expect(
        muthawwifAssignedMonths([
          _jemaah(id: 3, groupId: 1, departureDate: '2026-11-07'),
          _jemaah(id: 4, groupId: 1, departureDate: '2026-11-07'),
        ]),
        ['2026-11'],
      );
    });

    test('beberapa grup di bulan berbeda dikembalikan terurut', () {
      expect(
        muthawwifAssignedMonths([
          _jemaah(id: 3, groupId: 2, departureDate: '2026-12-20'),
          _jemaah(id: 4, groupId: 1, departureDate: '2026-11-07'),
        ]),
        ['2026-11', '2026-12'],
      );
    });

    test('jemaah tanpa grup atau tanggal tidak valid diabaikan', () {
      expect(
        muthawwifAssignedMonths([
          _jemaah(id: 3),
          _jemaah(id: 4, groupId: 1),
          _jemaah(id: 5, groupId: 1, departureDate: '2026'),
        ]),
        isEmpty,
      );
    });
  });

  group('muthawwifAssignedGroupIds', () {
    test('id grup unik dari banyak jemaah', () {
      expect(
        muthawwifAssignedGroupIds([
          _jemaah(id: 3, groupId: 1, departureDate: '2026-11-07'),
          _jemaah(id: 4, groupId: 1, departureDate: '2026-11-07'),
          _jemaah(id: 5, groupId: 2, departureDate: '2026-12-20'),
        ]),
        {1, 2},
      );
    });

    test('jemaah tanpa grup tidak menghasilkan id', () {
      expect(muthawwifAssignedGroupIds([_jemaah(id: 3)]), isEmpty);
    });
  });

  group('GroupDiscovery — kasus Felix', () {
    test('bulan berjalan Desember, grup berangkat November', () async {
      final source = _FakeSource(
        history: const [], // Desember kosong
        jemaah: [
          _jemaah(id: 3, groupId: 1, departureDate: '2026-11-07'),
          _jemaah(id: 4, groupId: 1, departureDate: '2026-11-07'),
        ],
        byMonth: {
          '2026-11': [_group(1, name: 'Rombongan A')],
        },
      );

      final result = await GroupDiscovery(source).discover();

      // Request pertama tanpa month (riwayat bulan berjalan), lalu 2026-11.
      expect(source.monthCalls, [null, '2026-11']);
      expect(result.monthsQueried, ['2026-11']);
      expect(result.groups.map((g) => g['id']), [1]);
      expect(result.groups.single['name'], 'Rombongan A');
      expect(result.assignedGroupIds, {1});
      expect(result.fallbackIds, isEmpty);
      expect(result.historyFailed, isFalse);
      expect(result.jemaahFailed, isFalse);
    });

    test('grup ketemu di riwayat bulan berjalan tidak memicu request bulan lain',
        () async {
      final source = _FakeSource(
        history: [_group(1, name: 'Rombongan A')],
        jemaah: [_jemaah(id: 3, groupId: 1, departureDate: '2026-12-05')],
        byMonth: {
          '2026-12': [_group(1, name: 'Rombongan A')],
        },
      );

      final result = await GroupDiscovery(source).discover();

      expect(source.monthCalls, [null]);
      expect(result.monthsQueried, isEmpty);
      expect(result.groups.map((g) => g['id']), [1]);
    });
  });

  group('GroupDiscovery — beberapa grup dan bulan', () {
    test('dua grup satu bulan dideduplikasi berdasarkan id', () async {
      final source = _FakeSource(
        jemaah: [
          _jemaah(id: 3, groupId: 1, departureDate: '2026-11-07'),
          _jemaah(id: 4, groupId: 2, departureDate: '2026-11-14'),
          _jemaah(id: 5, groupId: 1, departureDate: '2026-11-07'),
        ],
        byMonth: {
          '2026-11': [_group(1), _group(2), _group(1)],
        },
      );

      final result = await GroupDiscovery(source).discover();

      expect(result.groups.map((g) => g['id']), [1, 2]);
      expect(source.monthCalls, [null, '2026-11']);
    });

    test('beberapa bulan: satu request per bulan', () async {
      final source = _FakeSource(
        jemaah: [
          _jemaah(id: 3, groupId: 1, departureDate: '2026-11-07'),
          _jemaah(id: 4, groupId: 2, departureDate: '2026-12-20'),
        ],
        byMonth: {
          '2026-11': [_group(1)],
          '2026-12': [_group(2)],
        },
      );

      final result = await GroupDiscovery(source).discover();

      expect(source.monthCalls, [null, '2026-11', '2026-12']);
      expect(result.groups.map((g) => g['id']), [1, 2]);
    });

    test('grup yang hanya muncul di halaman berikutnya tetap terpakai', () async {
      // Sumber sudah menggabungkan seluruh halaman /jemaah; grup di posisi
      // terakhir tidak boleh terlewat.
      final source = _FakeSource(
        jemaah: [
          _jemaah(id: 3, groupId: 1, departureDate: '2026-11-07'),
          _jemaah(id: 4, groupId: 1, departureDate: '2026-11-07'),
          _jemaah(id: 9, groupId: 7, departureDate: '2026-11-21'),
        ],
        byMonth: {
          '2026-11': [_group(1), _group(7)],
        },
      );

      final result = await GroupDiscovery(source).discover();

      expect(result.groups.map((g) => g['id']), [1, 7]);
      expect(result.assignedGroupIds, {1, 7});
    });
  });

  group('GroupDiscovery — kegagalan dan hasil parsial', () {
    test('kosong yang sah: tidak ada grup, bukan kegagalan', () async {
      final source = _FakeSource(history: const [], jemaah: const []);
      final result = await GroupDiscovery(source).discover();

      expect(result.isEmpty, isTrue);
      expect(result.historyFailed, isFalse);
      expect(result.jemaahFailed, isFalse);
      expect(result.monthsQueried, isEmpty);
    });

    test('riwayat 500: ditandai gagal, grup tetap ditemukan dari bulan',
        () async {
      final source = _FakeSource(
        historyError: Exception('500'),
        jemaah: [_jemaah(id: 3, groupId: 1, departureDate: '2026-11-07')],
        byMonth: {
          '2026-11': [_group(1)],
        },
      );

      final result = await GroupDiscovery(source).discover();

      expect(result.historyFailed, isTrue);
      expect(result.groups.map((g) => g['id']), [1]);
    });

    test('jemaah 403: riwayat tetap dipakai dan tidak ada fallback', () async {
      final source = _FakeSource(
        history: [_group(5)],
        jemaahError: Exception('403'),
      );

      final result = await GroupDiscovery(source).discover();

      expect(result.jemaahFailed, isTrue);
      expect(result.groups.map((g) => g['id']), [5]);
      expect(result.fallbackIds, isEmpty);
      expect(result.assignedGroupIds, isEmpty);
    });

    test('timeout pada satu bulan tidak membatalkan bulan lain', () async {
      final source = _FakeSource(
        jemaah: [
          _jemaah(id: 3, groupId: 1, departureDate: '2026-11-07'),
          _jemaah(id: 4, groupId: 2, departureDate: '2026-12-20'),
        ],
        byMonth: {
          '2026-11': [_group(1)],
          '2026-12': [_group(2)],
        },
        monthErrors: {'2026-11': Exception('timeout')},
      );

      final result = await GroupDiscovery(source).discover();

      expect(source.monthCalls, [null, '2026-11', '2026-12']);
      // Grup 2 datang dari riwayat bulan 2026-12; grup 1 tetap ditambahkan
      // lewat fallback id backend karena request bulannya timeout.
      expect(result.groups.map((g) => g['id']), [2, 1]);
      expect(result.fallbackIds, [1]);
    });

    test('fallback memakai id dari backend saat grup tak ada di riwayat',
        () async {
      final source = _FakeSource(
        jemaah: [_jemaah(id: 3, groupId: 9, departureDate: '2026-11-07')],
        byMonth: const {},
      );

      final result = await GroupDiscovery(source).discover();

      expect(result.groups.map((g) => g['id']), [9]);
      expect(result.fallbackIds, [9]);
    });

    test('gagal total (riwayat + jemaah): kosong dengan dua penanda gagal',
        () async {
      final source = _FakeSource(
        historyError: Exception('500'),
        jemaahError: Exception('401'),
      );

      final result = await GroupDiscovery(source).discover();

      expect(result.isEmpty, isTrue);
      expect(result.historyFailed, isTrue);
      expect(result.jemaahFailed, isTrue);
    });
  });

  group('GroupDiscovery — metadata fallback (audit 4a093f8)', () {
    test('metadata grup dari /jemaah dibawa, bukan dibuang', () async {
      final source = _FakeSource(
        jemaah: [
          {
            'id': 3,
            'departure_group': {
              'id': 1,
              'name': 'Rombongan A',
              'departure_date': '2026-11-07',
            },
          },
        ],
        byMonth: const {}, // /departures tidak menemukan grup -> fallback
      );

      final result = await GroupDiscovery(source).discover();

      expect(result.fallbackIds, [1]);
      expect(result.groups.single['name'], 'Rombongan A');
      expect(result.groups.single['departure_date'], '2026-11-07');
      // Tidak ada paket/kota/anggota karangan.
      expect(result.groups.single.containsKey('package'), isFalse);
      expect(result.groups.single.containsKey('members'), isFalse);
      expect(result.groups.single.containsKey('city'), isFalse);
    });

    test('metadata yang tidak tersedia tidak dikarang', () async {
      final source = _FakeSource(
        jemaah: [
          {
            'id': 3,
            'departure_group': {'id': 9},
          },
        ],
        byMonth: const {},
      );
      final result = await GroupDiscovery(source).discover();
      expect(result.groups.single.keys.toList(), ['id']);
    });
  });

  group('GroupDiscovery — riwayat kosong + jemaah gagal', () {
    test('history 200 kosong + jemaah 403 menandai jemaahFailed', () async {
      final source = _FakeSource(
        history: const [],
        jemaahError: Exception('403'),
      );
      final result = await GroupDiscovery(source).discover();

      expect(result.historyFailed, isFalse); // 200 kosong bukan gagal
      expect(result.jemaahFailed, isTrue);
      expect(result.isEmpty, isTrue);
    });

    test('kegagalan hanya di halaman berikutnya tetap terdeteksi', () async {
      // Sumber melempar saat menggabungkan halaman kedua.
      final source = _FakeSource(
        history: const [],
        jemaahError: Exception('500 pada halaman 2'),
      );
      final result = await GroupDiscovery(source).discover();
      expect(result.jemaahFailed, isTrue);
      expect(result.isEmpty, isTrue);
    });

    test('jemaah timeout: tidak ada fallback id, tidak ada grup', () async {
      final source = _FakeSource(
        history: const [],
        jemaahError: Exception('timeout'),
      );
      final result = await GroupDiscovery(source).discover();
      expect(result.fallbackIds, isEmpty);
      expect(result.isEmpty, isTrue);
    });
  });
}
