import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/models/assistant_models.dart';
import 'package:mobile_project_doa_ibu/models/muthawwif_contact_info.dart';
import 'package:mobile_project_doa_ibu/services/assistant_api.dart';
import 'package:mobile_project_doa_ibu/services/whatsapp_contact_service.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/assistant_controller.dart';

ApiClient _clientWith(Future<http.Response> Function(http.Request) handler) =>
    ApiClient(httpClient: MockClient(handler), baseUrl: 'https://staging.test/api/v1');

http.Response _json(Map<String, dynamic> body, [int code = 200, Map<String, String>? headers]) => http.Response(
      jsonEncode(body),
      code,
      headers: {'content-type': 'application/json', ...?headers},
    );

/// TravelApi butuh ApiClient; stub tipis supaya tes tidak menyentuh storage.
class TravelApiStub {
  TravelApiStub(ApiClient client) : api = TravelApi(client);
  final TravelApi api;
  Future<Map<String, dynamic>> handleSosReport(int id,
          {required String action, required String expectedStatus, String? note}) =>
      api.handleSosReport(id, action: action, expectedStatus: expectedStatus, note: note);
  Future<List<Map<String, dynamic>>> getSosReportsStrict({String? status}) =>
      api.getSosReportsStrict(status: status);
}

void main() {
  group('AssistantApi parsing', () {
    test('answered memuat answer + sources', () async {
      final api = AssistantApi(_clientWith((req) async {
        expect(req.url.path, endsWith('/assistant/chat'));
        expect(jsonDecode(req.body)['message'], 'Apa itu manasik?');
        return _json({
          'data': {
            'status': 'answered',
            'answer': 'Manasik adalah bimbingan ibadah haji.',
            'sources': [
              {'title': 'Panduan Manasik', 'url': 'https://contoh.test/manasik'},
            ],
            'escalation': false,
            'redacted': false,
          }
        });
      }));
      final r = await api.ask('  Apa itu manasik?  ');
      expect(r.status, AssistantStatus.answered);
      expect(r.hasAnswer, isTrue);
      expect(r.sources.single.title, 'Panduan Manasik');
      expect(r.canEscalate, isFalse);
    });

    test('unknown 200 bukan jawaban dan boleh eskalasi', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'data': {
              'status': 'unknown',
              'message': 'Belum ada informasi.',
              'escalation': true,
            }
          })));
      final r = await api.ask('Hotel apa?');
      expect(r.status, AssistantStatus.unknown);
      expect(r.hasAnswer, isFalse);
      expect(r.canEscalate, isTrue);
    });

    test('out_of_scope dipetakan benar', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'data': {'status': 'out_of_scope', 'escalation': true}
          })));
      final r = await api.ask('Cuaca besok?');
      expect(r.status, AssistantStatus.outOfScope);
      expect(r.canEscalate, isTrue);
    });

    test('escalation berupa objek kontak (kontrak backend nyata) diterima', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'data': {
              'status': 'unknown',
              'message': 'Silakan hubungi muthawwif.',
              'escalation': {
                'available': true,
                'muthawwif': {'name': 'Ust. Ahmad'},
                'whatsapp': {'url': 'https://wa.me/6281234567890'},
                'group_whatsapp_url': null,
              },
            }
          })));
      final r = await api.ask('Hotel?');
      expect(r.status, AssistantStatus.unknown);
      expect(r.escalation, isTrue);
      expect(r.canEscalate, isTrue);
    });

    test('objek escalation tidak membuka eskalasi saat status answered', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'data': {
              'status': 'answered',
              'answer': 'Jawaban resmi.',
              'escalation': {'available': true, 'reason': null},
            }
          })));
      final r = await api.ask('Manasik?');
      expect(r.hasAnswer, isTrue);
      expect(r.canEscalate, isFalse);
    });

    test('503 menjadi unavailable (tidak melempar)', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'message': 'Layanan AI sedang sibuk.'
          }, 503)));
      final r = await api.ask('Apa itu ihram?');
      expect(r.status, AssistantStatus.unavailable);
      expect(r.message, 'Layanan AI sedang sibuk.');
      // Tanpa payload kontrak (kontak), kode HTTP 503 saja tidak membuka eskalasi.
      expect(r.canEscalate, isFalse);
    });

    test('503 berbadan HTML tetap unavailable dengan pesan fallback', () async {
      final api = AssistantApi(_clientWith(
        (_) async => http.Response('<html>bad gateway</html>', 503),
      ));
      final r = await api.ask('Apa itu ihram?');
      expect(r.status, AssistantStatus.unavailable);
      expect(r.message, AssistantReply.unavailableFallback.message);
      expect(r.canEscalate, isFalse);
    });

    test('payload hanya berisi message — tanpa profil/dokumen/lokasi', () async {
      late Map<String, dynamic> body;
      late Uri called;
      final api = AssistantApi(_clientWith((req) async {
        called = req.url;
        body = jsonDecode(req.body) as Map<String, dynamic>;
        return _json({'data': {'status': 'answered', 'answer': 'ok'}});
      }));
      await api.ask('Apa itu ihram?');
      expect(body.keys, ['message']);
      expect(body['message'], 'Apa itu ihram?');
      expect(called.query, isEmpty);
    });

    test('status tak dikenal tidak pernah membuka eskalasi', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'data': {
              'status': 'answered_v2',
              'answer': 'Teks tidak boleh dianggap jawaban resmi.',
              'escalation': true,
            }
          })));
      final r = await api.ask('Apa ini?');
      expect(r.status, AssistantStatus.unavailable);
      expect(r.statusRecognized, isFalse);
      expect(r.hasAnswer, isFalse);
      expect(r.canEscalate, isFalse);
    });

    test('status hilang + escalation true tetap tidak boleh eskalasi', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'data': {'answer': 'x', 'escalation': true}
          })));
      final r = await api.ask('Apa ini?');
      expect(r.status, AssistantStatus.unavailable);
      expect(r.canEscalate, isFalse);
    });

    test('payload menyimpang dari kontrak tidak melempar', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'data': {'status': 7, 'answer': 42, 'sources': 'bukan-list'}
          })));
      final r = await api.ask('Apa ini?');
      expect(r.status, AssistantStatus.unavailable);
      expect(r.hasAnswer, isFalse);
      expect(r.sources, isEmpty);
    });

    test('401 menjadi pesan sesi berakhir, bukan jawaban', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'message': 'Unauthenticated.'
          }, 401)));
      await expectLater(
        () => api.ask('Halo'),
        throwsA(isA<AssistantServiceException>()
            .having((e) => e.statusCode, 'statusCode', 401)
            .having((e) => e.message, 'message', contains('Sesi Anda berakhir'))),
      );
    });

    test('403 menjadi pesan tanpa akses', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'message': 'Forbidden'
          }, 403)));
      await expectLater(
        () => api.ask('Halo'),
        throwsA(isA<AssistantServiceException>()
            .having((e) => e.message, 'message', contains('tidak memiliki akses'))),
      );
    });

    test('422 memakai pesan validasi field message', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'message': 'The message field is required.',
            'errors': {
              'message': ['Pertanyaan wajib diisi.']
            }
          }, 422)));
      await expectLater(
        () => api.ask('x'),
        throwsA(isA<AssistantServiceException>()
            .having((e) => e.statusCode, 'statusCode', 422)
            .having((e) => e.message, 'message', 'Pertanyaan wajib diisi.')),
      );
    });

    test('429 memakai Retry-After tanpa membocorkan pesan server', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'message': 'Too Many Requests'
          }, 429, {'retry-after': '30'})));
      await expectLater(
        () => api.ask('Halo'),
        throwsA(isA<AssistantServiceException>()
            .having((e) => e.statusCode, 'statusCode', 429)
            .having((e) => e.retryAfterSeconds, 'retryAfterSeconds', 30)
            .having((e) => e.message, 'message', contains('30 detik'))),
      );
    });

    test('timeout menjadi pesan koneksi, bukan jawaban', () async {
      final api = AssistantApi(_clientWith((_) async => throw TimeoutException('x')));
      await expectLater(
        () => api.ask('Halo'),
        throwsA(isA<AssistantServiceException>().having(
          (e) => e.message,
          'message',
          contains('Periksa koneksi'),
        )),
      );
    });

    test('input kosong dan >1000 karakter tidak mengirim request', () async {
      var calls = 0;
      final api = AssistantApi(_clientWith((_) async {
        calls++;
        return _json({'data': {'status': 'answered', 'answer': 'ok'}});
      }));
      expect(() => api.ask('   '), throwsA(isA<AssistantInputException>()));
      expect(() => api.ask('a' * 1001), throwsA(isA<AssistantInputException>()));
      expect(calls, 0);
    });
  });

  group('AssistantController', () {
    test('double send diabaikan saat request berjalan', () async {
      final gate = Completer<void>();
      var calls = 0;
      final api = AssistantApi(_clientWith((_) async {
        calls++;
        await gate.future;
        return _json({'data': {'status': 'answered', 'answer': 'ok'}});
      }));
      final c = AssistantController(api);
      final first = c.ask('satu');
      expect(c.isBusy, isTrue);
      await c.ask('dua'); // harus no-op
      await Future<void>.delayed(Duration.zero);
      expect(calls, 1);
      gate.complete();
      await first;
      expect(c.state, AssistantChatState.answered);
    });

    test('respons basi dibuang setelah reset', () async {
      final gate = Completer<void>();
      final api = AssistantApi(_clientWith((_) async {
        await gate.future;
        return _json({'data': {'status': 'answered', 'answer': 'lama'}});
      }));
      final c = AssistantController(api);
      final f = c.ask('pertanyaan');
      c.reset();
      gate.complete();
      await f;
      expect(c.state, AssistantChatState.idle);
      expect(c.reply, isNull);
    });

    test('error jaringan menjadi state error dengan pesan jujur', () async {
      final api = AssistantApi(_clientWith((_) async => throw Exception('offline')));
      final c = AssistantController(api);
      await c.ask('halo');
      expect(c.state, AssistantChatState.error);
      expect(c.errorMessage, contains('coba lagi'));
    });

    test('401 menjadi state error tanpa jawaban dan tanpa eskalasi', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'message': 'Unauthenticated.'
          }, 401)));
      final c = AssistantController(api);
      await c.ask('halo');
      expect(c.state, AssistantChatState.error);
      expect(c.errorMessage, contains('Sesi Anda berakhir'));
      expect(c.reply, isNull);
    });
  });

  group('SOS service contract', () {
    test('handling 409 tidak ditelan (konflik status)', () async {
      final api = TravelApiStub(_clientWith((req) async {
        expect(req.method, 'PATCH');
        expect(req.url.path, endsWith('/sos/7/handling'));
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['action'], 'resolve');
        expect(body['expected_status'], 'acknowledged');
        return _json({'message': 'Status report sudah berubah.'}, 409);
      }));
      expect(
        () => api.handleSosReport(7,
            action: 'resolve', expectedStatus: 'acknowledged'),
        throwsA(isA<ApiException>()),
      );
    });

    test('getSosReportsStrict melempar saat server error', () async {
      final api = TravelApiStub(_clientWith((_) async => _json({}, 500)));
      expect(() => api.getSosReportsStrict(), throwsA(isA<ApiException>()));
    });

    test('getSosReportsStrict mengembalikan data apa adanya', () async {
      final api = TravelApiStub(_clientWith((_) async => _json({
            'data': [
              {'id': 9, 'status': 'received'}
            ]
          })));
      final rows = await api.getSosReportsStrict();
      expect(rows.single['id'], 9);
    });
  });

  group('MuthawwifContactInfo', () {
    test('URL wa.me valid diterima, tanpa teks otomatis', () {
      const info = MuthawwifContactInfo(
        available: true,
        whatsappUrl: 'https://wa.me/6281234567890',
      );
      expect(info.hasUsableWhatsApp, isTrue);
      expect(info.whatsappUri!.query, isEmpty);
      expect(info.whatsappUri!.host, 'wa.me');
    });

    test('URL bukan wa.me / berisi teks ditolak', () {
      const bad = MuthawwifContactInfo(
        available: true,
        whatsappUrl: 'https://wa.me/62812?text=halo',
      );
      const worse = MuthawwifContactInfo(
        available: true,
        whatsappUrl: 'https://evil.test/62812',
      );
      const prefilled = MuthawwifContactInfo(
        available: true,
        whatsappUrl: 'https://wa.me/6281234567890?text=halo',
      );
      expect(bad.hasUsableWhatsApp, isFalse);
      expect(worse.hasUsableWhatsApp, isFalse);
      expect(prefilled.hasUsableWhatsApp, isFalse);
    });

    test('available false tetap tidak membuka URL yang dikirim', () {
      const info = MuthawwifContactInfo(
        available: false,
        reason: 'no_contact',
        whatsappUrl: 'https://wa.me/6281234567890',
      );
      expect(info.hasUsableWhatsApp, isFalse);
      expect(info.whatsappUri, isNull);
      expect(info.unavailableLabel, contains('belum mencantumkan'));
    });

    test('tidak available tetap tanpa nomor dan label jujur', () {
      final info = MuthawwifContactInfo.fromJson({
        'available': false,
        'reason': 'no_muthawwif',
      });
      expect(info.hasUsableWhatsApp, isFalse);
      expect(info.unavailableLabel, contains('Belum ada muthawwif'));
    });

    test('grup dipisah dari kontak individu', () {
      final info = MuthawwifContactInfo.fromJson({
        'available': true,
        'whatsapp': {'number': '6281234567890', 'url': 'https://wa.me/6281234567890'},
        'group_whatsapp_url': 'https://chat.whatsapp.com/abc',
      });
      expect(info.whatsappUri.toString(), 'https://wa.me/6281234567890');
      expect(info.groupWhatsappUrl, isNot(info.whatsappUrl));
    });

    test('service hanya membuka URI, tidak mengirim pesan', () async {
      Uri? opened;
      final service = WhatsAppContactService(
        _clientWith((_) async => _json({'data': {}})),
        opener: (uri) async {
          opened = uri;
          return true;
        },
      );
      const info = MuthawwifContactInfo(
        available: true,
        whatsappUrl: 'https://wa.me/6281234567890',
        groupWhatsappUrl: 'https://chat.whatsapp.com/abc',
      );
      expect(await service.openWhatsApp(info), isTrue);
      expect(opened!.scheme, 'https');
      expect(opened!.queryParameters.containsKey('text'), isFalse);
      expect(opened!.toString(), isNot(info.groupWhatsappUrl));
    });

    test('fetch memakai endpoint akun + Bearer token, grup tetap terpisah', () async {
      final client = _clientWith((req) async {
        expect(req.method, 'GET');
        expect(req.url.path, endsWith('/me/muthawwif/contact'));
        expect(req.headers['Authorization'], 'Bearer qa-token');
        return _json({
          'data': {
            'available': true,
            'muthawwif': {'name': 'Ust. Ahmad'},
            'whatsapp': {
              'number': '6281234567890',
              'url': 'https://wa.me/6281234567890',
            },
            'group_whatsapp_url': 'https://chat.whatsapp.com/abc',
          }
        });
      })..token = 'qa-token';
      addTearDown(() => client.token = null);

      final info = await WhatsAppContactService(client).fetch();
      expect(info.available, isTrue);
      expect(info.muthawwifName, 'Ust. Ahmad');
      expect(info.whatsappUri.toString(), 'https://wa.me/6281234567890');
      expect(info.groupWhatsappUrl, 'https://chat.whatsapp.com/abc');
    });

    test('fetch meneruskan 401 sebagai ApiException (bukan kontak kosong)', () async {
      final service = WhatsAppContactService(
        _clientWith((_) async => _json({'message': 'Unauthenticated.'}, 401)),
      );
      await expectLater(
        service.fetch(),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'statusCode', 401)),
      );
    });

    test('opener gagal atau tidak tersedia mengembalikan false', () async {
      final service = WhatsAppContactService(_clientWith((_) async => _json({'data': {}})));
      const info = MuthawwifContactInfo(
        available: true,
        whatsappUrl: 'https://wa.me/6281234567890',
      );
      expect(await service.openWhatsApp(info), isFalse);

      final throwing = WhatsAppContactService(
        _clientWith((_) async => _json({'data': {}})),
        opener: (_) async => throw Exception('no app'),
      );
      expect(await throwing.openWhatsApp(info), isFalse);
    });
  });
}
