import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/models/models.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/booking_form_page.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/order_payment_dialog.dart';

class FakeCheckoutClient extends ApiClient {
  FakeCheckoutClient() : super();

  bool authenticated = true;
  int postCalls = 0;
  String? lastPostPath;
  Map<String, dynamic>? lastPostPayload;
  Object? postError;
  Completer<Map<String, dynamic>>? postCompleter;
  int responseBookingId = 501;
  String responseBookingCode = 'TDI-000501';

  Map<String, dynamic> paymentInfoData = {
    'manual_payment_available': false,
    'online_payment_available': false,
    'bank_accounts': <Map<String, dynamic>>[],
    'qris': null,
    'instructions': '',
    'accepted_methods': <String>[],
    'down_payment': null,
    'installment': {'available': false, 'note': null},
    'midtrans': null,
  };
  int paymentInfoCalls = 0;

  Map<String, dynamic>? detailData;
  int detailCalls = 0;
  int detailFailuresRemaining = 0;
  Object? detailError;

  int myBookingsCalls = 0;
  List<Map<String, dynamic>> myBookingsData = [];

  String? profileCity;
  final List<String> requestedGets = [];
  final List<String> requestedPosts = [];

  @override
  String? get token => authenticated ? 'test-token' : null;

  @override
  Future<Map<String, dynamic>> post(
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    requestedPosts.add(path);
    lastPostPath = path;
    lastPostPayload = body;
    if (path == '/bookings') {
      postCalls++;
      if (postError != null) throw postError!;
      if (postCompleter != null) {
        final delayed = await postCompleter!.future;
        return delayed;
      }
      return {
        'message': 'Pemesanan Anda telah kami terima.',
        'data': {
          'id': responseBookingId,
          'booking_code': responseBookingCode,
          'status': 'new',
        },
      };
    }
    return {'data': <String, dynamic>{}};
  }

  Map<String, dynamic> defaultDetail(int id) {
    return {
      'id': id,
      'booking_code': 'TDI-${id.toString().padLeft(6, '0')}',
      'status': 'new',
      'status_label': 'Menunggu Pembayaran',
      'status_group': 'active',
      'package_name': 'Paket Umrah Plus Turki 15 Hari',
      'customer_name': 'Zara Anselma',
      'customer_whatsapp': '08123456789',
      'customer_city': 'Bandung',
      'participants': 2,
      'room_type': 'Quad',
      'payment_type': 'full',
      'can_cancel': true,
      'preferred_date': '2027-01-12',
      'billing': {
        'total_price': 70000000,
        'remaining_amount': 70000000,
        'paid_amount': 0,
        'payment_status': 'unpaid',
        'payment_status_label': 'Belum dibayar',
        'open_online_payment': null,
      },
    };
  }

  @override
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    requestedGets.add(path);
    if (path == '/me/profile') {
      return {
        'data': <String, dynamic>{if (profileCity != null) 'city': profileCity},
      };
    }
    if (path == '/payment-info') {
      paymentInfoCalls++;
      return {'data': paymentInfoData};
    }
    if (path == '/me/bookings') {
      myBookingsCalls++;
      return {
        'data': myBookingsData,
        'meta': {'current_page': 1, 'last_page': 1},
      };
    }
    if (path.startsWith('/me/bookings/')) {
      detailCalls++;
      final id = int.tryParse(path.split('/').last) ?? responseBookingId;
      if (detailError != null) throw detailError!;
      if (detailFailuresRemaining > 0) {
        detailFailuresRemaining--;
        throw ApiException('Detail pesanan gagal dimuat.', statusCode: 500);
      }
      final data = Map<String, dynamic>.from(detailData ?? defaultDetail(id));
      data['id'] ??= id;
      return {'data': data};
    }
    return {'data': <String, dynamic>{}};
  }
}

TravelPackage buildPackage({int? categoryId = 1}) {
  return TravelPackage(
    id: 1,
    name: 'Paket Umrah Plus Turki 15 Hari',
    slug: 'paket-umrah-plus-turki-15-hari',
    formattedPrice: 'Rp 35.000.000',
    duration: '15 Hari',
    airline: 'Saudia Airlines',
    departureDate: DateTime(2027, 1, 12),
    startingPrice: 35000000,
    quota: 30,
    remainingQuota: 12,
    category: categoryId == null
        ? null
        : PackageCategory(id: categoryId, name: 'Paket Umrah', slug: 'umrah'),
    pricing: const {'quad': 35000000, 'triple': 37500000, 'double': 40500000},
    departureGroups: [
      DepartureGroupItem(
        id: 101,
        name: 'Rombongan Syawal A',
        departureDate: DateTime(2027, 1, 12),
        remainingQuota: 12,
        isFull: false,
      ),
      DepartureGroupItem(
        id: 102,
        name: 'Rombongan Syawal B',
        departureDate: DateTime(2027, 2, 9),
        remainingQuota: 20,
        isFull: false,
      ),
      DepartureGroupItem(
        id: 103,
        name: 'Rombongan Penuh',
        departureDate: DateTime(2027, 3, 16),
        remainingQuota: 0,
        isFull: true,
      ),
    ],
  );
}

Future<FakeCheckoutClient> pumpBooking(
  WidgetTester tester, {
  TravelPackage? package,
  FakeCheckoutClient? client,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final fake = client ?? FakeCheckoutClient();
  final api = TravelApi(fake);
  await tester.pumpWidget(
    MaterialApp(
      home: BookingFormPage(package: package ?? buildPackage(), api: api),
    ),
  );
  await tester.pumpAndSettle();
  return fake;
}

Future<void> fillStep1(
  WidgetTester tester, {
  String name = 'Zara Anselma',
  String nik = '3201010101010001',
  String passport = 'C1234567',
  String wa = '+628123456789',
  String email = 'zara@example.com',
  String city = 'Bandung',
}) async {
  await tester.enterText(find.byKey(const ValueKey('booking_name')), name);
  await tester.enterText(find.byKey(const ValueKey('booking_nik')), nik);
  await tester.enterText(
    find.byKey(const ValueKey('booking_passport')),
    passport,
  );
  await tester.enterText(find.byKey(const ValueKey('booking_whatsapp')), wa);
  await tester.enterText(find.byKey(const ValueKey('booking_email')), email);
  await tester.enterText(find.byKey(const ValueKey('booking_city')), city);
  await tester.pump();
  await tester.tap(find.text('Lanjut ke Detail Pesanan'));
  await tester.pumpAndSettle();
}

Future<void> gotoStep2(WidgetTester tester, {String city = 'Bandung'}) async {
  await fillStep1(tester, city: city);
}

Future<void> gotoStep3(WidgetTester tester, {String city = 'Bandung'}) async {
  await fillStep1(tester, city: city);
  await tester.tap(find.text('Lanjut ke Konfirmasi Pesanan'));
  await tester.pumpAndSettle();
}

Future<void> tickTerms(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('terms_checkbox')));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AppStorage.instance.clear();
    TravelApi.currentUser = null;
  });

  group('BookingRequest contract', () {
    test(
      'mengirim identitas sebagai field terpisah tanpa special_requests',
      () {
        final request = BookingRequest(
          packageCategoryId: 3,
          packageId: 7,
          departureGroupId: 11,
          customerName: 'Zara Anselma',
          customerWhatsapp: '08123456789',
          customerEmail: 'zara@example.com',
          customerCity: 'Bandung',
          participants: 2,
          nik: '0012345678901234',
          passportNumber: 'c1234567',
          birthDate: DateTime(1990, 5, 7),
          roomType: 'Quad',
          paymentType: 'dp',
          termsAccepted: true,
          specialRequests: '   ',
        );
        final json = request.toJson();
        expect(json['package_category_id'], 3);
        expect(json['package_id'], 7);
        expect(json['departure_group_id'], 11);
        expect(json['customer_city'], 'Bandung');
        expect(json['nik'], '0012345678901234');
        expect(json['passport_number'], 'C1234567');
        expect(json['birth_date'], '1990-05-07');
        expect(json['payment_type'], 'dp');
        expect(json['terms_accepted'], true);
        expect(json.containsKey('special_requests'), isFalse);
        expect(json.containsKey('preferred_date'), isFalse);
      },
    );

    test('terms_accepted default false dan birthDate YYYY-MM-DD', () {
      final request = BookingRequest(
        packageCategoryId: 1,
        customerName: 'Zara',
        customerWhatsapp: '08123456789',
        customerEmail: 'zara@example.com',
        customerCity: 'Bandung',
        participants: 1,
        preferredDate: DateTime(2027, 1, 9),
        birthDate: DateTime(1990, 12, 31),
        paymentType: 'full',
      );
      final json = request.toJson();
      expect(json['terms_accepted'], false);
      expect(json['birth_date'], '1990-12-31');
      expect(json['preferred_date'], '2027-01-09');
      expect(json['payment_type'], 'full');
    });
  });

  group('W1 checkout empat langkah', () {
    testWidgets('kota wajib dari input; tidak ada default Jakarta', (
      tester,
    ) async {
      final fake = await pumpBooking(tester);
      final cityField = tester.widget<TextField>(
        find.byKey(const ValueKey('booking_city')),
      );
      expect(cityField.controller!.text, isEmpty);
      expect(find.textContaining('Jakarta'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('booking_name')),
        'Zara Anselma',
      );
      await tester.enterText(
        find.byKey(const ValueKey('booking_whatsapp')),
        '08123456789',
      );
      await tester.enterText(
        find.byKey(const ValueKey('booking_email')),
        'zara@example.com',
      );
      await tester.tap(find.text('Lanjut ke Detail Pesanan'));
      await tester.pumpAndSettle();
      expect(find.text('Kota domisili wajib diisi.'), findsOneWidget);
      expect(find.text('Jumlah Jemaah'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('booking_city')),
        'Surabaya',
      );
      await tester.tap(find.text('Lanjut ke Detail Pesanan'));
      await tester.pumpAndSettle();
      expect(find.text('Jumlah Jemaah'), findsOneWidget);

      await tester.tap(find.text('Lanjut ke Konfirmasi Pesanan'));
      await tester.pumpAndSettle();
      expect(find.text('Surabaya'), findsOneWidget);
      expect(fake.postCalls, 0);
    });

    testWidgets('kota dapat diisi dari profil sah, bukan konstanta', (
      tester,
    ) async {
      final fake = FakeCheckoutClient()..profileCity = 'Surakarta';
      await pumpBooking(tester, client: fake);
      await tester.pumpAndSettle();
      final cityField = tester.widget<TextField>(
        find.byKey(const ValueKey('booking_city')),
      );
      expect(cityField.controller!.text, 'Surakarta');
      expect(find.textContaining('Jakarta'), findsNothing);
    });

    testWidgets('kategori null tidak memakai fallback 1 dan tidak POST', (
      tester,
    ) async {
      final fake = await pumpBooking(
        tester,
        package: buildPackage(categoryId: null),
      );
      await fillStep1(tester);
      await tester.tap(find.text('Lanjut ke Konfirmasi Pesanan'));
      await tester.pumpAndSettle();
      expect(
        find.text('Kategori paket belum tersedia. Muat ulang detail paket.'),
        findsOneWidget,
      );
      expect(find.text('Ringkasan Pemesanan'), findsNothing);
      expect(fake.postCalls, 0);
    });

    testWidgets('empat langkah nyata dan Ubah mempertahankan input', (
      tester,
    ) async {
      final fake = await pumpBooking(tester);
      await fillStep1(tester);
      expect(find.text('Jumlah Jemaah'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('booking_room_double')));
      await tester.pumpAndSettle();
      expect(find.text('Rp 81.000.000'), findsWidgets);

      await tester.tap(find.text('Lanjut ke Konfirmasi Pesanan'));
      await tester.pumpAndSettle();
      expect(find.text('Ringkasan Pemesanan'), findsOneWidget);
      expect(find.text('Konfirmasi & Lanjut ke Pembayaran'), findsOneWidget);
      expect(fake.postCalls, 0);
      expect(find.text('Bayar Sekarang'), findsNothing);

      // Identitas sensitif disamarkan pada ringkasan.
      expect(find.text('••••••••••••0001'), findsOneWidget);
      expect(find.text('••••4567'), findsOneWidget);
      expect(find.text('3201010101010001'), findsNothing);
      expect(find.text('Double'), findsOneWidget);
      expect(find.text('Rp 81.000.000'), findsWidgets);

      // Ubah data pemesan -> step 1, input tidak hilang.
      await tester.tap(find.byKey(const ValueKey('edit_pemesan')));
      await tester.pumpAndSettle();
      final nameField = tester.widget<TextField>(
        find.byKey(const ValueKey('booking_name')),
      );
      expect(nameField.controller!.text, 'Zara Anselma');
      final cityField = tester.widget<TextField>(
        find.byKey(const ValueKey('booking_city')),
      );
      expect(cityField.controller!.text, 'Bandung');

      await tester.enterText(
        find.byKey(const ValueKey('booking_name')),
        'Zara Anselma Putri',
      );
      await tester.tap(find.text('Lanjut ke Detail Pesanan'));
      await tester.pumpAndSettle();
      // Pilihan kamar Double tetap bertahan.
      expect(find.text('Rp 81.000.000'), findsWidgets);
      await tester.tap(find.text('Lanjut ke Konfirmasi Pesanan'));
      await tester.pumpAndSettle();
      expect(find.text('Zara Anselma Putri'), findsOneWidget);
      expect(find.text('Double'), findsOneWidget);
    });

    testWidgets('DP hanya muncul bila down_payment.amount_per_person > 0', (
      tester,
    ) async {
      final fake = FakeCheckoutClient();
      fake.paymentInfoData = {...fake.paymentInfoData, 'down_payment': null};
      await pumpBooking(tester, client: fake);
      await gotoStep3(tester);

      expect(fake.paymentInfoCalls, 1);
      expect(find.textContaining('Bayar DP ·'), findsNothing);
      expect(
        find.textContaining('Pembayaran DP belum tersedia'),
        findsOneWidget,
      );

      await tickTerms(tester);
      await tester.tap(find.byKey(const ValueKey('confirm_booking_button')));
      await tester.pumpAndSettle();
      expect(fake.lastPostPayload?['payment_type'], 'full');
    });

    testWidgets('DP mengikuti nominal server, bukan 30% / Rp10 juta tetap', (
      tester,
    ) async {
      final fake = FakeCheckoutClient();
      fake.paymentInfoData = {
        ...fake.paymentInfoData,
        'down_payment': {'amount_per_person': 5000000},
      };
      await pumpBooking(tester, client: fake);
      await gotoStep3(tester);

      // 2 peserta × Rp5.000.000 = Rp10.000.000 (dari server; 30% dari 35jt = 10,5jt).
      expect(find.text('Bayar DP · Rp 10.000.000'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('payment_dp')));
      await tester.pumpAndSettle();
      expect(find.text('Perkiraan DP'), findsOneWidget);
      expect(
        find.textContaining('sisa yang diperkirakan Rp 60.000.000'),
        findsOneWidget,
      );

      await tickTerms(tester);
      await tester.tap(find.byKey(const ValueKey('confirm_booking_button')));
      await tester.pumpAndSettle();
      expect(fake.lastPostPayload?['payment_type'], 'dp');
    });

    testWidgets(
      'DP 2 peserta memakai Rp20 juta dan DP >= total tidak ditawarkan',
      (tester) async {
        final fake = FakeCheckoutClient();
        fake.paymentInfoData = {
          ...fake.paymentInfoData,
          'down_payment': {'amount_per_person': 10000000},
        };
        await pumpBooking(tester, client: fake);
        await gotoStep3(tester);
        expect(find.text('Bayar DP · Rp 20.000.000'), findsOneWidget);
        expect(find.textContaining('Rp 10.000.000'), findsNothing);

        // Nilai DP melebihi total -> tidak boleh menampilkan dua opsi berbeda.
        final fake2 = FakeCheckoutClient();
        fake2.paymentInfoData = {
          ...fake2.paymentInfoData,
          'down_payment': {'amount_per_person': 40000000},
        };
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await pumpBooking(tester, client: fake2);
        await gotoStep3(tester);
        expect(find.textContaining('Bayar DP ·'), findsNothing);
      },
    );

    testWidgets(
      '422 tampil per field, input dipertahankan, lalu retry berhasil',
      (tester) async {
        final fake = FakeCheckoutClient();
        fake.postError = ApiException(
          'Data tidak valid.',
          statusCode: 422,
          errors: {
            'customer_city': ['Kota tidak dikenal oleh server.'],
            'nik': ['NIK tidak valid menurut server.'],
          },
        );
        await pumpBooking(tester, client: fake);
        await gotoStep3(tester);
        await tickTerms(tester);
        await tester.tap(find.byKey(const ValueKey('confirm_booking_button')));
        await tester.pumpAndSettle();

        expect(fake.postCalls, 1);
        expect(find.text('Ringkasan Pemesanan'), findsOneWidget);
        expect(find.text('Periksa kembali data pesanan Anda.'), findsOneWidget);
        expect(find.text('NIK tidak valid menurut server.'), findsOneWidget);
        expect(find.text('Kota tidak dikenal oleh server.'), findsOneWidget);
        expect(find.text('Pemesanan Berhasil!'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('edit_pemesan')));
        await tester.pumpAndSettle();
        expect(find.text('NIK tidak valid menurut server.'), findsOneWidget);
        expect(find.text('Kota tidak dikenal oleh server.'), findsOneWidget);
        final nameField = tester.widget<TextField>(
          find.byKey(const ValueKey('booking_name')),
        );
        expect(nameField.controller!.text, 'Zara Anselma');

        await tester.enterText(
          find.byKey(const ValueKey('booking_city')),
          'Surabaya',
        );
        await tester.tap(find.text('Lanjut ke Detail Pesanan'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Lanjut ke Konfirmasi Pesanan'));
        await tester.pumpAndSettle();

        fake.postError = null;
        await tester.tap(find.byKey(const ValueKey('confirm_booking_button')));
        await tester.pumpAndSettle();
        expect(fake.postCalls, 2);
        expect(find.text('Kode Pesanan: TDI-000501'), findsOneWidget);
        expect(fake.lastPostPayload?['customer_city'], 'Surabaya');
      },
    );

    testWidgets(
      'dua ketukan cepat hanya mengirim satu POST dan memakai data.id',
      (tester) async {
        final fake = FakeCheckoutClient();
        fake.responseBookingId = 501;
        fake.responseBookingCode = 'TDI-000501';
        fake.postCompleter = Completer<Map<String, dynamic>>();
        await pumpBooking(tester, client: fake);
        await gotoStep3(tester);
        await tickTerms(tester);

        final confirm = find.byKey(const ValueKey('confirm_booking_button'));
        await tester.tap(confirm);
        await tester.tap(confirm, warnIfMissed: false);
        await tester.pump();
        expect(fake.postCalls, 1);

        fake.postCompleter!.complete({
          'message': 'Pemesanan diterima.',
          'data': {'id': 501, 'booking_code': 'TDI-000501', 'status': 'new'},
        });
        await tester.pumpAndSettle();

        expect(fake.postCalls, 1);
        expect(find.text('Kode Pesanan: TDI-000501'), findsOneWidget);
        expect(fake.requestedGets, contains('/me/bookings/501'));
        expect(fake.detailCalls, 1);
        expect(find.text('Tagihan Anda'), findsOneWidget);
        expect(find.text('Bayar Sekarang'), findsOneWidget);
        expect(find.text('Pilih Metode'), findsOneWidget);
        expect(find.text('Dikonfirmasi'), findsNothing);
        expect(find.text('Pemesanan Berhasil!'), findsNothing);
      },
    );

    testWidgets('Step 4 mendelegasikan pembayaran ke OrderPaymentDialog', (
      tester,
    ) async {
      final fake = FakeCheckoutClient();
      await pumpBooking(tester, client: fake);
      await gotoStep3(tester);
      await tickTerms(tester);
      await tester.tap(find.byKey(const ValueKey('confirm_booking_button')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('pay_now_button')));
      await tester.pumpAndSettle();
      expect(find.byType(OrderPaymentDialog), findsOneWidget);
      expect(find.text('Pembayaran Pesanan'), findsOneWidget);
      expect(fake.postCalls, 1);

      await tester.tap(find.byTooltip('Tutup'));
      await tester.pumpAndSettle();
      expect(find.text('Bayar Sekarang'), findsOneWidget);
      expect(fake.postCalls, 1);
    });

    testWidgets('error jaringan jujur, satu POST, lalu rekonsiliasi GET', (
      tester,
    ) async {
      final fake = FakeCheckoutClient();
      fake.postError = ApiException(
        'Tidak dapat terhubung ke server (http://test/api/v1).',
      );
      fake.myBookingsData = [];
      await pumpBooking(tester, client: fake);
      await gotoStep3(tester);
      await tickTerms(tester);
      await tester.tap(find.byKey(const ValueKey('confirm_booking_button')));
      await tester.pumpAndSettle();

      expect(fake.postCalls, 1);
      expect(fake.myBookingsCalls, 1);
      expect(
        find.textContaining('Koneksi terputus sebelum server mengonfirmasi'),
        findsOneWidget,
      );
      expect(
        find.textContaining('belum menemukan pesanan yang cocok'),
        findsOneWidget,
      );
      expect(find.text('Konfirmasi & Lanjut ke Pembayaran'), findsNothing);
      expect(find.text('Pemesanan Berhasil!'), findsNothing);
      expect(find.text('Bayar Sekarang'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('reconcile_retry')));
      await tester.pumpAndSettle();
      expect(fake.myBookingsCalls, 2);
      expect(fake.postCalls, 1);
    });

    testWidgets(
      'rekonsiliasi menampilkan daftar kandidat dan memilih secara sadar',
      (tester) async {
        final fake = FakeCheckoutClient();
        fake.postError = ApiException('Timeout saat mengirim pesanan.');
        fake.myBookingsData = [
          {
            'id': 777,
            'booking_code': 'TDI-000777',
            'status': 'new',
            'customer_name': 'Zara Anselma',
            'customer_whatsapp': '08123456789',
            'participants': 2,
            'room_type': 'Quad',
            'payment_type': 'full',
            'package_name': 'Paket Umrah Plus Turki 15 Hari',
          },
          {
            'id': 778,
            'booking_code': 'TDI-000778',
            'status': 'new',
            'customer_name': 'Zara Anselma',
            'customer_whatsapp': '08123456789',
            'participants': 2,
            'room_type': 'Quad',
            'payment_type': 'full',
            'package_name': 'Paket Umrah Plus Turki 15 Hari',
          },
        ];
        await pumpBooking(tester, client: fake);
        await gotoStep3(tester);
        await tickTerms(tester);
        await tester.tap(find.byKey(const ValueKey('confirm_booking_button')));
        await tester.pumpAndSettle();

        expect(fake.postCalls, 1);
        expect(find.byKey(const ValueKey('reconcile_777')), findsOneWidget);
        expect(find.byKey(const ValueKey('reconcile_778')), findsOneWidget);
        expect(find.textContaining('TDI-000777'), findsOneWidget);
        expect(find.textContaining('TDI-000778'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('reconcile_778')));
        await tester.pumpAndSettle();
        expect(fake.postCalls, 1);
        expect(fake.requestedGets, contains('/me/bookings/778'));
        expect(find.text('Kode Pesanan: TDI-000778'), findsOneWidget);
        expect(find.text('Bayar Sekarang'), findsOneWidget);
      },
    );

    testWidgets(
      'detail gagal dimuat tidak mengirim ulang POST; Coba Lagi hanya GET',
      (tester) async {
        final fake = FakeCheckoutClient();
        fake.detailFailuresRemaining = 1;
        await pumpBooking(tester, client: fake);
        await gotoStep3(tester);
        await tickTerms(tester);
        await tester.tap(find.byKey(const ValueKey('confirm_booking_button')));
        await tester.pumpAndSettle();

        expect(fake.postCalls, 1);
        expect(fake.detailCalls, 1);
        expect(find.text('Kode Pesanan: TDI-000501'), findsOneWidget);
        expect(find.text('Coba Lagi'), findsOneWidget);
        expect(
          find.textContaining('tidak akan membuat pesanan baru'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('retry_booking_detail')));
        await tester.pumpAndSettle();
        expect(fake.detailCalls, 2);
        expect(fake.postCalls, 1);
        expect(find.text('Tagihan Anda'), findsOneWidget);
      },
    );

    testWidgets('kuota jadwal penuh/kurang memblokir Step 2', (tester) async {
      final fake = await pumpBooking(tester);
      await fillStep1(tester);

      // 12 kursi tersisa; naikkan dewasa 2 -> 13.
      for (var i = 0; i < 11; i++) {
        await tester.tap(find.byKey(const ValueKey('adult_plus')));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lanjut ke Konfirmasi Pesanan'));
      await tester.pumpAndSettle();
      expect(find.text('Sisa kuota hanya 12 peserta.'), findsOneWidget);
      expect(find.text('Ringkasan Pemesanan'), findsNothing);
      expect(fake.postCalls, 0);
    });
  });
}
