import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/models/payment_models.dart';
import 'package:mobile_project_doa_ibu/models/ticket_order.dart' hide formatRupiah;
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/payment_manual/manual_payment_form.dart';
import 'package:mobile_project_doa_ibu/ui/payment_manual/payment_manual_core.dart';
import 'package:mobile_project_doa_ibu/ui/payment_manual/qris_payment_page.dart';
import 'package:mobile_project_doa_ibu/ui/profile_bank_transfer_qris_page.dart';
import 'package:mobile_project_doa_ibu/ui/widgets/order_payment_dialog.dart';

/// PNG 4x4 valid untuk pengujian gambar QRIS / pratinjau bukti.
final List<int> _testPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAYAAACp8Z5+AAAAD0lEQVR4nGP4jwYYSBcAAHg8P8FY7imoAAAAAElFTkSuQmCC',
);

class _TestImageHttpOverrides extends HttpOverrides {
  static final List<String> requested = [];
  static _PaymentMockServer? server;

  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

class _FakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _FakeHttpClientRequest('GET', url);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeHttpClientRequest(method, url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest(this.method, this.url);

  @override
  final String method;

  final Uri url;

  final List<int> _body = [];

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  bool persistentConnection = true;

  @override
  int contentLength = -1;

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  void add(List<int> data) {
    _body.addAll(data);
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      _body.addAll(chunk);
    }
  }

  @override
  Future<void> flush() async {}

  @override
  Future<HttpClientResponse> close() async {
    final mockServer = _TestImageHttpOverrides.server;
    if (method != 'GET' && mockServer != null) {
      final request = http.Request(method, url)..bodyBytes = _body;
      final response = await mockServer.handleRaw(request);
      return _FakeHttpClientResponse(
        response.statusCode,
        response.bodyBytes,
        headers: response.headers,
      );
    }
    _TestImageHttpOverrides.requested.add(url.toString());
    final fail = url.path.contains('fail');
    return _FakeHttpClientResponse(
      fail ? 404 : 200,
      fail ? const <int>[] : _testPng,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpHeaders implements HttpHeaders {
  _FakeHttpHeaders([Map<String, String>? values])
    : _values = {...?values};

  final Map<String, String> _values;

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name] = '$value';
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _values[name] = '$value';
  }

  @override
  void forEach(void Function(String name, List<String> values) f) {
    _values.forEach((key, value) => f(key, <String>[value]));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeHttpClientResponse(
    this.statusCode,
    this.body, {
    Map<String, String>? headers,
  }) : headers = _FakeHttpHeaders(headers);

  @override
  final int statusCode;
  final List<int> body;

  @override
  final HttpHeaders headers;

  @override
  int get contentLength => body.length;

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => true;

  @override
  String get reasonPhrase => '';

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable(<List<int>>[body]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _PaymentMockServer {
  Map<String, dynamic> info = {};
  List<Map<String, dynamic>> history = [];
  bool failHistory = false;
  int postStatus = 201;
  Map<String, dynamic>? postErrorBody;
  Completer<void>? postGate;
  final List<String> requests = [];
  final List<String> postBodies = [];

  late final TravelApi api = TravelApi(
    ApiClient(
      baseUrl: 'http://test.local/api',
      httpClient: MockClient(_handle),
    ),
  );

  http.Response _json(int status, Map<String, dynamic> body) =>
      http.Response(
        jsonEncode(body),
        status,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );

  String _decodeBody(http.Request request) =>
      latin1.decode(request.bodyBytes, allowInvalid: true);

  Future<http.Response> handleRaw(http.Request request) => _handle(request);

  Future<http.Response> _handle(http.Request request) async {
    final path = request.url.path;
    requests.add('${request.method} $path');
    if (request.method == 'GET' && path.endsWith('/payment-info')) {
      return _json(200, {'data': info});
    }
    final paymentPath = RegExp(r'/me/bookings/(\d+)/payments$');
    if (paymentPath.hasMatch(path)) {
      if (request.method == 'GET') {
        if (failHistory) {
          return _json(500, {'message': 'Server gagal.'});
        }
        return _json(200, {'data': history});
      }
      if (request.method == 'POST') {
        final body = _decodeBody(request);
        postBodies.add(body);
        if (postGate != null) await postGate!.future;
        if (postStatus == 201) {
          final method = _multipartField(body, 'method') ?? 'qris';
          final amount = int.tryParse(_multipartField(body, 'amount') ?? '') ?? 0;
          history = [
            {
              'id': 99,
              'booking_id': 7,
              'method': method,
              'method_label': method == 'qris' ? 'QRIS' : 'Transfer bank',
              'bank_name': _multipartField(body, 'bank_name'),
              'sender_name': _multipartField(body, 'sender_name'),
              'amount': amount,
              'transferred_at': _multipartField(body, 'transferred_at'),
              'status': 'pending',
              'status_label': 'Menunggu verifikasi admin',
              'admin_note': null,
            },
            ...history,
          ];
          return _json(201, {
            'message':
                'Bukti pembayaran terkirim dan menunggu verifikasi admin.',
            'data': {
              'id': 99,
              'status': 'pending',
              'status_label': 'Menunggu verifikasi admin',
            },
          });
        }
        return _json(postStatus, postErrorBody ?? {'message': 'Gagal'});
      }
    }
    if (request.method == 'POST' && path.endsWith('/online-payments')) {
      return _json(201, {
        'data': {
          'booking_id': 7,
          'order_id': 'ORD-1',
          'purpose': 'full',
          'amount': 750000,
          'redirect_url':
              'https://app.sandbox.midtrans.com/snap/v4/redirection/abc',
        },
      });
    }
    return _json(200, {'data': {}});
  }
}

String? _multipartField(String body, String name) {
  final match = RegExp(
    'name="$name"\\r\\n\\r\\n([^\\r\\n]*)',
  ).firstMatch(body);
  return match?.group(1);
}

Map<String, dynamic> _info({
  bool online = false,
  bool manual = true,
  List<Map<String, dynamic>>? banks,
  Map<String, dynamic>? qris,
  String instructions = 'Cantumkan kode pesanan pada berita transfer.',
  List<String>? methods = const ['bank_transfer', 'qris'],
}) {
  return {
    'online_payment_available': online,
    'manual_payment_available': manual,
    'bank_accounts':
        banks ??
        [
          {
            'bank': 'BCA',
            'account_number': '001234567890',
            'account_holder': 'PT Travel Doa Ibu',
          },
        ],
    'qris': qris,
    'instructions': instructions,
    'accepted_methods': methods,
  };
}

Map<String, dynamic> _qrisJson({
  String url = 'https://images.test/qris.png',
  String? merchant,
}) => {
  'image_url': url,
  'merchant_name': ?merchant,
};

TicketOrder _ticket({
  double? amountDue = 750000,
  String id = 'TDI-20261215-001',
  String? paymentStatus = 'unpaid',
  String? paymentStatusLabel = 'Menunggu Pembayaran',
}) {
  return TicketOrder(
    id: id,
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
    paymentStatusLabel: paymentStatusLabel,
    amountDue: amountDue,
    paidAmount: 0,
    participantCount: 2,
  );
}

ManualPaymentOptions _options({
  bool online = false,
  bool manual = true,
  List<Map<String, dynamic>>? banks,
  Map<String, dynamic>? qris,
  List<String>? methods = const ['bank_transfer', 'qris'],
}) => ManualPaymentOptions.fromMap(
  _info(
    online: online,
    manual: manual,
    banks: banks,
    qris: qris,
    methods: methods,
  ),
);

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pump();
}

Future<void> _enterKey(WidgetTester tester, String key, String text) async {
  final finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.enterText(finder, text);
  await tester.pump();
}

/// Submit form: izinkan I/O berkas nyata (`MultipartFile.fromPath`) selesai
/// sebelum memeriksa hasil.
Future<void> _submitForm(WidgetTester tester) async {
  final finder = find.byKey(const Key('manual-submit'));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  final onPressed = tester.widget<FilledButton>(finder).onPressed;
  if (onPressed == null) return;
  // Jalankan handler di zona async nyata agar File I/O multipart selesai.
  await tester.runAsync(() async {
    onPressed();
    await Future<void>.delayed(const Duration(milliseconds: 160));
  });
  await tester.pumpAndSettle();
}

void _testWidgets(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (tester) async {
    tester.view.physicalSize = const Size(520, 1700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await body(tester);
  });
}

void main() {
  late _TestImageHttpOverrides imageOverrides;
  late _PaymentMockServer server;
  late Directory tempDir;
  late String proofPath;
  String? copiedText;

  setUp(() async {
    imageOverrides = _TestImageHttpOverrides();
    HttpOverrides.global = imageOverrides;
    _TestImageHttpOverrides.requested.clear();
    server = _PaymentMockServer();
    _TestImageHttpOverrides.server = server;
    tempDir = await Directory.systemTemp.createTemp('payment_manual_test_');
    final file = File('${tempDir.path}/bukti.png');
    await file.writeAsBytes(_testPng);
    proofPath = file.path;
    copiedText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
            return null;
          }
          return null;
        });
  });

  tearDown(() async {
    _TestImageHttpOverrides.server = null;
    HttpOverrides.global = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    try {
      if (tempDir.existsSync()) await tempDir.delete(recursive: true);
    } catch (_) {
      // Windows dapat menahan handle berkas pratinjau; abaikan pembersihan.
    }
  });

  ProofFile proofFile({
    String name = 'bukti.png',
    int? sizeBytes,
  }) => ProofFile(
    name: name,
    path: proofPath,
    sizeBytes: sizeBytes ?? _testPng.length,
  );

  group('Aturan pembayaran manual', () {
    test('manual true karena bank saja tidak membuat QRIS ditawarkan', () {
      final options = _options(banks: [
        {
          'bank': 'BCA',
          'account_number': '001234567890',
          'account_holder': 'PT Travel Doa Ibu',
        },
      ], qris: null);
      expect(options.manualPaymentAvailable, isTrue);
      expect(options.bankTransferAvailable, isTrue);
      expect(options.qris, isNull);
      expect(options.qrisConfigured, isFalse);
      expect(options.hasAnyManual, isTrue);

      final noQrisChannel = _options(
        qris: _qrisJson(),
        methods: const ['bank_transfer'],
      );
      expect(noQrisChannel.qrisConfigured, isFalse);

      final manualOff = _options(manual: false, qris: _qrisJson());
      expect(manualOff.qrisConfigured, isFalse);
    });

    test('URL QRIS relatif/kosong ditolak, merchant hanya dari data server', () {
      expect(isValidQrisImageUrl('/storage/qris.png'), isFalse);
      expect(isValidQrisImageUrl(''), isFalse);
      expect(isValidQrisImageUrl('https://images.test/qris.png'), isTrue);
      final withMerchant = _options(
        qris: _qrisJson(merchant: 'PT Doa Ibu Wisata'),
      );
      expect(withMerchant.merchantName, 'PT Doa Ibu Wisata');
      final withoutMerchant = _options(qris: _qrisJson());
      expect(withoutMerchant.merchantName, isNull);
    });

    test('hanya rekening lengkap yang dipakai, nol depan dipertahankan', () {
      final options = _options(
        qris: null,
        banks: [
          {
            'bank': 'BCA',
            'account_number': '001234567890',
            'account_holder': 'PT Travel Doa Ibu',
          },
          {'bank': 'BNI', 'account_number': '0987654321'},
          {'bank': 'Mandiri', 'account_number': '', 'account_holder': 'X'},
          {'bank': '', 'account_number': '123456', 'account_holder': 'X'},
        ],
      );
      expect(options.bankAccounts, hasLength(1));
      expect(options.bankAccounts.single.bank, 'BCA');
      expect(options.bankAccounts.single.accountNumber, '001234567890');
    });

    test('batas QRIS Rp10.000.000 tepat di batas dan di atasnya', () {
      final options = _options(qris: _qrisJson());
      expect(options.qrisAvailableFor(10000000), isTrue);
      expect(options.qrisAvailableFor(10000001), isFalse);
      expect(options.qrisBlockedByLimit(10000001), isTrue);
      expect(options.qrisBlockedByLimit(10000000), isFalse);
      expect(options.qrisAvailableFor(0), isFalse);
    });

    test('format rupiah Indonesia', () {
      expect(formatRupiah(750000), 'Rp 750.000');
      expect(formatRupiah(10000000), 'Rp 10.000.000');
      expect(formatRupiah(999999999999), 'Rp 999.999.999.999');
      expect(plainRupiah(750000), '750000');
    });

    test('validasi nominal 1.000 sampai 999.999.999.999', () {
      expect(validateManualAmount('1000').value, 1000);
      expect(validateManualAmount('1.500.000').value, 1500000);
      expect(validateManualAmount('999999999999').value, 999999999999);
      expect(validateManualAmount('999').error, contains('minimal Rp 1.000'));
      expect(
        validateManualAmount('1000000000000').error,
        contains('melebihi batas maksimum'),
      );
      expect(validateManualAmount('').error, isNotNull);
      expect(validateManualAmount('12abc').error, isNotNull);
    });

    test('validasi tanggal YYYY-MM-DD, bukan masa depan, <= 1 tahun', () {
      final now = DateTime(2026, 12, 15);
      expect(validateTransferredAt('2026-12-15', now: now), isNull);
      expect(validateTransferredAt('2025-12-16', now: now), isNull);
      expect(
        validateTransferredAt('2026-12-16', now: now),
        'Tanggal transfer tidak boleh di masa depan.',
      );
      expect(
        validateTransferredAt('2025-12-15', now: now),
        'Tanggal transfer tidak boleh lebih dari satu tahun lalu.',
      );
      expect(
        validateTransferredAt('15-12-2026', now: now),
        contains('YYYY-MM-DD'),
      );
      expect(validateTransferredAt('2026-02-31', now: now), isNotNull);
    });

    test('validasi ukuran/tipe bukti dan nama pengirim', () {
      expect(validateProofFile(null), isNotNull);
      expect(
        validateProofFile(proofFile(sizeBytes: 10240 * 1024)),
        isNull,
      );
      expect(
        validateProofFile(proofFile(sizeBytes: 10241 * 1024)),
        contains('10.240 KB'),
      );
      expect(validateProofFile(proofFile(name: 'bukti.pdf')), isNull);
      expect(validateProofFile(proofFile(name: 'bukti.gif')), contains('JPG'));
      expect(validateProofFile(proofFile(sizeBytes: 0)), isNotNull);
      expect(validateSenderName('a' * 100), isNull);
      expect(validateSenderName('a' * 101), contains('100'));
    });

    test('pesan error ApiException dipetakan aman', () {
      expect(
        manualPaymentErrorMessage(ApiException('x', statusCode: 503)),
        'Layanan pembayaran tidak dapat dihubungi.',
      );
      expect(
        manualPaymentErrorMessage(ApiException('x', statusCode: 401)),
        contains('Sesi berakhir'),
      );
      expect(
        manualPaymentErrorMessage(
          ApiException(
            'Data tidak valid.',
            statusCode: 422,
            errors: const {
              'amount': ['Jumlah transfer minimal Rp 1.000.'],
            },
          ),
        ),
        'Jumlah transfer minimal Rp 1.000.',
      );
    });
  });

  group('Dialog pembayaran', () {
    _testWidgets('manual true karena rekening saja: QRIS tidak ditawarkan', (
      tester,
    ) async {
      server.info = _info(online: false, manual: true, qris: null);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderPaymentDialog(
              api: server.api,
              ticket: _ticket(),
              onUpdated: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('payment-method-qris')), findsNothing);
      expect(find.byKey(const Key('payment-method-bank')), findsOneWidget);
      expect(find.byKey(const Key('payment-method-online')), findsNothing);
      expect(find.text('Transfer Bank'), findsOneWidget);
      expect(find.text('Unggah Bukti'), findsOneWidget);
      expect(find.text('QRIS'), findsNothing);
    });

    _testWidgets(
      'manual true tanpa rekening lengkap dan tanpa QRIS: dijelaskan, bukan bank fiktif',
      (tester) async {
        server.info = _info(
          online: false,
          manual: true,
          qris: null,
          banks: [
            {'bank': 'BCA', 'account_number': '12345'},
          ],
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OrderPaymentDialog(
                api: server.api,
                ticket: _ticket(),
                onUpdated: () async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('payment-no-methods')), findsOneWidget);
        expect(
          find.text('Pembayaran manual belum dikonfigurasi admin.'),
          findsOneWidget,
        );
        expect(find.byKey(const Key('payment-method-bank')), findsNothing);
        expect(
          tester.widget<FilledButton>(find.byKey(const Key('payment-continue'))).onPressed,
          isNull,
        );
      },
    );

    _testWidgets(
      'memilih QRIS lalu Bayar Sekarang membuka Pembayaran QRIS tanpa memanggil Snap',
      (tester) async {
        server.info = _info(
          online: true,
          manual: true,
          qris: _qrisJson(merchant: 'PT Doa Ibu Wisata'),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OrderPaymentDialog(
                api: server.api,
                ticket: _ticket(),
                onUpdated: () async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('payment-method-online')), findsOneWidget);
        expect(find.byKey(const Key('payment-method-qris')), findsOneWidget);
        expect(find.byKey(const Key('payment-method-bank')), findsOneWidget);

        await _tapKey(tester, 'payment-method-qris');
        await tester.pumpAndSettle();
        expect(find.text('Bayar Sekarang'), findsOneWidget);
        await _tapKey(tester, 'payment-continue');
        await tester.pumpAndSettle();

        expect(find.byType(QrisPaymentPage), findsOneWidget);
        expect(find.text('Pembayaran QRIS'), findsOneWidget);
        expect(find.text('TDI-20261215-001'), findsOneWidget);
        expect(find.text('Rp 750.000'), findsOneWidget);
        expect(find.text('Merchant: PT Doa Ibu Wisata'), findsOneWidget);
        expect(find.text('Saya Sudah Bayar • Unggah Bukti'), findsOneWidget);
        expect(
          server.requests.where((r) => r.contains('online-payments')),
          isEmpty,
        );
      },
    );

    _testWidgets('QRIS di atas Rp10.000.000 dinonaktifkan dengan alasan & alternatif', (
      tester,
    ) async {
      server.info = _info(
        online: true,
        manual: true,
        qris: _qrisJson(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderPaymentDialog(
              api: server.api,
              ticket: _ticket(amountDue: 60000000),
              onUpdated: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final qrisInk = tester.widget<InkWell>(
        find.byKey(const Key('payment-method-qris')),
      );
      expect(qrisInk.onTap, isNull);
      expect(find.textContaining('melebihi batas QRIS Rp 10.000.000'), findsOneWidget);
      expect(
        find.textContaining('Gunakan Bayar Online (Midtrans) atau Transfer Bank.'),
        findsOneWidget,
      );
      // Alternatif tetap dapat dipilih dan tombol lanjut aktif.
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('payment-continue'))).onPressed,
        isNotNull,
      );
    });

    _testWidgets('QRIS di atas batas tanpa metode lain: alasan & tombol nonaktif', (
      tester,
    ) async {
      server.info = _info(
        online: false,
        manual: true,
        banks: const [],
        qris: _qrisJson(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderPaymentDialog(
              api: server.api,
              ticket: _ticket(amountDue: 10000001),
              onUpdated: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('melebihi batas QRIS Rp 10.000.000'), findsOneWidget);
      expect(find.textContaining('Belum ada metode lain yang tersedia.'), findsOneWidget);
      expect(
        tester.widget<InkWell>(find.byKey(const Key('payment-method-qris'))).onTap,
        isNull,
      );
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('payment-continue'))).onPressed,
        isNull,
      );
    });

    _testWidgets('transfer bank: hanya rekening lengkap, salin mempertahankan nol depan', (
      tester,
    ) async {
      server.info = _info(
        online: false,
        manual: true,
        qris: null,
        banks: [
          {
            'bank': 'BCA',
            'account_number': '001234567890',
            'account_holder': 'PT Travel Doa Ibu',
          },
          {'bank': 'BNI', 'account_number': '9876543210'},
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderPaymentDialog(
              api: server.api,
              ticket: _ticket(),
              onUpdated: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('001234567890'), findsOneWidget);
      expect(find.text('PT Travel Doa Ibu'), findsOneWidget);
      expect(find.text('BNI'), findsNothing);
      expect(find.text('9876543210'), findsNothing);
      await _tapKey(tester, 'dialog-bank-copy-0');
      await tester.pump();
      expect(copiedText, '001234567890');
    });

    _testWidgets('bukti pending di riwayat menahan pembayaran baru', (tester) async {
      server.info = _info(online: true, manual: true, qris: _qrisJson());
      server.history = [
        {
          'id': 5,
          'method': 'qris',
          'method_label': 'QRIS',
          'amount': 750000,
          'transferred_at': '2026-12-15',
          'status': 'pending',
          'status_label': 'Menunggu verifikasi admin',
        },
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderPaymentDialog(
              api: server.api,
              ticket: _ticket(),
              onUpdated: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('payment-pending-banner')), findsOneWidget);
      expect(find.text('Lihat Riwayat & Bukti'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('payment-continue'))).onPressed,
        isNull,
      );
      await _tapKey(tester, 'payment-open-history');
      await tester.pumpAndSettle();

      expect(find.byType(ManualPaymentFormPage), findsOneWidget);
      expect(find.byKey(const Key('manual-pending-block')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('manual-submit'))).onPressed,
        isNull,
      );
      expect(find.text('Menunggu verifikasi admin'), findsWidgets);
    });

    _testWidgets('riwayat gagal dimuat menahan pembayaran dan bisa Muat ulang', (
      tester,
    ) async {
      server.info = _info(online: true, manual: true, qris: _qrisJson());
      server.failHistory = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OrderPaymentDialog(
              api: server.api,
              ticket: _ticket(),
              onUpdated: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('payment-history-error')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('payment-continue'))).onPressed,
        isNull,
      );
      server.failHistory = false;
      await _tapKey(tester, 'payment-history-retry');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('payment-history-error')), findsNothing);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('payment-continue'))).onPressed,
        isNotNull,
      );
    });
  });

  group('Layar Pembayaran QRIS', () {
    Widget qrisApp({
      QrisInfo? qris,
      ManualPaymentOptions? options,
      String? merchantName = 'PT Doa Ibu Wisata',
      bool withoutMerchant = false,
      TicketOrder? ticket,
    }) {
      return MaterialApp(
        home: QrisPaymentPage(
          api: server.api,
          ticket: ticket ?? _ticket(),
          qris: qris ?? const QrisInfo(imageUrl: 'https://images.test/qris.png'),
          options:
              options ??
              _options(
                online: true,
                manual: true,
                qris: _qrisJson(merchant: 'PT Doa Ibu Wisata'),
              ),
          merchantName: withoutMerchant ? null : merchantName,
          instructions: 'Cantumkan kode pesanan pada berita transfer.',
          now: () => DateTime(2026, 12, 15),
        ),
      );
    }

    _testWidgets(
      'menampilkan kode, nominal, salin nominal, merchant, QR contain tanpa crop, perbesar, petunjuk',
      (tester) async {
        await tester.pumpWidget(qrisApp());
        await tester.pumpAndSettle();

        expect(find.text('Pembayaran QRIS'), findsOneWidget);
        expect(find.byKey(const Key('qris-booking-code')), findsOneWidget);
        expect(find.text('TDI-20261215-001'), findsOneWidget);
        expect(find.text('Rp 750.000'), findsOneWidget);
        expect(find.text('Merchant: PT Doa Ibu Wisata'), findsOneWidget);
        expect(find.text('Perbesar'), findsOneWidget);
        expect(find.text('Petunjuk Pembayaran'), findsOneWidget);
        expect(
          find.textContaining('Buka aplikasi pembayaran lalu pilih menu Scan QR'),
          findsOneWidget,
        );
        expect(
          find.textContaining('masukkan nominal Rp 750.000 bila diminta'),
          findsOneWidget,
        );
        expect(find.text('Saya Sudah Bayar • Unggah Bukti'), findsOneWidget);

        final imageFinder = find.byKey(
          const ValueKey('qris-image-https://images.test/qris.png#0'),
        );
        expect(imageFinder, findsOneWidget);
        final image = tester.widget<Image>(imageFinder);
        expect(image.fit, BoxFit.contain);
        expect(image.image, isA<NetworkImage>());
        expect(
          (image.image as NetworkImage).url,
          'https://images.test/qris.png',
        );
        expect(
          find.ancestor(of: imageFinder, matching: find.byType(ClipRRect)),
          findsNothing,
        );
        expect(
          find.ancestor(of: imageFinder, matching: find.byType(Stack)),
          findsNothing,
        );

        await _tapKey(tester, 'qris-copy-amount');
        await tester.pump();
        expect(copiedText, '750000');

        await _tapKey(tester, 'qris-zoom');
        await tester.pumpAndSettle();
        final zoomFinder = find.byKey(const Key('qris-zoom-image'));
        expect(zoomFinder, findsOneWidget);
        expect(tester.widget<Image>(zoomFinder).fit, BoxFit.contain);
        await _tapKey(tester, 'qris-zoom-close');
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('qris-zoom-image')), findsNothing);
      },
    );

    _testWidgets('QRIS tanpa merchant tidak mengarang nama merchant', (tester) async {
      await tester.pumpWidget(
        qrisApp(
          options: _options(qris: _qrisJson()),
          withoutMerchant: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('qris-merchant')), findsNothing);
      expect(find.textContaining('Merchant:'), findsNothing);
    });

    _testWidgets('Saya Sudah Bayar membuka form bukti dengan kanal qris', (
      tester,
    ) async {
      await tester.pumpWidget(qrisApp());
      await tester.pumpAndSettle();
      await _tapKey(tester, 'qris-upload-proof');
      await tester.pumpAndSettle();

      expect(find.byType(ManualPaymentFormPage), findsOneWidget);
      expect(find.text('Unggah Bukti Pembayaran'), findsOneWidget);
      final chip = tester.widget<ChoiceChip>(
        find.byKey(const Key('manual-method-qris')),
      );
      expect(chip.selected, isTrue);
      expect(server.requests.where((r) => r.contains('online-payments')), isEmpty);
    });

    _testWidgets(
      'gambar gagal dimuat: Coba Lagi memuat ulang + metode lain, tanpa QR cache',
      (tester) async {
        const failingUrl = 'https://images.test/fail-qris.png';
        await tester.pumpWidget(
          qrisApp(
            qris: const QrisInfo(imageUrl: failingUrl),
            options: _options(
              online: true,
              manual: true,
              qris: _qrisJson(url: failingUrl),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('qris-image-error')), findsOneWidget);
        expect(find.text('Coba Lagi'), findsOneWidget);
        expect(find.byKey(const Key('qris-alt-bank')), findsOneWidget);
        expect(find.text('Transfer Bank'), findsOneWidget);
        expect(find.text('Pilih Metode Lain'), findsOneWidget);
        expect(find.byKey(const Key('qris-upload-proof')), findsNothing);
        expect(find.byKey(const Key('qris-zoom')), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) => w is Image && w.image is NetworkImage,
          ),
          findsNothing,
        );
        final before = _TestImageHttpOverrides.requested
            .where((u) => u == failingUrl)
            .length;
        expect(before, greaterThanOrEqualTo(1));

        await _tapKey(tester, 'qris-retry-image');
        await tester.pumpAndSettle();
        final after = _TestImageHttpOverrides.requested
            .where((u) => u == failingUrl)
            .length;
        expect(after, greaterThan(before));
        expect(find.byKey(const Key('qris-image-error')), findsOneWidget);

        await _tapKey(tester, 'qris-alt-bank');
        await tester.pumpAndSettle();
        expect(find.byType(ManualPaymentFormPage), findsOneWidget);
        final chip = tester.widget<ChoiceChip>(
          find.byKey(const Key('manual-method-bank_transfer')),
        );
        expect(chip.selected, isTrue);
      },
    );
  });

  group('Halaman Informasi Pembayaran (Profile)', () {
    _testWidgets('rekening lengkap + salin nol depan, QRIS terpisah dari flag manual', (
      tester,
    ) async {
      server.info = _info(
        online: false,
        manual: true,
        qris: null,
        banks: [
          {
            'bank': 'BCA',
            'account_number': '001234567890',
            'account_holder': 'PT Travel Doa Ibu',
          },
          {'bank': 'BNI', 'account_number': '0987654321'},
        ],
      );
      await tester.pumpWidget(
        MaterialApp(home: ProfileBankTransferQrisPage(api: server.api)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Rekening resmi'), findsOneWidget);
      expect(find.text('001234567890\nPT Travel Doa Ibu'), findsOneWidget);
      expect(find.text('QRIS resmi'), findsNothing);
      expect(find.textContaining('BNI'), findsNothing);
      await tester.tap(find.byTooltip('Salin nomor rekening'));
      await tester.pump();
      expect(copiedText, '001234567890');
    });

    _testWidgets('manual false meski objek qris ada: QRIS tidak ditampilkan', (
      tester,
    ) async {
      server.info = _info(
        online: false,
        manual: false,
        qris: _qrisJson(),
        banks: const [],
      );
      await tester.pumpWidget(
        MaterialApp(home: ProfileBankTransferQrisPage(api: server.api)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Metode pembayaran belum dikonfigurasi admin.'), findsOneWidget);
      expect(find.text('QRIS resmi'), findsNothing);
    });

    _testWidgets('QRIS tampil BoxFit.contain dan gambar gagal punya Coba Lagi', (
      tester,
    ) async {
      server.info = _info(online: false, manual: true, qris: _qrisJson());
      await tester.pumpWidget(
        MaterialApp(home: ProfileBankTransferQrisPage(api: server.api)),
      );
      await tester.pumpAndSettle();

      expect(find.text('QRIS resmi'), findsOneWidget);
      final imageFinder = find.byKey(
        const ValueKey('profile-qris-https://images.test/qris.png#0'),
      );
      expect(imageFinder, findsOneWidget);
      expect(tester.widget<Image>(imageFinder).fit, BoxFit.contain);

      // Ganti fixture ke URL gagal, lalu muat ulang halaman.
      server.info = _info(
        online: false,
        manual: true,
        qris: _qrisJson(url: 'https://images.test/fail-profile.png'),
      );
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('profile-reload'),
          home: ProfileBankTransferQrisPage(api: server.api),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('QRIS resmi'), findsOneWidget);
      expect(find.textContaining('QRIS tidak dapat ditampilkan'), findsOneWidget);
      expect(find.byKey(const Key('profile-qris-retry')), findsOneWidget);
      final before = _TestImageHttpOverrides.requested
          .where((u) => u == 'https://images.test/fail-profile.png')
          .length;
      expect(before, greaterThanOrEqualTo(1));
      await _tapKey(tester, 'profile-qris-retry');
      await tester.pumpAndSettle();
      final after = _TestImageHttpOverrides.requested
          .where((u) => u == 'https://images.test/fail-profile.png')
          .length;
      expect(after, greaterThan(before));
    });
  });

  group('Form bukti manual', () {
    Widget formApp({
      ManualPaymentOptions? options,
      String initialMethod = 'qris',
      Future<ProofFile?> Function()? pickProofFile,
      TicketOrder? ticket,
      Future<void> Function()? onUpdated,
      DateTime? now,
    }) {
      return MaterialApp(
        key: UniqueKey(),
        home: ManualPaymentFormPage(
          api: server.api,
          ticket: ticket ?? _ticket(),
          initialMethod: initialMethod,
          options:
              options ??
              _options(
                online: false,
                manual: true,
                qris: _qrisJson(),
              ),
          pickProofFile: pickProofFile ?? () async => proofFile(),
          now: () => now ?? DateTime(2026, 12, 15),
          onUpdated: onUpdated,
        ),
      );
    }

    _testWidgets('tanggal terisi hari ini, bisa diedit, tolak masa depan & >1 tahun', (
      tester,
    ) async {
      await tester.pumpWidget(
        formApp(now: DateTime(2026, 12, 15)),
      );
      await tester.pumpAndSettle();

      final dateField = tester.widget<TextField>(
        find.byKey(const Key('manual-date-field')),
      );
      expect(dateField.controller!.text, '2026-12-15');

      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manual-proof-preview')), findsOneWidget);

      await _enterKey(tester, 'manual-date-field', '2026-12-16');
      await _submitForm(tester);
      expect(
        find.text('Tanggal transfer tidak boleh di masa depan.'),
        findsWidgets,
      );
      expect(server.postBodies, isEmpty);

      await _enterKey(tester, 'manual-date-field', '2025-12-15');
      await _submitForm(tester);
      expect(
        find.text('Tanggal transfer tidak boleh lebih dari satu tahun lalu.'),
        findsWidgets,
      );
      expect(server.postBodies, isEmpty);

      await _enterKey(tester, 'manual-date-field', '2025-12-16');
      await _submitForm(tester);
      expect(server.postBodies, hasLength(1));
      expect(_multipartField(server.postBodies.single, 'transferred_at'), '2025-12-16');
      expect(find.byKey(const Key('manual-form-success')), findsOneWidget);
    });

    _testWidgets('nominal 1.000–999.999.999.999 dan batas sisa tagihan', (
      tester,
    ) async {
      await tester.pumpWidget(
        formApp(
          ticket: _ticket(amountDue: null),
          pickProofFile: () async => proofFile(),
        ),
      );
      await tester.pumpAndSettle();
      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();

      await _enterKey(tester, 'manual-amount-field', '999');
      await _submitForm(tester);
      expect(find.textContaining('minimal Rp 1.000'), findsWidgets);
      expect(server.postBodies, isEmpty);

      await _enterKey(tester, 'manual-amount-field', '1000000000000');
      await _submitForm(tester);
      expect(find.textContaining('melebihi batas maksimum'), findsWidgets);
      expect(server.postBodies, isEmpty);

      await _enterKey(tester, 'manual-amount-field', '999999999999');
      await _submitForm(tester);
      expect(server.postBodies, hasLength(1));
      expect(_multipartField(server.postBodies.single, 'amount'), '999999999999');
      expect(find.byKey(const Key('manual-form-success')), findsOneWidget);

      // Melebihi sisa tagihan ditolak.
      server = _PaymentMockServer()..info = _info(qris: _qrisJson());
      _TestImageHttpOverrides.server = server;
      await tester.pumpWidget(
        formApp(
          ticket: _ticket(amountDue: 750000),
          options: _options(qris: _qrisJson()),
        ),
      );
      await tester.pumpAndSettle();
      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      await _enterKey(tester, 'manual-amount-field', '800000');
      await _submitForm(tester);
      expect(find.textContaining('melebihi sisa tagihan'), findsWidgets);
      expect(server.postBodies, isEmpty);
    });

    _testWidgets('sender maksimal 100 karakter', (tester) async {
      await tester.pumpWidget(formApp());
      await tester.pumpAndSettle();
      final sender = tester.widget<TextField>(
        find.byKey(const Key('manual-sender-field')),
      );
      expect(sender.maxLength, 100);

      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      await _enterKey(tester, 'manual-sender-field', 'Siti Aminah');
      await _submitForm(tester);
      expect(server.postBodies, hasLength(1));
      expect(_multipartField(server.postBodies.single, 'sender_name'), 'Siti Aminah');
    });

    _testWidgets('berkas >10.240 KB / tipe salah ditolak, batal pilih mempertahankan berkas', (
      tester,
    ) async {
      ProofFile? nextProof = proofFile(sizeBytes: 10241 * 1024);
      await tester.pumpWidget(
        formApp(pickProofFile: () async => nextProof),
      );
      await tester.pumpAndSettle();

      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manual-proof-preview')), findsNothing);
      expect(
        find.text('Ukuran bukti transfer maksimal 10.240 KB (10 MB).'),
        findsOneWidget,
      );
      await _submitForm(tester);
      expect(server.postBodies, isEmpty);

      nextProof = proofFile(name: 'bukti.gif');
      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      expect(find.text('Bukti transfer harus JPG, PNG, atau PDF.'), findsWidgets);

      nextProof = proofFile(name: 'bukti.pdf', sizeBytes: 2048);
      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manual-proof-preview')), findsOneWidget);
      expect(find.text('bukti.pdf'), findsOneWidget);
      expect(find.text('2 KB'), findsOneWidget);

      // Batal memilih tidak menghapus pratinjau yang ada.
      nextProof = null;
      await _tapKey(tester, 'manual-proof-replace');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manual-proof-preview')), findsOneWidget);
      expect(find.text('bukti.pdf'), findsOneWidget);
      expect(find.byKey(const Key('manual-proof-error')), findsNothing);
    });

    _testWidgets('pratinjau, ganti, hapus, lalu kirim multipart QRIS tanpa bank_name', (
      tester,
    ) async {
      var pickCount = 0;
      await tester.pumpWidget(
        formApp(
          pickProofFile: () async {
            pickCount++;
            return proofFile(name: pickCount == 2 ? 'bukti2.pdf' : 'bukti1.png');
          },
          onUpdated: () async {},
        ),
      );
      await tester.pumpAndSettle();

      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      final preview = find.byKey(const Key('manual-proof-preview'));
      expect(preview, findsOneWidget);
      expect(find.text('bukti1.png'), findsOneWidget);
      expect(
        find.descendant(of: preview, matching: find.byType(Image)),
        findsOneWidget,
      );

      await _tapKey(tester, 'manual-proof-replace');
      await tester.pumpAndSettle();
      expect(find.text('bukti2.pdf'), findsOneWidget);
      expect(pickCount, 2);

      await _tapKey(tester, 'manual-proof-remove');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manual-proof-preview')), findsNothing);
      expect(find.byKey(const Key('manual-pick-proof')), findsOneWidget);

      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      await _enterKey(tester, 'manual-sender-field', 'Siti Aminah');
      await _submitForm(tester);

      expect(server.postBodies, hasLength(1));
      final body = server.postBodies.single;
      expect(body, contains('name="proof"; filename="bukti1.png"'));
      expect(_multipartField(body, 'method'), 'qris');
      expect(_multipartField(body, 'amount'), '750000');
      expect(_multipartField(body, 'transferred_at'), '2026-12-15');
      expect(_multipartField(body, 'sender_name'), 'Siti Aminah');
      expect(_multipartField(body, 'bank_name'), isNull);
    });

    _testWidgets('201 pending bukan lunas, menampilkan status menunggu & riwayat pending', (
      tester,
    ) async {
      var updated = 0;
      await tester.pumpWidget(
        formApp(onUpdated: () async => updated++),
      );
      await tester.pumpAndSettle();
      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      await _submitForm(tester);

      final success = find.byKey(const Key('manual-form-success'));
      expect(success, findsOneWidget);
      expect(
        find.descendant(
          of: success,
          matching: find.text('Bukti terkirim. Menunggu verifikasi admin.'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: success,
          matching: find.text(
            'Pembayaran belum dianggap lunas sampai admin memverifikasi bukti.',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('Lunas'), findsNothing);
      expect(find.text('Pembayaran Lunas'), findsNothing);
      expect(updated, 1);
      expect(find.text('Menunggu verifikasi admin'), findsWidgets);
      expect(find.byKey(const Key('manual-history-99')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('manual-submit'))).onPressed,
        isNull,
      );
    });

    _testWidgets('submit ganda dicegah saat request masih berjalan', (tester) async {
      server.postGate = Completer<void>();
      await tester.pumpWidget(formApp());
      await tester.pumpAndSettle();
      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('manual-submit')));
      await tester.pumpAndSettle();
      final firstSubmit = tester
          .widget<FilledButton>(find.byKey(const Key('manual-submit')))
          .onPressed!;
      await tester.runAsync(() async {
        firstSubmit();
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      expect(server.postBodies, hasLength(1));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('manual-submit'))).onPressed,
        isNull,
      );
      // Panggil paksa closure lama: guard _submitting menahan kiriman kedua.
      await tester.runAsync(() async {
        firstSubmit();
        await Future<void>.delayed(const Duration(milliseconds: 60));
      });
      expect(server.postBodies, hasLength(1));

      server.postGate!.complete();
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 80));
      });
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manual-form-success')), findsOneWidget);
    });

    _testWidgets('riwayat rejected menampilkan alasan admin dan mengizinkan kirim ulang', (
      tester,
    ) async {
      server.history = [
        {
          'id': 41,
          'method': 'bank_transfer',
          'method_label': 'Transfer bank',
          'bank_name': 'BCA',
          'sender_name': 'Ahmad',
          'amount': 750000,
          'transferred_at': '2026-12-14',
          'status': 'rejected',
          'status_label': 'Ditolak',
          'admin_note': 'Nominal tidak sesuai pada mutasi.',
        },
      ];
      await tester.pumpWidget(
        formApp(
          initialMethod: 'bank_transfer',
          options: _options(
            qris: null,
            banks: [
              {
                'bank': 'BCA',
                'account_number': '001234567890',
                'account_holder': 'PT Travel Doa Ibu',
              },
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Ditolak'), findsOneWidget);
      expect(
        find.text('Alasan admin: Nominal tidak sesuai pada mutasi.'),
        findsOneWidget,
      );
      expect(find.textContaining('kirim ulang bukti yang benar'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('manual-submit'))).onPressed,
        isNotNull,
      );

      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      await _submitForm(tester);
      expect(server.postBodies, hasLength(1));
      expect(find.byKey(const Key('manual-form-success')), findsOneWidget);
      expect(find.byKey(const Key('manual-history-99')), findsOneWidget);
    });

    _testWidgets('riwayat verified terbaca sebagai status terverifikasi', (tester) async {
      server.history = [
        {
          'id': 42,
          'method': 'qris',
          'method_label': 'QRIS',
          'amount': 750000,
          'transferred_at': '2026-12-13',
          'status': 'verified',
          'status_label': 'Terverifikasi',
          'admin_note': 'Ototomatis dari Midtrans (internal)',
        },
      ];
      await tester.pumpWidget(formApp());
      await tester.pumpAndSettle();

      expect(find.text('Terverifikasi'), findsOneWidget);
      expect(find.text('Rp 750.000'), findsWidgets);
      expect(find.textContaining('Ototomatis'), findsNothing);
    });

    _testWidgets('bank_transfer mengirim bank_name terpilih & tidak memakai rekening tak lengkap', (
      tester,
    ) async {
      final options = _options(
        qris: _qrisJson(),
        banks: [
          {
            'bank': 'BCA',
            'account_number': '001234567890',
            'account_holder': 'PT Travel Doa Ibu',
          },
          {
            'bank': 'BNI',
            'account_number': '0987654321',
            'account_holder': 'PT Travel Doa Ibu',
          },
          {'bank': 'Mandiri', 'account_number': '1234567'},
        ],
      );
      await tester.pumpWidget(
        formApp(initialMethod: 'bank_transfer', options: options),
      );
      await tester.pumpAndSettle();

      expect(find.text('001234567890'), findsOneWidget);
      expect(find.text('0987654321'), findsOneWidget);
      expect(find.text('Mandiri'), findsNothing);
      await _tapKey(tester, 'manual-bank-1');
      await tester.pumpAndSettle();
      await _tapKey(tester, 'manual-bank-copy-1');
      await tester.pump();
      expect(copiedText, '0987654321');

      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      await _submitForm(tester);

      expect(server.postBodies, hasLength(1));
      expect(_multipartField(server.postBodies.single, 'method'), 'bank_transfer');
      expect(_multipartField(server.postBodies.single, 'bank_name'), 'BNI');
    });

    _testWidgets('opsi dimuat dari API: manual true karena bank saja → kanal pindah ke bank', (
      tester,
    ) async {
      server.info = _info(online: false, manual: true, qris: null);
      await tester.pumpWidget(
        MaterialApp(
          home: ManualPaymentFormPage(
            api: server.api,
            ticket: _ticket(),
            initialMethod: 'qris',
            pickProofFile: () async => proofFile(),
            now: () => DateTime(2026, 12, 15),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Metode: Transfer Bank'), findsOneWidget);
      expect(find.text('QRIS'), findsNothing);
      expect(find.text('001234567890'), findsOneWidget);
    });

    _testWidgets('422 menampilkan pesan validator dan tidak menandai sukses', (
      tester,
    ) async {
      server.postStatus = 422;
      server.postErrorBody = {
        'message': 'Data tidak valid.',
        'errors': {
          'amount': ['Jumlah transfer minimal Rp 1.000.'],
        },
      };
      await tester.pumpWidget(formApp());
      await tester.pumpAndSettle();
      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      await _submitForm(tester);

      expect(
        find.text('Jumlah transfer minimal Rp 1.000.'),
        findsWidgets,
      );
      expect(find.byKey(const Key('manual-form-success')), findsNothing);
      expect(find.byKey(const Key('manual-form-error')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('manual-submit'))).onPressed,
        isNotNull,
      );
    });

    _testWidgets('503 menampilkan layanan pembayaran tidak dapat dihubungi', (
      tester,
    ) async {
      server.postStatus = 503;
      await tester.pumpWidget(formApp());
      await tester.pumpAndSettle();
      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      await _submitForm(tester);

      expect(
        find.text('Layanan pembayaran tidak dapat dihubungi.'),
        findsWidgets,
      );
      expect(find.byKey(const Key('manual-form-success')), findsNothing);
    });

    _testWidgets('riwayat gagal dimuat menahan submit sampai Muat ulang berhasil', (
      tester,
    ) async {
      server.failHistory = true;
      await tester.pumpWidget(formApp());
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('manual-history-error')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('manual-submit'))).onPressed,
        isNull,
      );
      server.failHistory = false;
      final retry = find.widgetWithText(TextButton, 'Muat ulang');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manual-history-error')), findsNothing);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('manual-submit'))).onPressed,
        isNotNull,
      );
    });

    _testWidgets('riwayat pending memblokir form dan menampilkan status', (
      tester,
    ) async {
      server.history = [
        {
          'id': 43,
          'method': 'qris',
          'method_label': 'QRIS',
          'amount': 750000,
          'transferred_at': '2026-12-15',
          'status': 'pending',
          'status_label': 'Menunggu verifikasi admin',
        },
      ];
      await tester.pumpWidget(formApp());
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('manual-pending-block')), findsOneWidget);
      expect(find.byKey(const Key('manual-history-43')), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('manual-submit'))).onPressed,
        isNull,
      );
      await _tapKey(tester, 'manual-pick-proof');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('manual-proof-preview')), findsNothing);
    });
  });


}
