import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_project_doa_ibu/ui/muthawwif/muthawwif_maps_page.dart';

/// Regresi lapangan 10 Des 2026.
///
/// `/departures` tanpa parameter hanya mengembalikan keberangkatan bulan
/// berjalan. Grup uji (Rombongan A) berangkat 2026-11-07, sehingga daftar
/// selalu kosong dan muthawwif melihat "Belum ada grup bimbingan yang
/// ditugaskan" padahal ia membimbing 2 jemaah. Fallback lama mengulang bulan
/// yang sama, jadi tidak pernah menemukan grup.
///
/// Perbaikan: bulan dan id grup diambil dari daftar jemaah bimbingan
/// (`departure_group.departure_date` + `departure_group.id`).
Map<String, dynamic> _jemaah({
  int id = 3,
  int? groupId,
  String? departureDate,
}) =>
    {
      'id': id,
      'identity': {'id': id, 'name': 'Jemaah $id'},
      if (groupId != null)
        'departure_group': {
          'id': groupId,
          if (departureDate != null) 'departure_date': departureDate,
        },
    };

void main() {
  group('muthawwifAssignedMonths', () {
    test('mengambil bulan dari departure_date, bukan bulan berjalan', () {
      final months = muthawwifAssignedMonths([
        _jemaah(id: 3, groupId: 1, departureDate: '2026-11-07'),
        _jemaah(id: 4, groupId: 1, departureDate: '2026-11-07'),
      ]);
      expect(months, ['2026-11']);
    });

    test('beberapa grup di bulan berbeda dikembalikan terurut', () {
      final months = muthawwifAssignedMonths([
        _jemaah(id: 3, groupId: 2, departureDate: '2026-12-20'),
        _jemaah(id: 4, groupId: 1, departureDate: '2026-11-07'),
      ]);
      expect(months, ['2026-11', '2026-12']);
    });

    test('jemaah tanpa departure_group atau tanggal tidak valid diabaikan', () {
      final months = muthawwifAssignedMonths([
        _jemaah(id: 3),
        _jemaah(id: 4, groupId: 1),
        _jemaah(id: 5, groupId: 1, departureDate: '2026'),
      ]);
      expect(months, isEmpty);
    });
  });

  group('muthawwifAssignedGroupIds', () {
    test('id grup unik dari banyak jemaah', () {
      final ids = muthawwifAssignedGroupIds([
        _jemaah(id: 3, groupId: 1, departureDate: '2026-11-07'),
        _jemaah(id: 4, groupId: 1, departureDate: '2026-11-07'),
        _jemaah(id: 5, groupId: 2, departureDate: '2026-12-20'),
      ]);
      expect(ids, {1, 2});
    });

    test('jemaah tanpa grup tidak menghasilkan id', () {
      final ids = muthawwifAssignedGroupIds([_jemaah(id: 3)]);
      expect(ids, isEmpty);
    });
  });
}
