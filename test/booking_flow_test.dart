import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/models/models.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/booking_form_page.dart';
import 'package:mobile_project_doa_ibu/ui/package_detail_page.dart';

class MockApiClient extends ApiClient {
  MockApiClient() : super();

  Map<String, dynamic>? lastPostPayload;
  String? lastPostPath;
  bool authenticated = false;
  int bookingPostCount = 0;
  bool paymentInfoHasDp = false;
  final List<String> requestedGetPaths = [];

  @override
  String? get token => authenticated ? 'test-token' : null;

  @override
  Future<Map<String, dynamic>> post(
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    lastPostPath = path;
    lastPostPayload = body;

    if (path == '/bookings') {
      bookingPostCount++;
      return {
        'message':
            'Pemesanan Anda telah kami terima. Tim kami akan menghubungi dalam 1×24 jam.',
        'data': {
          'id': 99,
          'booking_code': 'TDI-000099',
          'status': 'new',
          'customer_name': body?['customer_name'] ?? 'Zara',
          'participants': body?['participants'] ?? 2,
        },
      };
    }
    return {};
  }

  @override
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    requestedGetPaths.add(path);
    if (path == '/me/profile') {
      return {'data': <String, dynamic>{}};
    }
    if (path == '/payment-info') {
      return {
        'data': {
          'manual_payment_available': false,
          'bank_accounts': [],
          'qris': null,
          'instructions': '',
          'accepted_methods': [],
          'down_payment': paymentInfoHasDp
              ? {'amount_per_person': 5000000}
              : null,
          'installment': {'available': false, 'note': null},
          'online_payment_available': false,
          'midtrans': null,
        },
      };
    }
    if (path == '/me/bookings/99') {
      return {
        'data': {
          'id': 99,
          'booking_code': 'TDI-000099',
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
        },
      };
    }
    if (path == '/me/bookings') {
      return {
        'data': [
          {
            'id': 99,
            'booking_code': 'TDI-000099',
            'status': 'new',
            'status_group': 'active',
            'can_cancel': true,
            'package_name': 'Paket Umrah Plus Turki 15 Hari',
            'customer_name': 'Zara Anselma',
            'participants': 2,
            'billing': {'payment_status': 'unpaid'},
          },
        ],
        'meta': {'current_page': 1, 'last_page': 1},
      };
    }
    if (path == '/packages/paket-umrah-reguler-12-hari') {
      return {
        'data': {
          'id': 2,
          'name': 'Paket Umrah Reguler 12 Hari',
          'slug': 'paket-umrah-reguler-12-hari',
          'formatted_price': 'Rp 28.500.000',
          'starting_price': 28500000,
          'duration': '12 Hari',
          'airline': 'Saudi Airlines',
          'hotel': 'Hotel setara bintang 4 dekat Haram',
          'meals': '3x sehari menu Indonesia',
          'category': {'id': 1, 'name': 'Paket Umrah', 'slug': 'umrah'},
          'features': [
            {
              'title': 'Bus AC Eksklusif',
              'icon': 'bus',
              'description': 'Transportasi jemaah',
            },
            {
              'title': 'Bimbingan Muthawwif',
              'icon': 'mutawif',
              'description': 'Pendamping bersertifikat',
            },
          ],
          'itineraries': [
            {
              'day_number': 1,
              'title': 'Jakarta - Jeddah - Mekkah',
              'description': 'Penerbangan Jakarta - Jeddah, check-in hotel.',
              'meals': 'Makan Malam',
            },
            {
              'day_number': 2,
              'title': 'Ibadah Umrah Pertama',
              'description': 'Melaksanakan Tawaf dan Sa\'i.',
              'meals': 'Sarapan & Makan Siang',
            },
          ],
          'inclusions': ['Tiket Pesawat PP', 'Air Zamzam 5L'],
          'exclusions': ['Pembuatan Paspor'],
        },
      };
    }
    if (path.startsWith('/packages/')) {
      return {
        'data': {
          'id': 1,
          'name': 'Paket Umrah Plus Turki 15 Hari',
          'slug': 'paket-umrah-plus-turki-15-hari',
          'formatted_price': 'Rp 35.000.000',
          'duration': '15 Hari',
          'departure_date': '2027-01-12',
          'quota': 30,
          'remaining_quota': 12,
          'airline': 'Saudia Airlines',
          'category': {'id': 1, 'name': 'Paket Umrah', 'slug': 'umrah'},
          'pricing': {'quad': 35000000, 'triple': 37500000, 'double': 40500000},
          'departure_groups': [
            {
              'id': 101,
              'name': 'Rombongan Syawal A',
              'departure_date': '2027-01-12',
              'remaining_quota': 12,
              'is_full': false,
            },
            {
              'id': 102,
              'name': 'Rombongan Syawal B',
              'departure_date': '2027-02-09',
              'remaining_quota': 20,
              'is_full': false,
            },
          ],
        },
      };
    }
    return {};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockApiClient mockClient;
  late TravelApi mockApi;
  late TravelPackage testPackage;

  setUp(() {
    mockClient = MockApiClient();
    mockApi = TravelApi(mockClient);
    testPackage = TravelPackage(
      id: 1,
      name: 'Paket Umrah Plus Turki 15 Hari',
      slug: 'paket-umrah-plus-turki-15-hari',
      formattedPrice: 'Rp 35.000.000',
      duration: '15 Hari',
      departureDate: DateTime(2027, 1, 12),
      quota: 30,
      remainingQuota: 12,
      category: PackageCategory(id: 1, name: 'Paket Umrah', slug: 'umrah'),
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
          remainingQuota: 0,
          isFull: true,
        ),
      ],
    );
  });

  group('PackageDetailPage Widget Tests', () {
    testWidgets(
      'menampilkan rincian paket, fasilitas, dan jadwal keberangkatan',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: PackageDetailPage(package: testPackage, api: mockApi),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Paket Umrah Plus Turki 15 Hari'), findsWidgets);
        expect(find.text('Jadwal Keberangkatan'), findsOneWidget);
        expect(find.text('Pilihan Tipe Kamar'), findsOneWidget);
        expect(find.text('Pesan Sekarang'), findsOneWidget);
      },
    );

    testWidgets(
      'dapat memilih tipe kamar dan mengubah total biaya di bottom bar',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 3000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: PackageDetailPage(package: testPackage, api: mockApi),
          ),
        );
        await tester.pumpAndSettle();

        // Default Quad
        expect(find.text('Rp 35.000.000'), findsWidgets);

        // Scroll down to Pilihan Tipe Kamar
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
        await tester.pumpAndSettle();

        // Pilih Double
        final doubleOption = find.text('Double').first;
        await tester.tap(doubleOption);
        await tester.pumpAndSettle();

        expect(find.text('Rp 40.500.000'), findsWidgets);
      },
    );

    testWidgets(
      'menampilkan data dinamis dari database (hotel, itinerary, fasilitas, inclusions)',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 4000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final dynamicPackage = TravelPackage(
          id: 2,
          name: 'Paket Umrah Reguler 12 Hari',
          slug: 'paket-umrah-reguler-12-hari',
          formattedPrice: 'Rp 28.500.000',
          startingPrice: 28500000,
          hotel: 'Hotel setara bintang 4 dekat Haram',
          airline: 'Saudi Airlines',
          meals: '3x sehari menu Indonesia',
          itineraries: [
            ItineraryDay(
              dayNumber: 1,
              title: 'Jakarta - Jeddah - Mekkah',
              description: 'Penerbangan Jakarta - Jeddah, check-in hotel.',
              meals: 'Makan Malam',
            ),
            ItineraryDay(
              dayNumber: 2,
              title: 'Ibadah Umrah Pertama',
              description: 'Melaksanakan Tawaf dan Sa\'i.',
              meals: 'Sarapan & Makan Siang',
            ),
          ],
          features: [
            PackageFeatureItem(
              title: 'Bus AC Eksklusif',
              icon: 'bus',
              description: 'Transportasi jemaah',
            ),
            PackageFeatureItem(
              title: 'Bimbingan Muthawwif',
              icon: 'mutawif',
              description: 'Pendamping bersertifikat',
            ),
          ],
          inclusions: ['Tiket Pesawat PP', 'Air Zamzam 5L'],
          exclusions: ['Pembuatan Paspor'],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: PackageDetailPage(package: dynamicPackage, api: mockApi),
          ),
        );
        await tester.pumpAndSettle();

        // Cek nama paket & specs
        expect(find.text('Paket Umrah Reguler 12 Hari'), findsWidgets);
        expect(find.text('Saudi Airlines'), findsWidgets);

        // Cek fasilitas dinamis dari features
        expect(find.text('Bus AC Eksklusif'), findsOneWidget);
        expect(find.text('Bimbingan Muthawwif'), findsOneWidget);

        // Cek hotel dinamis dari database
        expect(find.text('Hotel setara bintang 4 dekat Haram'), findsOneWidget);

        // Cek itinerary dinamis dari database
        expect(find.text('Jakarta - Jeddah - Mekkah'), findsOneWidget);
        expect(find.text('Ibadah Umrah Pertama'), findsOneWidget);
        expect(find.text('Makan: Makan Malam'), findsOneWidget);

        // Cek inclusions & exclusions dinamis
        expect(find.text('Tiket Pesawat PP'), findsOneWidget);
        expect(find.text('Air Zamzam 5L'), findsOneWidget);
        expect(find.text('Pembuatan Paspor'), findsOneWidget);
      },
    );
  });

  Future<void> fillStep1(WidgetTester tester, {String city = 'Bandung'}) async {
    await tester.enterText(
      find.byKey(const ValueKey('booking_name')),
      'Zara Anselma',
    );
    await tester.enterText(
      find.byKey(const ValueKey('booking_nik')),
      '3201010101010001',
    );
    await tester.enterText(
      find.byKey(const ValueKey('booking_passport')),
      'C1234567',
    );
    await tester.enterText(
      find.byKey(const ValueKey('booking_whatsapp')),
      '+628123456789',
    );
    await tester.enterText(
      find.byKey(const ValueKey('booking_email')),
      'zara@example.com',
    );
    await tester.enterText(find.byKey(const ValueKey('booking_city')), city);
    await tester.pump();
    await tester.tap(find.text('Lanjut ke Detail Pesanan'));
    await tester.pumpAndSettle();
  }

  group('BookingFormPage Multi-Step Tests', () {
    testWidgets(
      'Step 1 validasi data diri, kota wajib, dan WhatsApp dinormalisasi',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: BookingFormPage(package: testPackage, api: mockApi),
          ),
        );
        await tester.pumpAndSettle();

        // Kota tidak diisi otomatis.
        final cityField = tester.widget<TextField>(
          find.byKey(const ValueKey('booking_city')),
        );
        expect(cityField.controller!.text, isEmpty);
        expect(find.textContaining('Jakarta'), findsNothing);

        await tester.tap(find.text('Lanjut ke Detail Pesanan'));
        await tester.pumpAndSettle();
        expect(find.text('Nama Lengkap wajib diisi.'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('booking_name')),
          'Zara Anselma',
        );
        await tester.enterText(
          find.byKey(const ValueKey('booking_nik')),
          '123',
        );
        await tester.tap(find.text('Lanjut ke Detail Pesanan'));
        await tester.pumpAndSettle();
        expect(find.text('NIK harus 16 digit angka.'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('booking_nik')),
          '3201010101010001',
        );
        await tester.enterText(
          find.byKey(const ValueKey('booking_passport')),
          'C1234567',
        );
        await tester.enterText(
          find.byKey(const ValueKey('booking_whatsapp')),
          '+628123456789',
        );
        await tester.enterText(
          find.byKey(const ValueKey('booking_email')),
          'zara@example.com',
        );
        await tester.tap(find.text('Lanjut ke Detail Pesanan'));
        await tester.pumpAndSettle();
        expect(find.text('Kota domisili wajib diisi.'), findsOneWidget);
        expect(find.text('Lanjut ke Konfirmasi Pesanan'), findsNothing);
        final waField = tester.widget<TextField>(
          find.byKey(const ValueKey('booking_whatsapp')),
        );
        expect(waField.controller!.text, '08123456789');

        await tester.enterText(
          find.byKey(const ValueKey('booking_city')),
          'Bandung',
        );
        await tester.tap(find.text('Lanjut ke Detail Pesanan'));
        await tester.pumpAndSettle();

        expect(find.text('Jumlah Jemaah'), findsOneWidget);
        expect(find.text('Lanjut ke Konfirmasi Pesanan'), findsOneWidget);
      },
    );

    testWidgets(
      'Step 2 kalkulasi harga dan Step 3 Konfirmasi tidak membuat booking',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: BookingFormPage(package: testPackage, api: mockApi),
          ),
        );
        await tester.pumpAndSettle();

        await fillStep1(tester);

        // Default Dewasa = 2, Kamar = Quad (Rp 35 jt) -> Total Rp 70.000.000
        expect(find.text('Rp 70.000.000'), findsWidgets);

        // Lanjut ke Step 3 (Konfirmasi)
        await tester.tap(find.text('Lanjut ke Konfirmasi Pesanan'));
        await tester.pumpAndSettle();

        expect(find.text('Ringkasan Pemesanan'), findsOneWidget);
        expect(find.text('Konfirmasi & Lanjut ke Pembayaran'), findsOneWidget);
        expect(mockClient.bookingPostCount, 0);
        expect(find.text('Bayar Sekarang'), findsNothing);
        expect(find.text('Sisa Waktu'), findsNothing);
      },
    );

    testWidgets(
      'Step 3 membuat satu booking ke backend lalu masuk Step 4 Pembayaran',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          MaterialApp(
            home: BookingFormPage(package: testPackage, api: mockApi),
          ),
        );
        await tester.pumpAndSettle();

        await fillStep1(tester);
        await tester.tap(find.text('Lanjut ke Konfirmasi Pesanan'));
        await tester.pumpAndSettle();

        mockClient.authenticated = true;

        // Syarat belum dicentang -> tidak boleh POST.
        await tester.tap(find.byKey(const ValueKey('confirm_booking_button')));
        await tester.pumpAndSettle();
        expect(mockClient.bookingPostCount, 0);
        expect(
          find.text('Anda harus menyetujui Syarat & Ketentuan.'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('terms_checkbox')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('confirm_booking_button')));
        await tester.pump();
        await tester.pumpAndSettle();

        expect(mockClient.bookingPostCount, 1);
        expect(mockClient.lastPostPath, '/bookings');
        final payload = mockClient.lastPostPayload!;
        expect(payload['package_category_id'], 1);
        expect(payload['package_id'], 1);
        expect(payload['departure_group_id'], 101);
        expect(payload['room_type'], 'Quad');
        expect(payload['customer_name'], 'Zara Anselma');
        expect(payload['customer_whatsapp'], '08123456789');
        expect(payload['customer_email'], 'zara@example.com');
        expect(payload['customer_city'], 'Bandung');
        expect(payload['participants'], 2);
        expect(payload['nik'], '3201010101010001');
        expect(payload['passport_number'], 'C1234567');
        expect(payload['payment_type'], 'full');
        expect(payload['terms_accepted'], true);
        expect(payload.containsKey('special_requests'), isFalse);

        // Step 4 memakai data.id untuk GET detail, bukan membuat booking baru.
        expect(mockClient.requestedGetPaths, contains('/me/bookings/99'));
        expect(find.text('Kode Pesanan: TDI-000099'), findsOneWidget);
        expect(find.text('Tagihan Anda'), findsOneWidget);
        expect(find.text('Bayar Sekarang'), findsOneWidget);
        expect(find.text('Pemesanan Berhasil!'), findsNothing);
        expect(find.text('Dikonfirmasi'), findsNothing);

        // Pembayaran didelegasikan ke komponen yang sudah ada.
        await tester.tap(find.byKey(const ValueKey('pay_now_button')));
        await tester.pumpAndSettle();
        expect(find.text('Pembayaran Pesanan'), findsOneWidget);
        expect(mockClient.bookingPostCount, 1);
      },
    );
  });
}
