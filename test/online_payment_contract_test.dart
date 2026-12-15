import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/models/payment_models.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';

Map<String, dynamic> paymentData({
  String orderId = 'TDI-12-ABC',
  int? bookingId = 12,
  String purpose = 'full',
  num amount = 10000000,
  String status = 'pending',
  String statusLabel = 'Menunggu pembayaran',
  Map<String, dynamic>? paymentDetails,
  String? redirectUrl = 'https://app.sandbox.midtrans.com/snap/v4/redirection/abc',
  bool isProduction = false,
}) =>
    {
      'id': 5,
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
      // Jauh di masa depan agar isOpen tidak bergantung waktu test.
      'expires_at': '2099-12-16T10:00:00+07:00',
      'paid_at': null,
      'created_at': '2026-12-15T10:00:00+07:00',
    };

http.Response jsonResponse(
  Map<String, dynamic> body, [
  int status = 200,
  Map<String, String> headers = const {},
]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json', ...headers},
    );

TravelApi apiWith(MockClient mock) => TravelApi(
      ApiClient(httpClient: mock, baseUrl: 'https://test.local/api/v1'),
    );

Future<OnlinePaymentException> capturePaymentError(Future<Object?> future) async {
  try {
    await future;
  } on OnlinePaymentException catch (error) {
    return error;
  }
  throw StateError('Seharusnya melempar OnlinePaymentException');
}

void main() {
  setUp(() {
    AppStorage.instance.clear();
  });

  group('POST /me/bookings/{id}/online-payments', () {
    test('201 baru vs 200 dipakai ulang; body hanya purpose', () async {
      final requests = <Map<String, Object?>>[];
      var call = 0;
      final mock = MockClient((request) async {
        call++;
        requests.add({
          'method': request.method,
          'path': request.url.path,
          'body': jsonDecode(request.body),
        });
        return jsonResponse(
          {
            'message': 'Silakan selesaikan pembayaran di halaman Midtrans.',
            'data': paymentData(purpose: 'dp', amount: 10000000),
          },
          call == 1 ? 201 : 200,
        );
      });
      final api = apiWith(mock);

      final created = await api.createOnlinePayment(
        12,
        purpose: 'dp',
        expectedAmount: 10000000,
      );
      expect(created.reused, isFalse);
      expect(created.amountChanged, isFalse);
      expect(created.payment.bookingId, 12);
      expect(created.payment.purpose, 'dp');
      expect(created.payment.amountRupiah, 10000000);
      expect(created.payment.orderId, 'TDI-12-ABC');
      expect(created.payment.status, 'pending');
      expect(created.payment.displayStatusLabel, 'Menunggu pembayaran');
      expect(created.payment.isProduction, isFalse);
      expect(created.message, contains('Silakan selesaikan pembayaran'));

      expect(requests.single['method'], 'POST');
      expect(requests.single['path'], '/api/v1/me/bookings/12/online-payments');
      expect(requests.single['body'], {'purpose': 'dp'});
      final body = requests.single['body'] as Map<String, dynamic>;
      expect(body.keys.toList(), ['purpose']);
      expect(body.containsKey('amount'), isFalse);

      final reused = await api.createOnlinePayment(12, purpose: 'dp');
      expect(reused.reused, isTrue);
      expect(reused.payment.orderId, created.payment.orderId);
      expect(requests.length, 2);
      for (final request in requests) {
        expect(request['body'], {'purpose': 'dp'});
      }
    });

    test('menolak purpose tak dikenal tanpa memanggil HTTP', () async {
      var called = false;
      final mock = MockClient((request) async {
        called = true;
        return jsonResponse({'data': paymentData()});
      });
      final api = apiWith(mock);
      final error = await capturePaymentError(
        api.createOnlinePayment(12, purpose: 'cod'),
      );
      expect(error.kind, OnlinePaymentErrorKind.invalidPurpose);
      expect(error.message, contains('full, dp, atau remaining'));
      expect(called, isFalse);
    });

    test('menandai nominal berubah tanpa menolak respons server', () async {
      final mock = MockClient((request) async => jsonResponse({
            'data': paymentData(purpose: 'full', amount: 61500000),
          }, 201));
      final api = apiWith(mock);
      final start = await api.createOnlinePayment(
        12,
        purpose: 'full',
        expectedAmount: 60000000,
      );
      expect(start.amountChanged, isTrue);
      expect(start.payment.amountRupiah, 61500000);
    });

    test('menolak redirect_url tidak sah dan data yang tidak cocok', () async {
      var mock = MockClient((request) async => jsonResponse({
            'data': paymentData(redirectUrl: 'https://evil.example/snap/v4/redirection/x'),
          }, 201));
      var error = await capturePaymentError(
        apiWith(mock).createOnlinePayment(12),
      );
      expect(error.kind, OnlinePaymentErrorKind.invalidRedirect);

      mock = MockClient((request) async => jsonResponse({
            'data': paymentData(
              redirectUrl: 'https://app.sandbox.midtrans.com/snap/v4/redirection/x',
              isProduction: true,
            ),
          }, 201));
      error = await capturePaymentError(apiWith(mock).createOnlinePayment(12));
      expect(error.kind, OnlinePaymentErrorKind.invalidRedirect);

      mock = MockClient((request) async => jsonResponse({
            'data': paymentData(bookingId: 99),
          }, 201));
      error = await capturePaymentError(apiWith(mock).createOnlinePayment(12));
      expect(error.kind, OnlinePaymentErrorKind.invalidResponse);

      mock = MockClient((request) async => jsonResponse({
            'data': paymentData(purpose: 'full'),
          }, 201));
      error = await capturePaymentError(
        apiWith(mock).createOnlinePayment(12, purpose: 'dp'),
      );
      expect(error.kind, OnlinePaymentErrorKind.invalidResponse);

      mock = MockClient((request) async => jsonResponse({'message': 'tanpa data'}, 201));
      error = await capturePaymentError(apiWith(mock).createOnlinePayment(12));
      expect(error.kind, OnlinePaymentErrorKind.invalidResponse);
    });

    test('startOnlinePayment lama tetap mengembalikan Map data', () async {
      final mock = MockClient((request) async => jsonResponse({
            'message': 'ok',
            'data': paymentData(),
          }, 201));
      final legacy = await apiWith(mock).startOnlinePayment(12);
      expect(legacy['order_id'], 'TDI-12-ABC');
      expect(legacy['redirect_url'], contains('app.sandbox.midtrans.com'));
      expect(legacy['amount'], 10000000);
    });
  });

  group('GET /me/online-payments/{order_id}', () {
    test('synced=false di envelope terluar dipertahankan beserta status terakhir', () async {
      String? path;
      final mock = MockClient((request) async {
        path = request.url.path;
        return jsonResponse({
          'data': paymentData(orderId: 'TDI-12-ABC'),
          'message': 'Status pembayaran belum dapat diperiksa. Coba lagi beberapa saat lagi.',
          'synced': false,
        });
      });
      final api = apiWith(mock);
      final result = await api.syncOnlinePayment('TDI-12-ABC');

      expect(path, '/api/v1/me/online-payments/TDI-12-ABC');
      expect(result.synced, isFalse);
      expect(result.needsRetry, isTrue);
      expect(result.statusNotice, 'Status terbaru belum dapat diperiksa');
      expect(result.message, contains('belum dapat diperiksa'));
      expect(result.payment.status, 'pending');
      expect(result.payment.displayStatusLabel, 'Menunggu pembayaran');
    });

    test('respons normal tanpa synced dianggap tersinkron', () async {
      var call = 0;
      final mock = MockClient((request) async {
        call++;
        if (call == 1) {
          return jsonResponse({'data': paymentData(orderId: 'TDI-12-ABC')});
        }
        return jsonResponse({
          'data': paymentData(
            orderId: 'TDI-12-ABC',
            status: 'paid',
            statusLabel: 'Berhasil dibayar',
          ),
          'synced': true,
        });
      });
      final api = apiWith(mock);

      final normal = await api.syncOnlinePayment('TDI-12-ABC');
      expect(normal.synced, isTrue);
      expect(normal.needsRetry, isFalse);
      expect(normal.statusNotice, isEmpty);
      expect(normal.payment.isPending, isTrue);

      final paid = await api.syncOnlinePayment('TDI-12-ABC');
      expect(paid.synced, isTrue);
      expect(paid.payment.isPaid, isTrue);
      expect(paid.payment.displayStatusLabel, 'Berhasil dibayar');
    });

    test('order_id respons tidak cocok ditolak', () async {
      final mock = MockClient((request) async => jsonResponse({
            'data': paymentData(orderId: 'TDI-LAIN'),
          }));
      final error = await capturePaymentError(
        apiWith(mock).syncOnlinePayment('TDI-12-ABC'),
      );
      expect(error.kind, OnlinePaymentErrorKind.invalidResponse);
    });

    test('permintaan bersamaan untuk order yang sama digabung', () async {
      var calls = 0;
      final gate = Completer<void>();
      final mock = MockClient((request) async {
        calls++;
        await gate.future;
        return jsonResponse({'data': paymentData(orderId: 'TDI-12-ABC')});
      });
      final api = apiWith(mock);

      final first = api.syncOnlinePayment('TDI-12-ABC');
      final second = api.syncOnlinePayment('TDI-12-ABC');
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1);

      gate.complete();
      final results = await Future.wait([first, second]);
      expect(results.every((result) => result.synced), isTrue);
      expect(calls, 1);

      final next = await api.syncOnlinePayment('TDI-12-ABC');
      expect(next.synced, isTrue);
      expect(calls, 2);
    });

    test('hasil dari akun lama diabaikan saat token berubah', () async {
      final gate = Completer<void>();
      final mock = MockClient((request) async {
        await gate.future;
        return jsonResponse({'data': paymentData(orderId: 'TDI-12-ABC')});
      });
      final api = apiWith(mock);
      api.client.token = 'token-A';

      final pending = api.syncOnlinePayment('TDI-12-ABC');
      await Future<void>.delayed(Duration.zero);
      api.client.token = 'token-B';
      gate.complete();

      final error = await capturePaymentError(pending);
      expect(error.kind, OnlinePaymentErrorKind.staleAccount);
    });
  });

  group('Rekonsiliasi dan billing', () {
    test('GET /me/bookings/{id}/online-payments mengembalikan riwayat transaksi', () async {
      String? path;
      final mock = MockClient((request) async {
        path = request.url.path;
        return jsonResponse({
          'data': [
            paymentData(orderId: 'TDI-OPEN', purpose: 'dp', amount: 10000000),
            paymentData(
              orderId: 'TDI-OLD',
              status: 'expired',
              statusLabel: 'Kedaluwarsa',
            ),
          ],
        });
      });
      final payments = await apiWith(mock).bookingOnlinePayments(12);
      expect(path, '/api/v1/me/bookings/12/online-payments');
      expect(payments.length, 2);
      expect(payments.first.orderId, 'TDI-OPEN');
      expect(payments.first.isOpen, isTrue);
      expect(payments.first.purpose, 'dp');
      expect(payments.last.orderId, 'TDI-OLD');
      expect(payments.last.isExpired, isTrue);
      expect(payments.last.displayStatusLabel, 'Kedaluwarsa');
    });

    test('billing detail membaca open_online_payment', () async {
      final mock = MockClient((request) async => jsonResponse({
            'data': {
              'id': 12,
              'status': 'new',
              'billing': {
                'price_per_person': 35000000,
                'total_price': 70000000,
                'paid_amount': 0,
                'remaining_amount': 70000000,
                'payment_status': 'unpaid',
                'payment_status_label': 'Belum dibayar',
                'open_online_payment': paymentData(
                  orderId: 'TDI-OPEN',
                  purpose: 'dp',
                  amount: 10000000,
                ),
              },
            },
          }));
      final billing = await apiWith(mock).bookingBilling(12);
      expect(billing.totalPrice, 70000000);
      expect(billing.remainingAmount, 70000000);
      expect(billing.openOnlinePayment, isNotNull);
      expect(billing.openOnlinePayment!.orderId, 'TDI-OPEN');
      expect(billing.openOnlinePayment!.amountRupiah, 10000000);
    });

    test('POST timeout direkonsiliasi sebelum percobaan berikutnya', () async {
      var posts = 0;
      var gets = 0;
      final mock = MockClient((request) async {
        if (request.method == 'POST') {
          posts++;
          throw TimeoutException('POST timeout');
        }
        gets++;
        return jsonResponse({
          'data': [
            paymentData(
              orderId: 'TDI-RECOVER',
              purpose: 'dp',
              amount: 10000000,
            ),
          ],
        });
      });
      final api = apiWith(mock);

      final timeout = await capturePaymentError(
        api.createOnlinePayment(12, purpose: 'dp'),
      );
      expect(timeout.kind, OnlinePaymentErrorKind.timeout);
      expect(posts, 1);

      final recovered = await api.createOnlinePayment(12, purpose: 'dp');
      expect(recovered.reused, isTrue);
      expect(recovered.payment.orderId, 'TDI-RECOVER');
      expect(recovered.message, contains('ditemukan'));
      expect(posts, 1);
      expect(gets, 1);
    });
  });

  group('Pemetaan error pembayaran online', () {
    Future<OnlinePaymentException> errorFor(
      int status,
      Map<String, dynamic> body, {
      Map<String, String> headers = const {},
    }) {
      final mock = MockClient(
        (request) async => jsonResponse(body, status, headers),
      );
      return capturePaymentError(apiWith(mock).createOnlinePayment(12));
    }

    test('422 sudah lunas, harga belum ada, DP tak tersedia, bukti pending', () async {
      final paid = await errorFor(422, {
        'message': 'Pemesanan ini sudah lunas.',
        'errors': {
          'booking': ['Pemesanan ini sudah lunas.']
        },
      });
      expect(paid.kind, OnlinePaymentErrorKind.alreadyPaid);
      expect(paid.message, 'Pemesanan ini sudah lunas.');
      expect(paid.statusCode, 422);

      final price = await errorFor(422, {
        'message': 'Harga paket ini belum ditetapkan. Hubungi admin travel untuk tagihan.',
        'errors': {
          'booking': ['Harga paket ini belum ditetapkan. Hubungi admin travel untuk tagihan.']
        },
      });
      expect(price.kind, OnlinePaymentErrorKind.priceNotSet);
      expect(price.message, contains('Harga paket ini belum ditetapkan'));

      final dp = await errorFor(422, {
        'message': 'Nominal DP belum diatur admin. Pilih pembayaran penuh.',
        'errors': {
          'purpose': ['Nominal DP belum diatur admin. Pilih pembayaran penuh.']
        },
      });
      expect(dp.kind, OnlinePaymentErrorKind.dpNotAvailable);
      expect(dp.message, contains('Nominal DP belum diatur admin'));

      final dpPaid = await errorFor(422, {
        'message': 'DP sudah dibayar. Pilih pelunasan (remaining).',
        'errors': {
          'purpose': ['DP sudah dibayar. Pilih pelunasan (remaining).']
        },
      });
      expect(dpPaid.kind, OnlinePaymentErrorKind.dpAlreadyPaid);
      expect(dpPaid.message, contains('DP sudah dibayar'));

      final proof = await errorFor(422, {
        'message': 'Masih ada bukti transfer yang menunggu verifikasi admin.',
        'errors': {
          'booking': ['Masih ada bukti transfer yang menunggu verifikasi admin.']
        },
      });
      expect(proof.kind, OnlinePaymentErrorKind.proofPending);
      expect(proof.message, contains('bukti transfer yang menunggu verifikasi admin'));

      final cancelled = await errorFor(422, {
        'message': 'Pemesanan ini sudah dibatalkan.',
        'errors': {
          'booking': ['Pemesanan ini sudah dibatalkan.']
        },
      });
      expect(cancelled.kind, OnlinePaymentErrorKind.bookingCancelled);

      final unavailable = await errorFor(422, {
        'message': 'Pembayaran online belum tersedia. Silakan gunakan transfer manual.',
        'errors': {
          'payment': ['Pembayaran online belum tersedia. Silakan gunakan transfer manual.']
        },
      });
      expect(unavailable.kind, OnlinePaymentErrorKind.onlineUnavailable);

      final purpose = await errorFor(422, {
        'message': 'Pilihan pembayaran tidak dikenal. Gunakan full, dp, atau remaining.',
        'errors': {
          'purpose': ['Pilihan pembayaran tidak dikenal. Gunakan full, dp, atau remaining.']
        },
      });
      expect(purpose.kind, OnlinePaymentErrorKind.invalidPurpose);

      final other = await errorFor(422, {
        'message': 'Kolom ini wajib diisi.',
        'errors': {
          'booking': ['Kolom ini wajib diisi.']
        },
      });
      expect(other.kind, OnlinePaymentErrorKind.validation);
      expect(other.message, 'Kolom ini wajib diisi.');
      expect(other.errors['booking'], ['Kolom ini wajib diisi.']);
    });

    test('503 memakai pesan baku layanan pembayaran', () async {
      final error = await errorFor(503, {
        'message': 'Layanan pembayaran tidak dapat dihubungi. Coba lagi beberapa saat lagi.',
      });
      expect(error.kind, OnlinePaymentErrorKind.serviceUnavailable);
      expect(error.message, 'Layanan pembayaran tidak dapat dihubungi.');
    });

    test('401/403/404/429 ditangani terpisah dan Retry-After dipertahankan', () async {
      final unauthorized = await errorFor(401, {'message': 'Unauthenticated.'});
      expect(unauthorized.kind, OnlinePaymentErrorKind.unauthorized);
      expect(unauthorized.message, contains('masuk kembali'));

      final forbidden = await errorFor(403, {'message': 'Pemesanan ini bukan milik Anda.'});
      expect(forbidden.kind, OnlinePaymentErrorKind.forbidden);
      expect(forbidden.message, contains('tidak memiliki akses'));

      final notFound = await errorFor(404, {'message': 'Not found.'});
      expect(notFound.kind, OnlinePaymentErrorKind.notFound);
      expect(notFound.message, contains('tidak ditemukan'));

      final limited = await errorFor(
        429,
        {'message': 'Too Many Attempts.'},
        headers: {'retry-after': '30'},
      );
      expect(limited.kind, OnlinePaymentErrorKind.rateLimited);
      expect(limited.retryAfterSeconds, 30);
      expect(limited.message, contains('Terlalu banyak permintaan'));
    });

    test('timeout dan koneksi putus tidak menghasilkan sukses palsu', () async {
      final timeoutApi = apiWith(MockClient((request) async {
        throw TimeoutException('timeout');
      }));
      final timeout = await capturePaymentError(
        timeoutApi.createOnlinePayment(12),
      );
      expect(timeout.kind, OnlinePaymentErrorKind.timeout);
      expect(timeout.message, contains('batas waktu'));
      expect(timeout.isTimeout, isTrue);
      expect(timeout, isA<ApiException>());

      final offlineApi = apiWith(MockClient((request) async {
        throw Exception('koneksi putus');
      }));
      final offline = await capturePaymentError(
        offlineApi.createOnlinePayment(12),
      );
      expect(offline.kind, OnlinePaymentErrorKind.offline);
      expect(offline.message, contains('Periksa koneksi internet'));
      expect(offline.isNetwork, isTrue);
    });

    test('5xx lain tidak dianggap sukses', () async {
      final error = await errorFor(500, {'message': 'internal'});
      expect(error.kind, OnlinePaymentErrorKind.serviceUnavailable);
      expect(error.statusCode, 500);
    });

    test('sync 403 juga dipetakan ke forbidden', () async {
      final mock = MockClient((request) async => jsonResponse({
            'message': 'Transaksi ini bukan milik Anda.',
          }, 403));
      final error = await capturePaymentError(
        apiWith(mock).syncOnlinePayment('TDI-12-ABC'),
      );
      expect(error.kind, OnlinePaymentErrorKind.forbidden);
    });
  });
}
