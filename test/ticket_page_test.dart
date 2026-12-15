import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/main.dart';
import 'package:mobile_project_doa_ibu/models/models.dart';
import 'package:mobile_project_doa_ibu/models/ticket_order.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/eticket_view_page.dart';
import 'package:mobile_project_doa_ibu/ui/ticket_page.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/skeleton_view.dart';
import 'package:qr_flutter/qr_flutter.dart';

Map<String, dynamic> _booking({
  int id = 55,
  String code = 'TDI-000055',
  String status = 'new',
  String statusGroup = 'active',
  String statusLabel = 'Menunggu konfirmasi admin',
  bool canCancel = true,
  String paymentStatus = 'unpaid',
  String paymentStatusLabel = 'Belum dibayar',
  Map<String, dynamic>? openOnlinePayment,
  String? qrToken,
  String? ticketNumber,
  num pricePerPerson = 30000000,
  num totalPrice = 60000000,
  num paidAmount = 0,
  num remainingAmount = 60000000,
  String paidAt = '',
  String packageName = 'Paket Uji',
  String customerName = 'Sari',
}) {
  return {
    'id': id,
    'booking_code': code,
    'status': status,
    'status_label': statusLabel,
    'status_group': statusGroup,
    'package_name': packageName,
    'customer_name': customerName,
    'participants': 2,
    'room_type': 'Quad',
    'payment_method': 'bank_transfer',
    if (paidAt.isNotEmpty) 'paid_at': paidAt,
    'can_cancel': canCancel,
    'preferred_date': '2026-12-20',
    'created_at': '2026-12-01T10:00:00Z',
    'departure_group': {
      'departure_date': '2026-12-20',
      'return_date': '2026-12-30',
      'airlines': ['Saudia'],
      'flight_numbers': ['SV 123'],
      'transit_info': 'Langsung',
    },
    'billing': {
      'price_per_person': pricePerPerson,
      'total_price': totalPrice,
      'paid_amount': paidAmount,
      'remaining_amount': remainingAmount,
      'payment_status': paymentStatus,
      'payment_status_label': paymentStatusLabel,
      'open_online_payment': openOnlinePayment,
    },
    'ticket': (qrToken != null || ticketNumber != null)
        ? {
            'ticket_number': ?ticketNumber,
            'qr_token': ?qrToken,
            'seat_number': '12A',
            'baggage_allowance': 'Bagasi 30 kg',
          }
        : null,
  };
}

String _bookingsResponse(List<Map<String, dynamic>> rows) => jsonEncode({
  'data': rows,
  'meta': {
    'current_page': 1,
    'last_page': 1,
    'per_page': 50,
    'total': rows.length,
  },
});

TravelApi _api(MockClientHandler handler) {
  final api = TravelApi(
    ApiClient(
      baseUrl: 'http://test.local/api',
      httpClient: MockClient(handler),
    ),
  );
  api.client.token = 'token-uji';
  return api;
}

void _setPhoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(414, 896);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUp(() {
    TravelApi.currentUser = null;
  });

  group('TicketPage data server', () {
    testWidgets('menampilkan status, tiket, dan billing dari server', (
      tester,
    ) async {
      _setPhoneSize(tester);
      final api = _api((request) async {
        if (request.method == 'GET' && request.url.path == '/api/me/bookings') {
          return http.Response(
            _bookingsResponse([
              _booking(
                pricePerPerson: 30000000,
                totalPrice: 60000000,
                paidAmount: 10000000,
                remainingAmount: 50000000,
                paymentStatus: 'partially_paid',
                paymentStatusLabel: 'Dibayar sebagian',
              ),
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"Unexpected"}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TicketPage(api: api)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Paket Uji'), findsWidgets);
      expect(find.text('Menunggu konfirmasi admin'), findsWidgets);
      expect(find.text('Tiket Saya'), findsWidgets);

      await tester.tap(find.text('Lihat Detail').first);
      await tester.pumpAndSettle();

      expect(find.text('Order ID #TDI-000055'), findsOneWidget);
      expect(find.text('Dibayar sebagian'), findsOneWidget);
      expect(find.text('Harga per peserta'), findsOneWidget);
      expect(find.text('Rp 30.000.000'), findsOneWidget);
      expect(find.text('Total tagihan'), findsOneWidget);
      expect(find.text('Rp 60.000.000'), findsOneWidget);
      expect(find.text('Terverifikasi dibayar'), findsOneWidget);
      expect(find.text('Rp 10.000.000'), findsOneWidget);
      expect(find.text('Sisa tagihan'), findsOneWidget);
      expect(find.text('Rp 50.000.000'), findsOneWidget);
      expect(find.text('Lunasi Sisa'), findsOneWidget);
      expect(find.text('Cek Status'), findsOneWidget);
      // Waktu bayar tidak ditampilkan untuk tagihan belum lunas.
      expect(find.text('Waktu bayar'), findsNothing);
    });

    testWidgets('tanpa sesi tidak menampilkan seed tiket lokal', (
      tester,
    ) async {
      _setPhoneSize(tester);

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TicketPage())),
      );
      await tester.pumpAndSettle();

      expect(find.text('Masuk untuk Melihat Tiket'), findsOneWidget);
      expect(find.text('981747'), findsNothing);
      expect(find.text('Jakarta - Jeddah'), findsNothing);
      expect(find.text('Zara Anselma'), findsNothing);
    });

    testWidgets('waktu bayar hanya tampil bila server mengirim paid_at', (
      tester,
    ) async {
      _setPhoneSize(tester);
      final api = _api((request) async {
        if (request.method == 'GET' && request.url.path == '/api/me/bookings') {
          return http.Response(
            _bookingsResponse([
              _booking(
                status: 'booked',
                statusGroup: 'completed',
                statusLabel: 'Terkonfirmasi',
                canCancel: false,
                paymentStatus: 'paid',
                paymentStatusLabel: 'Lunas',
                paidAmount: 60000000,
                remainingAmount: 0,
                paidAt: '2026-12-02T08:30:00Z',
              ),
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"Unexpected"}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TicketPage(
              api: api,
              initialTab: 2,
              initialTicketId: 'TDI-000055',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Waktu bayar'), findsOneWidget);
      expect(find.text('Lunas'), findsOneWidget);
      expect(find.text('Cek Status'), findsOneWidget);
      expect(find.text('Bayar / unggah bukti'), findsNothing);
    });
  });

  group('Pembatalan tersinkron', () {
    testWidgets('tombol batal disembunyikan saat masih ada pembayaran online', (
      tester,
    ) async {
      _setPhoneSize(tester);
      final calls = <String>[];
      final api = _api((request) async {
        calls.add('${request.method} ${request.url.path}');
        if (request.method == 'GET' && request.url.path == '/api/me/bookings') {
          return http.Response(
            _bookingsResponse([
              _booking(openOnlinePayment: {'id': 9, 'status': 'pending'}),
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"Unexpected"}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TicketPage(api: api, initialTicketId: 'TDI-000055'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      expect(find.text('Batalkan'), findsNothing);
      expect(find.text('Lanjutkan pembayaran'), findsOneWidget);
      expect(calls.where((c) => c.startsWith('POST ')), isEmpty);

      // Tanpa redirect_url resmi, lanjutkan pembayaran tidak membuat POST baru.
      await tester.ensureVisible(find.text('Lanjutkan pembayaran'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lanjutkan pembayaran'));
      await tester.pumpAndSettle();
      expect(calls.where((c) => c.startsWith('POST ')), isEmpty);
      expect(
        find.textContaining(
          'Tautan pembayaran yang sedang berjalan tidak valid',
        ),
        findsOneWidget,
      );
    });

    testWidgets('can_cancel=false menyembunyikan tombol batal', (tester) async {
      _setPhoneSize(tester);
      final api = _api((request) async {
        if (request.method == 'GET' && request.url.path == '/api/me/bookings') {
          return http.Response(
            _bookingsResponse([
              _booking(id: 77, code: 'TDI-000077', canCancel: false),
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"Unexpected"}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TicketPage(api: api, initialTicketId: 'TDI-000077'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
    });

    testWidgets('konfirmasi mengirim satu POST lalu memuat ulang daftar', (
      tester,
    ) async {
      _setPhoneSize(tester);
      var cancelled = false;
      var postCount = 0;
      var getCount = 0;
      final api = _api((request) async {
        if (request.method == 'GET' && request.url.path == '/api/me/bookings') {
          getCount++;
          return http.Response(
            _bookingsResponse([
              _booking(
                status: cancelled ? 'cancelled' : 'new',
                statusGroup: cancelled ? 'cancelled' : 'active',
                statusLabel: cancelled
                    ? 'Dibatalkan'
                    : 'Menunggu konfirmasi admin',
                canCancel: !cancelled,
              ),
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/me/bookings/55/cancel') {
          postCount++;
          cancelled = true;
          return http.Response(
            jsonEncode({'message': 'Pesanan berhasil dibatalkan.'}),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"Unexpected"}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TicketPage(api: api, initialTicketId: 'TDI-000055'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final initialGets = getCount;

      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Batalkan Pesanan?'), findsOneWidget);
      await tester.tap(find.text('Ya, Batalkan'));
      await tester.pumpAndSettle();

      expect(postCount, 1);
      expect(getCount, greaterThan(initialGets));
      expect(find.text('Pesanan berhasil dibatalkan.'), findsOneWidget);
    });

    testWidgets('422 menampilkan pesan aman dan menyinkronkan ulang', (
      tester,
    ) async {
      _setPhoneSize(tester);
      var postCount = 0;
      var getCount = 0;
      final api = _api((request) async {
        if (request.method == 'GET' && request.url.path == '/api/me/bookings') {
          getCount++;
          return http.Response(
            _bookingsResponse([_booking()]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/me/bookings/55/cancel') {
          postCount++;
          return http.Response(
            jsonEncode({
              'message': 'Data tidak valid.',
              'errors': {
                'booking': [
                  'Masih ada pembayaran online yang berjalan. Tunggu sampai kedaluwarsa.',
                ],
              },
            }),
            422,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"Unexpected"}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TicketPage(api: api, initialTicketId: 'TDI-000055'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final initialGets = getCount;

      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ya, Batalkan'));
      await tester.pumpAndSettle();

      expect(postCount, 1);
      expect(getCount, greaterThan(initialGets));
      expect(
        find.text(
          'Masih ada pembayaran online yang berjalan. Tunggu sampai kedaluwarsa.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('berhasil dibatalkan'), findsNothing);
    });

    testWidgets('timeout tidak mengklaim sukses dan memuat ulang data', (
      tester,
    ) async {
      _setPhoneSize(tester);
      var postCount = 0;
      var getCount = 0;
      final api = _api((request) async {
        if (request.method == 'GET' && request.url.path == '/api/me/bookings') {
          getCount++;
          return http.Response(
            _bookingsResponse([_booking()]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/api/me/bookings/55/cancel') {
          postCount++;
          throw TimeoutException('timeout');
        }
        return http.Response('{"message":"Unexpected"}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TicketPage(api: api, initialTicketId: 'TDI-000055'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final initialGets = getCount;

      await tester.tap(find.byIcon(Icons.delete_outline_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ya, Batalkan'));
      await tester.pumpAndSettle();

      expect(postCount, 1);
      expect(getCount, greaterThan(initialGets));
      expect(find.textContaining('belum dapat dipastikan'), findsOneWidget);
      expect(find.textContaining('berhasil dibatalkan'), findsNothing);
    });
  });

  group('E-tiket resmi', () {
    testWidgets('QR hanya dari qr_token server untuk status booked', (
      tester,
    ) async {
      _setPhoneSize(tester);
      const token = 'TDI-000055.hmac-signature';
      final api = _api((request) async {
        if (request.method == 'GET' && request.url.path == '/api/me/bookings') {
          return http.Response(
            _bookingsResponse([
              _booking(
                status: 'booked',
                statusGroup: 'active',
                statusLabel: 'Terkonfirmasi',
                canCancel: false,
                ticketNumber: 'TK-900',
              ),
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/bookings/55/ticket') {
          return http.Response(
            jsonEncode({
              'data': {
                'booking_id': 55,
                'booking_code': 'TDI-000055',
                'status': 'booked',
                'airlines': ['Saudia'],
                'flight_numbers': ['SV 123'],
                'transit_info': 'Langsung',
                'seat_number': '12A',
                'baggage_allowance': 'Bagasi 30 kg',
                'ticket_number': 'TK-900',
                'qr_token': token,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"Unexpected"}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TicketPage(api: api)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('E-tiket').first);
      await tester.pumpAndSettle();

      expect(find.text('E-Tiket'), findsOneWidget);
      expect(find.byKey(ETicketViewPage.qrKey), findsOneWidget);
      final view = tester.widget<ETicketViewPage>(find.byType(ETicketViewPage));
      expect(view.ticket.qrToken, token);
      expect(find.text('Tunjukkan QR resmi ini saat check-in'), findsOneWidget);
      expect(find.textContaining('No. Tiket TK-900'), findsOneWidget);
      // Tombol palsu tidak ditampilkan.
      expect(find.text('Unduh E-Tiket'), findsNothing);
      expect(find.text('Bagikan'), findsNothing);
    });

    testWidgets('QR disembunyikan bila belum booked atau token null', (
      tester,
    ) async {
      _setPhoneSize(tester);
      TicketOrder ticketFor({required String status, String? qrToken}) =>
          TicketOrder(
            id: 'TDI-000055',
            route: 'Paket Uji',
            packageName: 'Paket Uji',
            status: status,
            airline: 'Saudia',
            airlines: const ['Saudia'],
            flightNumber: 'SV 123',
            departureSchedule: '20/12/2026',
            flightRoute: '-',
            departureAirport: '-',
            arrivalAirport: '-',
            arrivalSchedule: '-',
            flightDuration: '-',
            passengerName: 'Sari',
            imageUrl: 'assets/images/Background.webp',
            statusGroup: 'active',
            qrToken: qrToken,
          );
      final base = ticketFor(status: 'new', qrToken: 'token-tetap-tersembunyi');

      await tester.pumpWidget(MaterialApp(home: ETicketViewPage(ticket: base)));
      await tester.pumpAndSettle();
      expect(find.byKey(ETicketViewPage.qrKey), findsNothing);
      expect(find.byType(QrImageView), findsNothing);
      expect(
        find.text(
          'QR check-in belum tersedia karena pemesanan belum dikonfirmasi.',
        ),
        findsOneWidget,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ETicketViewPage(ticket: ticketFor(status: 'booked')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ETicketViewPage.qrKey), findsNothing);
      expect(find.byType(QrImageView), findsNothing);
      expect(
        find.text('QR resmi belum diterbitkan untuk pesanan ini.'),
        findsOneWidget,
      );
    });

    testWidgets('riwayat order membuka kembali booking lama', (tester) async {
      _setPhoneSize(tester);
      var ticketCalls = 0;
      final api = _api((request) async {
        if (request.method == 'GET' && request.url.path == '/api/me/bookings') {
          return http.Response(
            _bookingsResponse([
              _booking(
                status: 'cancelled',
                statusGroup: 'cancelled',
                statusLabel: 'Dibatalkan',
                canCancel: false,
                packageName: 'Paket Riwayat',
              ),
            ]),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        if (request.method == 'GET' &&
            request.url.path == '/api/bookings/55/ticket') {
          ticketCalls++;
          return http.Response(
            jsonEncode({
              'data': {
                'booking_id': 55,
                'booking_code': 'TDI-000055',
                'status': 'cancelled',
                'airlines': const [],
                'flight_numbers': const [],
                'ticket_number': null,
                'qr_token': null,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('{"message":"Unexpected"}', 404);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TicketPage(api: api)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Riwayat Order'));
      await tester.pumpAndSettle();
      expect(find.text('Paket Riwayat'), findsWidgets);
      expect(find.text('Dibatalkan'), findsWidgets);

      await tester.tap(find.text('Paket Riwayat').first);
      await tester.pumpAndSettle();
      expect(ticketCalls, 1);
      expect(find.text('E-Tiket'), findsOneWidget);
      expect(find.byType(QrImageView), findsNothing);
    });
  });

  group('Isolasi akun', () {
    testWidgets(
      'ganti akun membersihkan tiket akun lama lalu memuat akun baru',
      (tester) async {
        _setPhoneSize(tester);
        TravelApi.currentUser = AppUser(
          id: 1,
          name: 'Akun Satu',
          email: 'satu@test.local',
          isAdmin: false,
        );
        final api = _api((request) async {
          if (request.method == 'GET' &&
              request.url.path == '/api/me/bookings') {
            final userId = TravelApi.userNotifier.value?.id;
            if (userId == 1) {
              return http.Response(
                _bookingsResponse([
                  _booking(
                    id: 11,
                    code: 'TDI-000011',
                    packageName: 'Paket Akun Satu',
                  ),
                ]),
                200,
                headers: {'content-type': 'application/json'},
              );
            }
            if (userId == 2) {
              return http.Response(
                _bookingsResponse([
                  _booking(
                    id: 22,
                    code: 'TDI-000022',
                    packageName: 'Paket Akun Dua',
                  ),
                ]),
                200,
                headers: {'content-type': 'application/json'},
              );
            }
            return http.Response('{"message":"Unauthenticated."}', 401);
          }
          return http.Response('{"message":"Unexpected"}', 404);
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: TicketPage(api: api)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Paket Akun Satu'), findsWidgets);
        expect(find.text('Paket Akun Dua'), findsNothing);

        TravelApi.currentUser = AppUser(
          id: 2,
          name: 'Akun Dua',
          email: 'dua@test.local',
          isAdmin: false,
        );
        await tester.pumpAndSettle();
        expect(find.text('Paket Akun Dua'), findsWidgets);
        expect(find.text('Paket Akun Satu'), findsNothing);

        api.client.token = null;
        TravelApi.currentUser = null;
        await tester.pumpAndSettle();
        expect(find.text('Paket Akun Dua'), findsNothing);
        expect(find.text('Masuk untuk Melihat Tiket'), findsOneWidget);
      },
    );
  });

  group('Widget lain', () {
    testWidgets('menampilkan skeleton loading saat isLoading = true', (
      tester,
    ) async {
      _setPhoneSize(tester);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TicketPage(isLoading: true))),
      );
      await tester.pump();
      expect(find.byType(SkeletonBox), findsWidgets);
    });

    testWidgets('integrasi MainScreen dengan 4 item tab bottom navbar', (
      tester,
    ) async {
      _setPhoneSize(tester);
      final api = _api((request) async {
        return http.Response(
          _bookingsResponse([]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      await tester.pumpWidget(MaterialApp(home: MainScreen(api: api)));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.confirmation_num_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(TicketPage), findsOneWidget);
      expect(find.text('Tiket Saya'), findsWidgets);
    });
  });
}
