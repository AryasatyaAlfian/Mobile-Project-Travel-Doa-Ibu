import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/models/ticket_order.dart' hide formatRupiah;
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/ticket_page.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/order_payment_dialog.dart';

typedef SyncHandler = FutureOr<Map<String, dynamic>> Function(String orderId);

class _WireServer {
  Map<String, dynamic> info = {};
  List<Map<String, dynamic>> bookings = [];
  SyncHandler? onSync;
  final List<String> requests = [];
  final List<Map<String, dynamic>> postBodies = [];
  final Map<String, int> syncCalls = {};

  late final TravelApi api = TravelApi(
    ApiClient(
      baseUrl: 'http://test.local/api',
      httpClient: MockClient(_handle),
    ),
  )..client.token = 'token-uji';

  http.Response _json(int status, Map<String, dynamic> body) => http.Response(
        jsonEncode(body),
        status,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;
    requests.add('${request.method} $path');
    if (request.method == 'GET' && path.endsWith('/payment-info')) {
      return _json(200, {'data': info});
    }
    if (request.method == 'GET' && path.endsWith('/me/bookings')) {
      return _json(200, {
        'data': bookings,
        'meta': {
          'current_page': 1,
          'last_page': 1,
          'per_page': 50,
          'total': bookings.length,
        },
      });
    }
    if (request.method == 'GET' &&
        RegExp(r'/me/bookings/\d+/payments$').hasMatch(path)) {
      return _json(200, {'data': <Map<String, dynamic>>[]});
    }
    if (request.method == 'POST' && path.endsWith('/online-payments')) {
      final body =
          Map<String, dynamic>.from(jsonDecode(request.body) as Map);
      postBodies.add(body);
      final purpose = body['purpose']?.toString() ?? 'full';
      return _json(201, {
        'data': _onlinePaymentJson(
          orderId: 'ORD-NEW',
          purpose: purpose,
          amount: purpose == 'dp' ? 500000 : 750000,
        ),
      });
    }
    final syncMatch = RegExp(r'/me/online-payments/([^/]+)$').firstMatch(path);
    if (request.method == 'GET' && syncMatch != null) {
      final orderId = Uri.decodeComponent(syncMatch.group(1)!);
      syncCalls[orderId] = (syncCalls[orderId] ?? 0) + 1;
      final body = onSync == null
          ? {
              'data': _onlinePaymentJson(orderId: orderId),
              'synced': true,
            }
          : await onSync!(orderId);
      return _json(200, body);
    }
    return _json(200, {'data': <String, dynamic>{}});
  }
}

Map<String, dynamic> _paymentInfo({int dpPerPerson = 250000}) => {
      'online_payment_available': true,
      'manual_payment_available': false,
      'bank_accounts': <Map<String, dynamic>>[],
      'qris': null,
      'instructions': '',
      'accepted_methods': <String>[],
      'down_payment': dpPerPerson > 0
          ? {'amount_per_person': dpPerPerson}
          : null,
      'installment': {'available': false, 'note': null},
      'midtrans': {
        'client_key': 'Mid-client-UJI',
        'is_production': false,
        'snap_js_url': '',
      },
    };

Map<String, dynamic> _onlinePaymentJson({
  String orderId = 'ORD-OPEN',
  int bookingId = 7,
  String purpose = 'full',
  num amount = 60000000,
  String status = 'pending',
  String statusLabel = 'Menunggu pembayaran',
  Map<String, dynamic>? paymentDetails,
  String redirectUrl =
      'https://app.sandbox.midtrans.com/snap/v4/redirection/abc',
  bool isProduction = false,
}) =>
    {
      'id': 9,
      'booking_id': bookingId,
      'order_id': orderId,
      'purpose': purpose,
      'amount': amount,
      'status': status,
      'status_label': statusLabel,
      'payment_type': 'bank_transfer',
      'payment_type_label': 'Virtual Account',
      'payment_details': paymentDetails,
      'snap_token': 'snap-token',
      'redirect_url': redirectUrl,
      'client_key': 'Mid-client-UJI',
      'is_production': isProduction,
      'expires_at': '2099-12-16T10:00:00+07:00',
      'paid_at': null,
      'created_at': '2026-12-15T10:00:00+07:00',
    };

Map<String, dynamic> _booking({
  int id = 55,
  String code = 'TDI-000055',
  String status = 'new',
  String statusGroup = 'active',
  String statusLabel = 'Menunggu konfirmasi admin',
  bool canCancel = true,
  String paymentStatus = 'unpaid',
  String paymentStatusLabel = 'Belum dibayar',
  num pricePerPerson = 30000000,
  num totalPrice = 60000000,
  num paidAmount = 0,
  num remainingAmount = 60000000,
  Map<String, dynamic>? openOnlinePayment,
}) =>
    {
      'id': id,
      'booking_code': code,
      'status': status,
      'status_label': statusLabel,
      'status_group': statusGroup,
      'package_name': 'Paket Uji',
      'customer_name': 'Sari',
      'participants': 2,
      'room_type': 'Quad',
      'payment_method': 'bank_transfer',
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
      'ticket': null,
    };

TicketOrder _dialogTicket({
  double? amountDue = 750000,
  double paidAmount = 0,
  int? participants = 2,
  String? paymentStatus = 'unpaid',
}) =>
    TicketOrder(
      id: 'TDI-20261215-001',
      route: 'Paket Umrah',
      packageName: 'Paket Umrah',
      status: 'new',
      airline: 'Garuda',
      flightNumber: '-',
      departureSchedule: '-',
      flightRoute: '-',
      departureAirport: '-',
      arrivalAirport: '-',
      arrivalSchedule: '-',
      flightDuration: '-',
      passengerName: 'Ahmad Dahlan',
      imageUrl: 'assets/images/Background.webp',
      backendBookingId: 7,
      paymentStatus: paymentStatus,
      paymentStatusLabel: 'Menunggu Pembayaran',
      amountDue: amountDue,
      paidAmount: paidAmount,
      participantCount: participants,
    );

void _setSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(520, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _pumpDialog(WidgetTester tester, _WireServer server,
    {TicketOrder? ticket}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: OrderPaymentDialog(
          api: server.api,
          ticket: ticket ?? _dialogTicket(),
          onUpdated: () async {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpTicketDetail(WidgetTester tester, _WireServer server) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: TicketPage(
          api: server.api,
          initialTicketId: 'TDI-000055',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late _WireServer server;
  String? copiedText;
  final launchedUrls = <String>[];

  setUp(() {
    server = _WireServer();
    copiedText = null;
    launchedUrls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copiedText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        if (call.method == 'launch') {
          final args = Map<String, dynamic>.from(call.arguments as Map);
          launchedUrls.add(args['url']?.toString() ?? '');
          return true;
        }
        if (call.method == 'canLaunch' || call.method == 'supportsMode') {
          return true;
        }
        return true;
      },
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      null,
    );
  });

  testWidgets('dialog pembayaran mengirim purpose dp dengan nominal DP server',
      (tester) async {
    _setSize(tester);
    server.info = _paymentInfo(dpPerPerson: 250000);

    await _pumpDialog(tester, server);

    expect(find.byKey(const Key('payment-method-online')), findsOneWidget);
    expect(find.byKey(const Key('payment-purpose-dp')), findsOneWidget);
    expect(find.text('Bayar DP · Rp 500.000'), findsOneWidget);
    expect(find.text('Bayar Lunas · Rp 750.000'), findsOneWidget);

    await _tapKey(tester, 'payment-purpose-dp');
    await _tapKey(tester, 'payment-continue');

    expect(server.postBodies.length, 1);
    expect(server.postBodies.single, {'purpose': 'dp'});
    expect(server.postBodies.single.keys.toList(), ['purpose']);
    expect(server.postBodies.single.containsKey('amount'), isFalse);
  });

  testWidgets('nominal DP dibatasi sisa tagihan bila DP x peserta melebihi sisa',
      (tester) async {
    _setSize(tester);
    server.info = _paymentInfo(dpPerPerson: 250000);

    await _pumpDialog(
      tester,
      server,
      ticket: _dialogTicket(amountDue: 450000, participants: 2),
    );

    expect(find.text('Bayar DP · Rp 450.000'), findsOneWidget);
    await _tapKey(tester, 'payment-purpose-dp');
    await _tapKey(tester, 'payment-continue');
    expect(server.postBodies.single, {'purpose': 'dp'});
  });

  testWidgets('tanpa down_payment.amount_per_person dialog tidak menawarkan DP',
      (tester) async {
    _setSize(tester);
    server.info = _paymentInfo(dpPerPerson: 0);

    await _pumpDialog(tester, server);

    expect(find.byKey(const Key('payment-purpose-dp')), findsNothing);
    expect(find.byKey(const Key('payment-purpose-full')), findsNothing);

    await _tapKey(tester, 'payment-continue');
    expect(server.postBodies.single, {'purpose': 'full'});
  });

  testWidgets(
      'layar Tiket memanggil syncOnlinePayment; synced=false mempertahankan status + Cek Lagi',
      (tester) async {
    _setSize(tester);
    final open = _onlinePaymentJson(
      orderId: 'ORD-OPEN',
      status: 'pending',
      statusLabel: 'Menunggu pembayaran',
      paymentDetails: {
        'va_numbers': [
          {'bank': 'bca', 'va_number': '00998877'},
        ],
      },
    );
    server.bookings = [_booking(openOnlinePayment: open)];
    server.onSync = (orderId) async => {
          'data': _onlinePaymentJson(
            orderId: orderId,
            status: 'pending',
            statusLabel: 'Menunggu pembayaran',
            paymentDetails: {
              'va_numbers': [
                {'bank': 'bca', 'va_number': '00998877'},
              ],
            },
          ),
          'message': 'Status pembayaran belum dapat diperiksa.',
          'synced': false,
        };

    await _pumpTicketDetail(tester, server);

    expect(server.syncCalls['ORD-OPEN'], 1);
    expect(find.text('Menunggu pembayaran'), findsOneWidget);
    expect(find.text('00998877'), findsOneWidget);
    expect(find.text('Status terbaru belum dapat diperiksa'), findsOneWidget);
    expect(find.byKey(const Key('payment-sync-retry')), findsOneWidget);
    expect(find.text('Cek Lagi'), findsOneWidget);

    // Tombol Cek Status memicu GET /me/online-payments/{order_id}.
    await _tapKey(tester, 'payment-check-status');
    expect(server.syncCalls['ORD-OPEN'], 2);
    expect(find.text('Status terbaru belum dapat diperiksa'), findsWidgets);

    // Kembali dari checkout / app resume memicu sinkronisasi ulang.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(server.syncCalls['ORD-OPEN'], 3);
    expect(find.text('Status terbaru belum dapat diperiksa'), findsWidgets);

    // Cek Lagi hanya mengulang sinkronisasi order tersebut.
    await _tapKey(tester, 'payment-sync-retry');
    expect(server.syncCalls['ORD-OPEN'], 4);
    expect(server.postBodies, isEmpty);
  });

  testWidgets(
      'kartu pembayaran merender VA/kode bayar apa adanya dan tombol Salin',
      (tester) async {
    _setSize(tester);
    final details = <String, dynamic>{
      'va_numbers': [
        {'bank': 'bca', 'va_number': '00998877'},
        {'bank': 'mandiri', 'va_number': '00887766'},
      ],
      'permata_va_number': '0011223344',
      'biller_code': '70001',
      'bill_key': '000123456789',
      'payment_code': '0987654321',
      'store': 'INDOMARET',
    };
    final open = _onlinePaymentJson(
      orderId: 'ORD-VA',
      paymentDetails: details,
    );
    server.bookings = [_booking(openOnlinePayment: open)];
    server.onSync = (orderId) async => {
          'data': _onlinePaymentJson(
            orderId: orderId,
            paymentDetails: details,
          ),
          'synced': true,
        };

    await _pumpTicketDetail(tester, server);

    expect(find.text('VA BCA'), findsOneWidget);
    expect(find.text('00998877'), findsOneWidget);
    expect(find.text('VA MANDIRI'), findsOneWidget);
    expect(find.text('00887766'), findsOneWidget);
    expect(find.text('VA Permata'), findsOneWidget);
    expect(find.text('0011223344'), findsOneWidget);
    expect(find.text('Kode Biller'), findsOneWidget);
    expect(find.text('70001'), findsOneWidget);
    expect(find.text('Nomor Bill Key'), findsOneWidget);
    expect(find.text('000123456789'), findsOneWidget);
    expect(find.text('Kode Pembayaran'), findsOneWidget);
    expect(find.text('0987654321'), findsOneWidget);
    expect(find.text('Store'), findsOneWidget);
    expect(find.text('INDOMARET'), findsOneWidget);

    await _tapKey(tester, 'payment-detail-copy-0');
    expect(copiedText, '00998877');
    await _tapKey(tester, 'payment-detail-copy-4');
    expect(copiedText, '000123456789');
    await _tapKey(tester, 'payment-detail-copy-5');
    expect(copiedText, '0987654321');
    expect(server.postBodies, isEmpty);
  });

  testWidgets('status final menghentikan instruksi dan menyembunyikan VA',
      (tester) async {
    _setSize(tester);
    final details = {
      'va_numbers': [
        {'bank': 'bca', 'va_number': '00998877'},
      ],
    };
    final expired = _onlinePaymentJson(
      orderId: 'ORD-FINAL',
      status: 'expired',
      statusLabel: 'Kedaluwarsa',
      paymentDetails: details,
    );
    server.bookings = [_booking(openOnlinePayment: expired)];
    server.onSync = (orderId) async => {
          'data': _onlinePaymentJson(
            orderId: orderId,
            status: 'expired',
            statusLabel: 'Kedaluwarsa',
            paymentDetails: details,
          ),
          'synced': true,
        };

    await _pumpTicketDetail(tester, server);

    expect(find.text('Kedaluwarsa'), findsWidgets);
    expect(find.byKey(const Key('payment-online-final-note')), findsOneWidget);
    expect(find.textContaining('Masih ada tagihan online'), findsNothing);
    expect(find.text('00998877'), findsNothing);
    expect(find.byKey(const Key('payment-detail-copy-0')), findsNothing);
    expect(find.text('Lanjutkan pembayaran'), findsNothing);
    expect(server.postBodies, isEmpty);
  });

  testWidgets(
      'Lanjutkan pembayaran memakai redirect_url billing yang tervalidasi tanpa POST',
      (tester) async {
    _setSize(tester);
    const redirect =
        'https://app.sandbox.midtrans.com/snap/v4/redirection/keep-order-1';
    final open = _onlinePaymentJson(
      orderId: 'ORD-KEEP',
      status: 'pending',
      redirectUrl: redirect,
    );
    server.bookings = [_booking(openOnlinePayment: open)];
    server.onSync = (orderId) async => {
          'data': _onlinePaymentJson(
            orderId: orderId,
            status: 'pending',
            redirectUrl: redirect,
          ),
          'synced': true,
        };

    await _pumpTicketDetail(tester, server);

    expect(find.text('Lanjutkan pembayaran'), findsOneWidget);
    await _tapKey(tester, 'payment-action-button');

    expect(launchedUrls, [redirect]);
    expect(server.postBodies, isEmpty);
    expect(server.requests.where((entry) => entry.startsWith('POST ')), isEmpty);
  });
}
