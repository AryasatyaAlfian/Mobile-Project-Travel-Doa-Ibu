import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mobile_project_doa_ibu/models/admin_tracking_models.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/jemaah_services_pages.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/admin_group_list_sheet.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/admin_jemaah_detail_sheet.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/admin_muthawwif_sheet.dart';

class _MonthRecordingApi extends TravelApi {
  _MonthRecordingApi(this.monthGroups);

  final Map<String, List<Map<String, dynamic>>> monthGroups;
  final List<String?> requestedMonths = [];

  @override
  Future<List<Map<String, dynamic>>> getMuthawwifJemaahStrict({
    String? query,
    int? departureGroupId,
  }) async =>
      const [];

  @override
  Future<List<Map<String, dynamic>>> getDeparturesStrict({String? month}) =>
      getDepartures(month: month);

  @override
  Future<List<Map<String, dynamic>>> getDepartures({String? month}) async {
    requestedMonths.add(month);
    return monthGroups[month] ?? const [];
  }
}

AdminDepartureGroupTrack _group({
  String? muthawwifName,
  String? muthawwifPhone,
  int totalJemaah = 2,
  List<AdminTrackingMember> members = const [],
}) {
  return AdminDepartureGroupTrack(
    id: 12,
    code: 'Rombongan A',
    packageName: 'Paket Liburan Bali 4 Hari 3 Malam',
    city: 'Makkah',
    muthawwifId: muthawwifName == null ? 0 : 9,
    muthawwifName: muthawwifName,
    muthawwifPhone: muthawwifPhone,
    totalJemaah: totalJemaah,
    safeCount: totalJemaah,
    outOfRadiusCount: 0,
    sosCount: 0,
    members: members,
  );
}

AdminMapsOverview _overview(AdminDepartureGroupTrack group) => AdminMapsOverview(
      totalGroups: 1,
      totalJemaah: group.totalJemaah,
      safeCount: group.totalJemaah,
      outOfRadiusCount: 0,
      sosActiveCount: 0,
      groups: [group],
    );

String _subtitle(WidgetTester tester) {
  final text = tester.widget<Text>(find.byKey(const Key('group-card-subtitle-12')));
  return text.data ?? '';
}

void main() {
  group('F-06 — kartu grup memakai formatter muthawwif yang nullable-safe', () {
    testWidgets('tanpa muthawwif menampilkan "Belum ada muthawwif", bukan "null"',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminGroupListSheet(
              overview: _overview(_group(muthawwifName: null)),
              onSelectGroup: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(_subtitle(tester), 'Belum ada muthawwif · Makkah · 2 jemaah');
      expect(find.textContaining('null'), findsNothing);
      expect(find.textContaining('Belum ada muthawwif'), findsOneWidget);
    });

    testWidgets('dengan muthawwif tetap menampilkan nama asli', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminGroupListSheet(
              overview: _overview(_group(muthawwifName: 'Ust. Felix')),
              onSelectGroup: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(_subtitle(tester), 'Ust. Felix · Makkah · 2 jemaah');
      expect(find.textContaining('null'), findsNothing);
    });
  });

  group('F-06 — tombol hubungi mengikuti ketersediaan muthawwif/nomor', () {
    testWidgets('nonaktif saat muthawwif null', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminMuthawwifSheet(
              group: _group(muthawwifName: null),
              onSelectMember: (_) {},
              onCallMuthawwif: () => calls++,
            ),
          ),
        ),
      );
      await tester.pump();

      final button = tester.widget<IconButton>(
        find.byKey(const Key('admin-muthawwif-call')),
      );
      expect(button.onPressed, isNull);
      await tester.tap(find.byKey(const Key('admin-muthawwif-call')), warnIfMissed: false);
      await tester.pump();
      expect(calls, 0);
    });

    testWidgets('nonaktif saat nama ada tetapi nomor tidak tersedia', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminMuthawwifSheet(
              group: _group(muthawwifName: 'Ust. Felix'),
              onSelectMember: (_) {},
              onCallMuthawwif: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      final button = tester.widget<IconButton>(
        find.byKey(const Key('admin-muthawwif-call')),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('aktif dan memanggil callback saat nama dan nomor tersedia',
        (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminMuthawwifSheet(
              group: _group(
                muthawwifName: 'Ust. Felix',
                muthawwifPhone: '081200000002',
              ),
              onSelectMember: (_) {},
              onCallMuthawwif: () => calls++,
            ),
          ),
        ),
      );
      await tester.pump();

      final button = tester.widget<IconButton>(
        find.byKey(const Key('admin-muthawwif-call')),
      );
      expect(button.onPressed, isNotNull);
      await tester.tap(find.byKey(const Key('admin-muthawwif-call')));
      await tester.pump();
      expect(calls, 1);
    });
  });

  group('F-06 — tombol Hubungi Mutawwif di detail jemaah ikut nonaktif', () {
    testWidgets('nonaktif saat grup belum punya muthawwif', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminJemaahDetailSheet(
              member: const AdminTrackingMember(
                id: 1,
                name: 'Zara Anselma',
                locationText: 'Abraj Al Bait',
              ),
              group: _group(muthawwifName: null),
              onClose: () {},
              onCallJemaah: () {},
              onCallMuthawwif: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      final ink = tester.widget<InkWell>(
        find.descendant(
          of: find.byKey(const Key('admin-jemaah-call-muthawwif')),
          matching: find.byType(InkWell),
        ),
      );
      expect(ink.onTap, isNull);
      expect(find.text('Hubungi Mutawwif'), findsOneWidget);
    });

    testWidgets('aktif saat nama dan nomor muthawwif tersedia', (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AdminJemaahDetailSheet(
              member: const AdminTrackingMember(
                id: 1,
                name: 'Zara Anselma',
                locationText: 'Abraj Al Bait',
              ),
              group: _group(
                muthawwifName: 'Ust. Felix',
                muthawwifPhone: '081200000002',
              ),
              onClose: () {},
              onCallJemaah: () {},
              onCallMuthawwif: () => calls++,
            ),
          ),
        ),
      );
      await tester.pump();

      final ink = tester.widget<InkWell>(
        find.descendant(
          of: find.byKey(const Key('admin-jemaah-call-muthawwif')),
          matching: find.byType(InkWell),
        ),
      );
      expect(ink.onTap, isNotNull);
      await tester.tap(find.text('Hubungi Mutawwif'));
      await tester.pump();
      expect(calls, 1);
    });
  });

  group('EXTRA-01 — Riwayat Keberangkatan refetch per bulan lewat API', () {
    final now = DateTime.now();
    final currentKey =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
    final previous = DateTime(now.year, now.month - 1);
    final previousKey =
        '${previous.year.toString().padLeft(4, '0')}-${previous.month.toString().padLeft(2, '0')}';

    Map<String, dynamic> groupFor(String name, String date) => {
          'id': name.hashCode,
          'name': name,
          'departure_date': date,
          'package': {'id': 1, 'name': 'Paket Umrah 15 Hari'},
          'members': [
            {'id': 1, 'name': 'Zara Anselma', 'visa_status': 'processing'},
          ],
        };

    testWidgets('memuat bulan berjalan dengan parameter month', (tester) async {
      final api = _MonthRecordingApi({
        currentKey: [groupFor('Rombongan Bulan Ini', '$currentKey-07')],
        previousKey: [groupFor('Rombongan Bulan Lalu', '$previousKey-07')],
      });

      await tester.pumpWidget(MaterialApp(home: DepartureHistoryPage(api: api)));
      await tester.pumpAndSettle();

      expect(api.requestedMonths, [currentKey]);
      expect(api.requestedMonths.contains(null), isFalse,
          reason: 'tidak boleh memanggil /departures tanpa month');
      expect(find.text('Rombongan Bulan Ini'), findsOneWidget);
      expect(find.text('Rombongan Bulan Lalu'), findsNothing);
    });

    testWidgets('ganti bulan memicu refetch dengan month bulan terpilih',
        (tester) async {
      final api = _MonthRecordingApi({
        currentKey: [groupFor('Rombongan Bulan Ini', '$currentKey-07')],
        previousKey: [groupFor('Rombongan Bulan Lalu', '$previousKey-07')],
      });

      await tester.pumpWidget(MaterialApp(home: DepartureHistoryPage(api: api)));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pumpAndSettle();

      expect(api.requestedMonths, [currentKey, previousKey]);
      expect(find.text('Rombongan Bulan Lalu'), findsOneWidget);
      expect(find.text('Rombongan Bulan Ini'), findsNothing);
    });

    testWidgets('hasil API ditampilkan apa adanya tanpa filter tanggal klien',
        (tester) async {
      // Server sudah memfilter berdasarkan bulan; klien tidak boleh membuang
      // hasil hanya karena format/isi departure_date tidak cocok.
      final api = _MonthRecordingApi({
        currentKey: [groupFor('Rombongan Tanpa Tanggal', '')],
      });

      await tester.pumpWidget(MaterialApp(home: DepartureHistoryPage(api: api)));
      await tester.pumpAndSettle();

      expect(api.requestedMonths, [currentKey]);
      expect(find.text('Rombongan Tanpa Tanggal'), findsOneWidget);
      expect(find.textContaining('Belum tersedia'), findsOneWidget);
    });
  });
}
