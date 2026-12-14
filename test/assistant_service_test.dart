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

http.Response _json(Map<String, dynamic> body, [int code = 200]) => http.Response(
      jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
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

    test('503 menjadi unavailable (tidak melempar)', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'message': 'Layanan AI sedang sibuk.'
          }, 503)));
      final r = await api.ask('Apa itu ihram?');
      expect(r.status, AssistantStatus.unavailable);
      expect(r.message, 'Layanan AI sedang sibuk.');
      expect(r.canEscalate, isTrue);
    });

    test('422 tetap melempar ApiException', () async {
      final api = AssistantApi(_clientWith((_) async => _json({
            'message': 'The message field is required.',
            'errors': {
              'message': ['The message field is required.']
            }
          }, 422)));
      expect(() => api.ask('x'), throwsA(isA<ApiException>()));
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
      expect(bad.hasUsableWhatsApp, isFalse);
      expect(worse.hasUsableWhatsApp, isFalse);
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
      );
      expect(await service.openWhatsApp(info), isTrue);
      expect(opened!.scheme, 'https');
      expect(opened!.queryParameters.containsKey('text'), isFalse);
    });

    test('opener gagal atau tidak tersedia mengembalikan false', () async {
      final service = WhatsAppContactService(_clientWith((_) async => _json({'data': {}})));
      const info = MuthawwifContactInfo(
        available: true,
        whatsappUrl: 'https://wa.me/6281234567890',
      );
      expect(await service.openWhatsApp(info), isFalse);
    });
  });
}
