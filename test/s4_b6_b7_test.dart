import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/core/uuid.dart';
import 'package:mobile_project_doa_ibu/models/admin_tracking_models.dart';
import 'package:mobile_project_doa_ibu/models/assistant_models.dart';
import 'package:mobile_project_doa_ibu/services/assistant_api.dart';
import 'package:mobile_project_doa_ibu/services/assistant_memory.dart';
import 'package:mobile_project_doa_ibu/services/sos_intent.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/assistant_controller.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/assistant_panel.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/assistant_tokens.dart';
import 'package:mobile_project_doa_ibu/ui/sos/sos_pages.dart';

class MemoryStorage implements AppStorage {
  final Map<String, String> _data = {};
  @override
  void clear() => _data.clear();
  @override
  Future<void> flush() async {}
  @override
  String? get(String key) => _data[key];
  @override
  Future<void> init() async {}
  @override
  void remove(String key) => _data.remove(key);
  @override
  void set(String key, String value) => _data[key] = value;
}

ApiClient _clientWith(Future<http.Response> Function(http.Request) handler) =>
    ApiClient(httpClient: MockClient(handler), baseUrl: 'https://staging.test/api/v1');

http.Response _json(Object body, [int code = 200]) => http.Response(
      jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
    );

TravelApi _api(Future<http.Response> Function(http.Request) handler) =>
    TravelApi(_clientWith(handler));

AdminSosAlert _alert({String status = 'received'}) => AdminSosAlert(
      id: 7,
      jemaahId: 3,
      jemaahName: 'Aminah',
      groupName: 'Rombongan A',
      muthawwifName: 'Ust. Fauzi',
      locationText: 'Lokasi terkirim',
      createdAt: DateTime.now().subtract(const Duration(minutes: 2)),
      status: status,
    );

const _cid = '11111111-1111-4111-8111-111111111111';

void main() {
  group('R4 — redacted List<String>', () {
    test('[] , satu, dan banyak kategori', () {
      final empty = AssistantReply.fromJson({
        'status': 'answered',
        'answer': 'ok',
        'redacted': <String>[],
      });
      expect(empty.redacted, isEmpty);
      expect(empty.wasRedacted, isFalse);

      final one = AssistantReply.fromJson({
        'status': 'answered',
        'answer': 'ok',
        'redacted': ['nik'],
      });
      expect(one.redacted, ['nik']);
      expect(one.wasRedacted, isTrue);

      final many = AssistantReply.fromJson({
        'status': 'answered',
        'answer': 'ok',
        'redacted': ['passport', 'nik', 'phone', 'email', 'location'],
      });
      expect(many.redacted,
          ['passport', 'nik', 'phone', 'email', 'location']);
      expect(many.redacted.length, 5);
    });

    test('payload lama (bool) dan cacat tidak melempar', () {
      for (final raw in [true, false, 'nik', 123, {'a': 1}, null]) {
        final r = AssistantReply.fromJson({
          'status': 'answered',
          'answer': 'ok',
          'redacted': raw,
        });
        expect(r.redacted, isEmpty, reason: 'raw=$raw');
        expect(r.wasRedacted, isFalse);
        expect(r.hasAnswer, isTrue);
      }
      final mixed = AssistantReply.fromJson({
        'status': 'answered',
        'answer': 'ok',
        'redacted': [1, null, '', '  ', {'x': 1}, ' nik ', 'nik', 'phone'],
      });
      expect(mixed.redacted, ['nik', 'phone']);
      expect(mixed.wasRedacted, isTrue);
    });

    testWidgets('indikator UI diturunkan dari redacted.isNotEmpty',
        (tester) async {
      var redacted = <String>[];
      final api = _api((req) async {
        return _json({
          'data': {
            'status': 'answered',
            'answer': 'Jawaban resmi.',
            'redacted': redacted,
          }
        });
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: AssistantPanel(api: api)),
      ));
      await tester.enterText(find.byType(TextField), 'Nik saya?');
      await tester.pump();
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('assistant-redacted')), findsNothing);

      redacted = ['nik', 'phone'];
      await tester.enterText(find.byType(TextField), 'Nik dan hp saya?');
      await tester.pump();
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('assistant-redacted')), findsOneWidget);
      expect(find.textContaining('Data disamarkan: nik, phone'), findsOneWidget);
    });
  });

  group('R4 — status escalated/refused + kontak manusia', () {
    test('escalated membaca reason, available, whatsapp.url, travel_contact', () {
      final reply = AssistantReply.fromJson({
        'status': 'escalated',
        'reason': 'muthawwif_contact',
        'answer': 'Silakan hubungi muthawwif Anda, Ust. Ahmad, lewat WhatsApp 6281234567890.',
        'message': 'Silakan hubungi muthawwif Anda, Ust. Ahmad, lewat WhatsApp 6281234567890.',
        'sources': [],
        'escalation': {
          'available': true,
          'reason': null,
          'muthawwif': {'id': 2, 'name': 'Ust. Ahmad'},
          'whatsapp': {
            'number': '6281234567890',
            'url': 'https://wa.me/6281234567890',
          },
          'group_whatsapp_url': null,
          'travel_contact': {
            'name': 'Travel Doa Ibu',
            'whatsapp': '6285169707291',
            'whatsapp_url': 'https://wa.me/6285169707291',
          },
        },
        'redacted': [],
        'conversation_id': _cid,
      });
      expect(reply.status, AssistantStatus.escalated);
      expect(reply.statusRecognized, isTrue);
      expect(reply.hasAnswer, isFalse);
      expect(reply.isEscalated, isTrue);
      expect(reply.conversationId, _cid);
      expect(reply.escalation, isTrue);
      expect(reply.escalationInfo.available, isTrue);
      expect(reply.escalationInfo.muthawwifName, 'Ust. Ahmad');
      expect(reply.escalationInfo.whatsappUrl, 'https://wa.me/6281234567890');
      expect(reply.escalationReason, 'muthawwif_contact');
      expect(reply.contactKind, AssistantContactKind.muthawwif);
      expect(reply.muthawwifWhatsappUri.toString(),
          'https://wa.me/6281234567890');
      expect(reply.canEscalate, isTrue);
      // answer == message -> satu teks, tidak dobel.
      expect(reply.primaryText, reply.message);
      expect(assistantStatusLabel(AssistantStatus.escalated),
          'Diteruskan ke muthawwif');
      expect(assistantStatusColor(AssistantStatus.escalated),
          const Color(0xFFB45309));
    });

    test('escalated tanpa muthawwif memakai travel_contact (beda dari muthawwif)',
        () {
      final travel = AssistantReply.fromJson({
        'status': 'escalated',
        'reason': 'no_muthawwif',
        'answer': null,
        'message':
            'Anda belum memiliki muthawwif yang ditugaskan. Hubungi admin travel di WhatsApp 6285169707291.',
        'escalation': {
          'available': false,
          'reason': 'no_muthawwif',
          'muthawwif': null,
          'whatsapp': null,
          'group_whatsapp_url': null,
          'travel_contact': {
            'name': 'Travel Doa Ibu',
            'whatsapp': '6285169707291',
            'whatsapp_url': 'https://wa.me/6285169707291',
            'phone': '6285169707291',
            'email': 'halo@contoh.test',
          },
        },
      });
      expect(travel.contactKind, AssistantContactKind.travel);
      expect(travel.escalationInfo.available, isFalse);
      expect(travel.escalationReason, 'no_muthawwif');
      expect(travel.travelWhatsappUri.toString(),
          'https://wa.me/6285169707291');
      expect(travel.muthawwifWhatsappUri, isNull);
      expect(travel.canEscalate, isTrue);
      expect(travel.primaryText, contains('admin travel'));

      // travel_contact dengan URL ber-query/teks otomatis ditolak.
      final unsafe = AssistantReply.fromJson({
        'status': 'escalated',
        'reason': 'no_muthawwif',
        'message': 'Hubungi admin.',
        'escalation': {
          'available': false,
          'reason': 'no_muthawwif',
          'travel_contact': {
            'name': 'Travel',
            'whatsapp_url': 'https://wa.me/6285169707291?text=halo',
          },
        },
      });
      expect(unsafe.travelWhatsappUri, isNull);
      expect(unsafe.contactKind, AssistantContactKind.none);
      expect(unsafe.canEscalate, isFalse);
    });

    test('refused boleh answer null, tampilkan message, tanpa WhatsApp', () {
      final reply = AssistantReply.fromJson({
        'status': 'refused',
        'reason': 'not_allowed',
        'answer': null,
        'message':
            'Maaf, asisten tidak dapat menampilkan data pribadi jemaah lain.',
        'escalation': {
          'available': true,
          'muthawwif': {'name': 'Ust. Ahmad'},
          'whatsapp': {'url': 'https://wa.me/6281234567890'},
        },
      });
      expect(reply.status, AssistantStatus.refused);
      expect(reply.statusRecognized, isTrue);
      expect(reply.hasAnswer, isFalse);
      expect(reply.isRefused, isTrue);
      expect(reply.primaryText, contains('tidak dapat menampilkan'));
      expect(reply.canEscalate, isFalse);
      expect(assistantStatusLabel(AssistantStatus.refused),
          'Permintaan ditolak asisten');
      expect(assistantStatusColor(AssistantStatus.refused),
          const Color(0xFFB3261E));
    });

    test('eskalasi tidak diaktifkan hanya dari kode HTTP', () async {
      final plain503 = AssistantApi(_clientWith(
        (_) async => _json({'message': 'Layanan AI sedang sibuk.'}, 503),
      ));
      final r1 = await plain503.ask('Halo');
      expect(r1.status, AssistantStatus.unavailable);
      expect(r1.canEscalate, isFalse);

      final html503 = AssistantApi(_clientWith(
        (_) async => http.Response('<html>bad gateway</html>', 503),
      ));
      final r2 = await html503.ask('Halo');
      expect(r2.status, AssistantStatus.unavailable);
      expect(r2.canEscalate, isFalse);

      // 503 berpayload kontrak tetap membawa status/kontak/redacted.
      final structured = AssistantApi(_clientWith(
        (_) async => _json({
          'data': {
            'status': 'unavailable',
            'message': 'Layanan AI belum tersedia.',
            'conversation_id': _cid,
            'redacted': ['nik'],
            'escalation': {
              'available': true,
              'reason': null,
              'whatsapp': {'url': 'https://wa.me/6281234567890'},
            },
          }
        }, 503),
      ));
      final r3 = await structured.ask('Halo');
      expect(r3.status, AssistantStatus.unavailable);
      expect(r3.canEscalate, isTrue);
      expect(r3.redacted, ['nik']);
      expect(r3.conversationId, _cid);
    });

    test('controller memetakan state escalated dan refused', () async {
      var status = 'escalated';
      final api = AssistantApi(_clientWith((_) async => _json({
            'data': {'status': status, 'message': 'x', 'escalation': true}
          })));
      final c = AssistantController(api);
      await c.ask('satu');
      expect(c.state, AssistantChatState.escalated);
      status = 'refused';
      await c.ask('dua');
      expect(c.state, AssistantChatState.refused);
    });

    testWidgets('escalated satu bubble, CTA muthawwif/travel dibedakan',
        (tester) async {
      var payload = <String, dynamic>{
        'data': {
          'status': 'escalated',
          'answer': 'Silakan hubungi muthawwif Anda.',
          'message': 'Silakan hubungi muthawwif Anda.',
          'escalation': {
            'available': true,
            'muthawwif': {'name': 'Ust. Ahmad'},
            'whatsapp': {'url': 'https://wa.me/6281234567890'},
          },
        }
      };
      final api = _api((_) async => _json(payload));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: AssistantPanel(api: api)),
      ));
      await tester.enterText(find.byType(TextField), 'Saya tersesat');
      await tester.pump();
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pumpAndSettle();
      // Satu bubble walau answer == message.
      expect(find.textContaining('Silakan hubungi muthawwif Anda.'),
          findsOneWidget);
      expect(find.byKey(const ValueKey('assistant-status-escalated')),
          findsOneWidget);
      expect(find.text('Hubungi Muthawwif via WhatsApp'), findsOneWidget);
      expect(find.byKey(const ValueKey('assistant-escalation-travel')),
          findsNothing);

      payload = <String, dynamic>{
        'data': {
          'status': 'escalated',
          'reason': 'no_muthawwif',
          'message': 'Anda belum memiliki muthawwif. Hubungi admin travel.',
          'escalation': {
            'available': false,
            'reason': 'no_muthawwif',
            'muthawwif': null,
            'whatsapp': null,
            'travel_contact': {
              'name': 'Travel Doa Ibu',
              'whatsapp': '6285169707291',
              'whatsapp_url': 'https://wa.me/6285169707291',
            },
          },
        }
      };
      await tester.enterText(find.byType(TextField), 'Hubungkan muthawwif');
      await tester.pump();
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('assistant-escalation-travel')),
          findsOneWidget);
      expect(find.text('Hubungi Admin Travel via WhatsApp'), findsOneWidget);
      expect(find.text('Hubungi Muthawwif via WhatsApp'), findsNothing);
      expect(find.textContaining('Kontak muthawwif belum tersedia'),
          findsOneWidget);

      payload = <String, dynamic>{
        'data': {
          'status': 'refused',
          'answer': null,
          'message': 'Maaf, asisten tidak dapat menampilkan NIK.',
          'escalation': true,
        }
      };
      await tester.enterText(find.byType(TextField), 'Berapa NIK jemaah lain?');
      await tester.pump();
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('assistant-status-refused')),
          findsOneWidget);
      expect(find.textContaining('tidak dapat menampilkan NIK'),
          findsOneWidget);
      expect(find.textContaining('Hubungi Muthawwif'), findsNothing);
      expect(find.textContaining('Hubungi Admin Travel'), findsNothing);
    });
  });

  group('R4 — memori percakapan server-side', () {
    test('POST pertama tanpa conversation_id; lanjutan memakai id dari server',
        () async {
      final bodies = <Map<String, dynamic>>[];
      var calls = 0;
      final api = AssistantApi(_clientWith((req) async {
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        calls++;
        return _json({
          'data': {
            'status': 'answered',
            'answer': 'Jawaban $calls',
            'conversation_id': _cid,
            'redacted': [],
          }
        });
      }));
      final c = AssistantController(api);
      await c.ask('pertama');
      expect(bodies.single.keys.toList(), ['message']);
      expect(c.conversationId, _cid);
      await c.ask('kedua');
      expect(bodies[1].keys.toSet(), {'message', 'conversation_id'});
      expect(bodies[1]['conversation_id'], _cid);
      // Tidak ada riwayat/profil/NIK/paspor/GPS yang dikirim dari FE.
      expect(bodies[1].keys.toList(), ['message', 'conversation_id']);
      c.startNewConversation();
      await c.ask('sesi baru');
      expect(bodies[2].keys.toList(), ['message']);
    });

    test('404 conversation_id dibersihkan; percobaan berikut mulai sesi baru',
        () async {
      final bodies = <Map<String, dynamic>>[];
      var first = true;
      final api = AssistantApi(_clientWith((req) async {
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        if (first) {
          first = false;
          return _json({
            'data': {
              'status': 'answered',
              'answer': 'ok',
              'conversation_id': _cid,
            }
          });
        }
        if (bodies.length == 2) {
          return _json({'message': 'Not Found'}, 404);
        }
        return _json({
          'data': {
            'status': 'answered',
            'answer': 'baru',
            'conversation_id': '22222222-2222-4222-8222-222222222222',
          }
        });
      }));
      final c = AssistantController(api);
      await c.ask('satu');
      expect(c.conversationId, _cid);
      await c.ask('dua');
      expect(c.state, AssistantChatState.error);
      expect(c.errorMessage, contains('tidak ditemukan'));
      expect(c.conversationId, isNull);
      await c.ask('tiga');
      expect(bodies.last.containsKey('conversation_id'), isFalse);
    });

    test('GET conversations: pagination, detail, dan 404', () async {
      final paths = <String>[];
      final api = AssistantApi(_clientWith((req) async {
        paths.add(req.url.toString());
        if (req.url.path.endsWith('/assistant/conversations')) {
          final page = int.tryParse(req.url.queryParameters['page'] ?? '1') ?? 1;
          return _json({
            'data': [
              {
                'id': 'aaaa1111-1111-4111-8111-111111111111',
                'title': 'Sesi $page',
                'messages_count': 2,
                'last_message_at': '2026-12-15T01:00:00+07:00',
                'created_at': '2026-12-15T01:00:00+07:00',
              }
            ],
            'meta': {
              'current_page': page,
              'last_page': 2,
              'per_page': 10,
              'total': 2,
            },
          });
        }
        if (req.url.path.endsWith('/tidak-ada')) {
          return _json({'message': 'Not Found'}, 404);
        }
        return _json({
          'data': {
            'id': 'aaaa1111-1111-4111-8111-111111111111',
            'title': 'Sesi 1',
            'last_message_at': '2026-12-15T01:00:00+07:00',
            'messages': [
              {'id': 1, 'role': 'user', 'content': 'Halo', 'status': null},
              {
                'id': 2,
                'role': 'assistant',
                'content': 'Hai juga',
                'status': 'answered',
              },
            ],
          }
        });
      }));

      final p1 = await api.listConversations(page: 1, perPage: 10);
      expect(p1.items.single.title, 'Sesi 1');
      expect(p1.currentPage, 1);
      expect(p1.lastPage, 2);
      expect(p1.hasMore, isTrue);
      final p2 = await api.listConversations(page: 2, perPage: 10);
      expect(p2.items.single.title, 'Sesi 2');
      expect(p2.hasMore, isFalse);
      expect(paths.first, contains('page=1'));
      expect(paths.first, contains('per_page=10'));

      final detail = await api.getConversation(
          'aaaa1111-1111-4111-8111-111111111111');
      expect(detail!.messages.length, 2);
      expect(detail.messages.first.isUser, isTrue);
      expect(detail.messages.last.tone, AssistantStatus.answered);

      final missing = await api.getConversation('tidak-ada');
      expect(missing, isNull);
    });

    test('logout membersihkan conversation_id tersimpan', () async {
      AssistantConversationMemory.shared.setConversationId(1, _cid);
      expect(AssistantConversationMemory.shared.conversationIdFor(1), _cid);
      final api = _api((_) async => _json({}));
      await api.logout();
      expect(AssistantConversationMemory.shared.conversationIdFor(1), isNull);
    });

    testWidgets('panel menyimpan id & memuat ulang riwayat dari server',
        (tester) async {
      final memory = AssistantConversationMemory();
      final bodies = <Map<String, dynamic>>[];
      final api = _api((req) async {
        if (req.method == 'POST' && req.url.path.endsWith('/assistant/chat')) {
          bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
          return _json({
            'data': {
              'status': 'answered',
              'answer': 'Jawaban server',
              'conversation_id': _cid,
              'redacted': [],
            }
          });
        }
        if (req.method == 'GET' &&
            req.url.path.endsWith('/assistant/conversations/$_cid')) {
          return _json({
            'data': {
              'id': _cid,
              'title': 'Pertanyaan pertama',
              'last_message_at': '2026-12-15T01:00:00+07:00',
              'messages': [
                {'id': 1, 'role': 'user', 'content': 'Pertanyaan pertama'},
                {
                  'id': 2,
                  'role': 'assistant',
                  'content': 'Jawaban server',
                  'status': 'answered',
                },
              ],
            }
          });
        }
        return _json({'message': 'not found'}, 404);
      });

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AssistantPanel(
            api: api,
            memory: memory,
            conversationUserId: 1,
          ),
        ),
      ));
      await tester.enterText(find.byType(TextField), 'Pertanyaan pertama');
      await tester.pump();
      await tester.tap(find.byTooltip('Kirim'));
      await tester.pumpAndSettle();
      expect(bodies.single.keys.toList(), ['message']);
      expect(memory.conversationIdFor(1), _cid);
      expect(find.textContaining('Jawaban server'), findsOneWidget);

      // Panel ditutup lalu dibuka lagi: riwayat diambil dari server (bukan
      // disalin ke perangkat).
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AssistantPanel(
            api: api,
            memory: memory,
            conversationUserId: 1,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pertanyaan pertama'), findsWidgets);
      expect(find.textContaining('Jawaban server'), findsOneWidget);

      // Akun lain tidak membawa sesi akun sebelumnya.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AssistantPanel(
            api: api,
            memory: memory,
            conversationUserId: 2,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('Jawaban server'), findsNothing);
    });

    testWidgets('panel: 404 sesi tersimpan dibersihkan dan diberi tahu',
        (tester) async {
      final memory = AssistantConversationMemory();
      memory.setConversationId(1, _cid);
      var detailCalls = 0;
      final api = _api((req) async {
        detailCalls++;
        return _json({'message': 'Not Found'}, 404);
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AssistantPanel(
            api: api,
            memory: memory,
            conversationUserId: 1,
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(detailCalls, 1);
      expect(memory.conversationIdFor(1), isNull);
      expect(find.textContaining('tidak ditemukan'), findsOneWidget);
    });

    testWidgets('riwayat: daftar berpagina, buka sesi, dan percakapan baru',
        (tester) async {
      final memory = AssistantConversationMemory();
      final paths = <String>[];
      final api = _api((req) async {
        paths.add('${req.method} ${req.url}');
        if (req.method == 'GET' &&
            req.url.path.endsWith('/assistant/conversations')) {
          final page = int.tryParse(req.url.queryParameters['page'] ?? '1') ?? 1;
          return _json({
            'data': [
              {
                'id': page == 1
                    ? 'aaaa1111-1111-4111-8111-111111111111'
                    : 'bbbb2222-2222-4222-8222-222222222222',
                'title': page == 1 ? 'Sesi lama' : 'Sesi kedua',
                'messages_count': 2,
                'last_message_at': '2026-12-15T01:00:00+07:00',
              }
            ],
            'meta': {
              'current_page': page,
              'last_page': 2,
              'per_page': 1,
              'total': 2,
            },
          });
        }
        if (req.method == 'GET' &&
            req.url.path.contains('/assistant/conversations/')) {
          return _json({
            'data': {
              'id': 'aaaa1111-1111-4111-8111-111111111111',
              'title': 'Sesi lama',
              'messages': [
                {'id': 1, 'role': 'user', 'content': 'Isi sesi lama'},
                {
                  'id': 2,
                  'role': 'assistant',
                  'content': 'Balasan lama',
                  'status': 'answered',
                },
              ],
            }
          });
        }
        return _json({'message': '404'}, 404);
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AssistantPanel(
            api: api,
            memory: memory,
            conversationUserId: 1,
          ),
        ),
      ));
      await tester.tap(find.byTooltip('Riwayat'));
      await tester.pumpAndSettle();
      expect(find.text('Riwayat Percakapan'), findsOneWidget);
      expect(find.text('Sesi lama'), findsOneWidget);
      await tester.tap(find.text('Muat lebih banyak'));
      await tester.pumpAndSettle();
      expect(find.text('Sesi kedua'), findsOneWidget);

      await tester.tap(find.text('Sesi lama'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Isi sesi lama'), findsOneWidget);
      expect(find.textContaining('Balasan lama'), findsOneWidget);
      expect(memory.conversationIdFor(1), 'aaaa1111-1111-4111-8111-111111111111');

      // Percakapan baru: hapus id tersimpan.
      await tester.tap(find.byTooltip('Riwayat'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Percakapan baru'));
      await tester.pumpAndSettle();
      expect(memory.conversationIdFor(1), isNull);
      expect(find.textContaining('Isi sesi lama'), findsNothing);
    });
  });

  group('R4 — UUID v4 & idempotensi SOS', () {
    test('UUID v4 sesuai kontrak Idempotency-Key backend', () {
      for (var i = 0; i < 100; i++) {
        final key = SosSender.newKey();
        expect(key, matches(uuidV4Pattern));
        expect(key, matches(sosIdempotencyKeyPattern));
        expect(key.length, 36);
      }
      final keys = List.generate(50, (_) => generateUuidV4());
      expect(keys.toSet().length, 50);
      final deterministic = generateUuidV4(random: Random(42));
      expect(deterministic, matches(uuidV4Pattern));
      expect(deterministic[14], '4');
      expect('89ab'.contains(deterministic[19]), isTrue);
      expect(generateUuidV4(random: Random(42)), deterministic);
    });

    test('dua intent baru beda UUID; retry identik; replay 200 tidak buat baru',
        () async {
      final storage = MemoryStorage();
      final keys = <String>[];
      final bodies = <String>[];
      var attempt = 0;
      final api = _api((req) async {
        keys.add(req.headers['Idempotency-Key'] ??
            req.headers['idempotency-key'] ??
            '');
        bodies.add(req.body);
        attempt++;
        if (attempt == 1) return _json({'data': {'id': 11, 'status': 'received'}}, 201);
        if (attempt == 2) return _json({'message': 'sibuk'}, 503);
        return _json({
          'data': {'id': 12, 'status': 'received'},
          'replayed': true,
        });
      });
      final sender = SosSender(api, store: SosIntentStore(storage));
      final first = await sender.send(
        userId: 7,
        message: 'A',
        latitude: 1,
        longitude: 2,
      );
      expect(first.isSuccess, isTrue);
      final second = await sender.send(
        userId: 7,
        message: 'B',
        latitude: 3,
        longitude: 4,
      );
      expect(second.isSuccess, isFalse);
      final retry = await sender.send(
        userId: 7,
        message: 'pesan baru tidak dipakai saat retry',
        latitude: 9,
        longitude: 9,
      );
      expect(retry.status, SosSendStatus.replayed);
      expect(keys.length, 3);
      expect(keys[0], matches(uuidV4Pattern));
      expect(keys[1], matches(uuidV4Pattern));
      expect(keys[0], isNot(keys[1]));
      expect(keys[1], keys[2]);
      expect(bodies[1], bodies[2]);
      expect(SosIntentStore(storage).load(7), isNull);
    });

    test('409: alasan dibaca, intent+UUID dipertahankan, tidak diganti otomatis',
        () async {
      final storage = MemoryStorage();
      final keys = <String>[];
      final bodies = <String>[];
      var attempt = 0;
      final api = _api((req) async {
        keys.add(req.headers['Idempotency-Key'] ?? '');
        bodies.add(req.body);
        attempt++;
        if (attempt == 1) {
          return _json({
            'message': 'Laporan ini sudah diperbarui petugas lain.',
            'code': 'sos_status_changed',
          }, 409);
        }
        return _json({'data': {'id': 11, 'status': 'received'}}, 201);
      });
      final sender = SosSender(api, store: SosIntentStore(storage));
      final first = await sender.send(
        userId: 7,
        message: 'Tolong',
        latitude: 1,
        longitude: 2,
      );
      expect(first.status, SosSendStatus.conflict);
      expect(first.message, contains('petugas lain'));
      expect(SosIntentStore(storage).load(7), isNotNull);
      final second = await sender.send(
        userId: 7,
        message: 'berbeda',
        latitude: 5,
        longitude: 6,
      );
      expect(second.isSuccess, isTrue);
      expect(keys.length, 2);
      expect(keys[0], keys[1]);
      expect(keys[0], matches(uuidV4Pattern));
      expect(bodies[0], bodies[1]);
    });
  });

  group('R4 — pembatalan SOS via POST /me/sos/cancel', () {
    test('sukses: tanpa parameter id, data.id & status dibaca', () async {
      late http.Request seen;
      final api = _api((req) async {
        seen = req;
        return _json({
          'message': 'Panggilan darurat dibatalkan.',
          'data': {
            'id': 99,
            'status': 'resolved',
            'status_label': 'Selesai ditangani',
          },
        });
      });
      final outcome = await api.cancelActiveSos();
      expect(outcome.status, SosCancelStatus.cancelled);
      expect(outcome.isCancelled, isTrue);
      expect(outcome.reportId, 99);
      expect(outcome.reportStatus, 'resolved');
      expect(seen.method, 'POST');
      expect(seen.url.path, endsWith('/me/sos/cancel'));
      expect(seen.url.query, isEmpty);
      expect(seen.body, '{}');
    });

    test('data null -> tidak ada laporan aktif (bukan sukses palsu)', () async {
      final api = _api((_) async => _json({
            'message': 'Tidak ada SOS aktif untuk dibatalkan.',
            'data': null,
          }));
      final outcome = await api.cancelActiveSos();
      expect(outcome.status, SosCancelStatus.none);
      expect(outcome.isCancelled, isFalse);
      expect(outcome.message, contains('Tidak ada SOS aktif'));
    });

    test('gagal server/jaringan/izin diklasifikasikan jujur', () async {
      final s500 = await _api((_) async => _json({'message': 'err'}, 500))
          .cancelActiveSos();
      expect(s500.status, SosCancelStatus.failed);
      expect(s500.isCancelled, isFalse);
      expect(s500.message, contains('gagal'));

      final s403 = await _api((_) async => _json({'message': 'no'}, 403))
          .cancelActiveSos();
      expect(s403.status, SosCancelStatus.rejected);
      expect(s403.message, contains('tidak berhak'));

      final offline = await _api((_) async => throw Exception('offline'))
          .cancelActiveSos();
      expect(offline.status, SosCancelStatus.failed);
      expect(offline.message, contains('Periksa koneksi'));
    });

    test('resolved petugas vs dibatalkan jemaah dibedakan dari updates/ack',
        () {
      final cancelledBeforeAck = AdminSosAlert.fromJson({
        'id': 7,
        'status': 'resolved',
        'handling': {
          'acknowledged_at': null,
          'updates': [
            {
              'action': 'cancel',
              'from_status': 'received',
              'to_status': 'resolved',
              'note': 'Dibatalkan oleh jemaah.',
              'actor': {'id': 3, 'name': 'Aminah', 'role': 'jemaah'},
            }
          ],
        },
      });
      expect(cancelledBeforeAck.cancelledByReporter, isTrue);
      expect(cancelledBeforeAck.acknowledgedByOfficer, isFalse);
      expect(sosReportStatusLabel(cancelledBeforeAck),
          'Dibatalkan oleh jemaah');
      expect(sosReportStatusLabel(cancelledBeforeAck),
          isNot(contains('Ditanggapi')));

      final cancelledAfterAck = AdminSosAlert.fromJson({
        'id': 7,
        'status': 'resolved',
        'handling': {
          'acknowledged_at': '2026-12-15T01:00:00+07:00',
          'updates': [
            {
              'action': 'acknowledge',
              'actor': {'id': 2, 'name': 'Ust. Fauzi', 'role': 'muthawwif'},
            },
            {
              'action': 'cancel',
              'actor': {'id': 3, 'name': 'Aminah', 'role': 'jemaah'},
            },
          ],
        },
      });
      expect(cancelledAfterAck.cancelledByReporter, isTrue);
      expect(cancelledAfterAck.acknowledgedByOfficer, isTrue);
      expect(sosReportStatusLabel(cancelledAfterAck),
          'Ditanggapi petugas, lalu dibatalkan oleh jemaah');

      final resolvedByOfficer = AdminSosAlert.fromJson({
        'id': 7,
        'status': 'resolved',
        'handling': {
          'acknowledged_at': '2026-12-15T01:00:00+07:00',
          'resolved_by': {'id': 2, 'name': 'Ust. Fauzi', 'role': 'muthawwif'},
          'updates': [
            {
              'action': 'resolve',
              'actor': {'id': 2, 'name': 'Ust. Fauzi', 'role': 'muthawwif'},
            }
          ],
        },
      });
      expect(resolvedByOfficer.cancelledByReporter, isFalse);
      expect(sosReportStatusLabel(resolvedByOfficer), 'Selesai');
    });

    testWidgets('daftar petugas menampilkan label pembatalan jemaah', (tester) async {
      final api = _api((_) async => _json({
            'data': [
              {
                'id': 7,
                'status': 'resolved',
                'reporter': {'id': 3, 'name': 'Aminah'},
                'group': {'group_name': 'Rombongan A'},
                'handling': {
                  'acknowledged_at': null,
                  'updates': [
                    {
                      'action': 'cancel',
                      'actor': {'id': 3, 'name': 'Aminah', 'role': 'jemaah'},
                    }
                  ],
                },
              }
            ]
          }));
      await tester.pumpWidget(MaterialApp(home: SosListPage(api: api)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Dibatalkan oleh jemaah'), findsOneWidget);
      expect(find.textContaining('Ditanggapi petugas'), findsNothing);
    });
  });

  group('R4 — sinkronisasi status petugas (PATCH /sos/{id}/handling)', () {
    testWidgets('respons tanpa status tidak ditampilkan sebagai sukses',
        (tester) async {
      var updated = 0;
      var conflicts = 0;
      final api = _api((_) async => _json({'data': {'id': 7}}));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SosHandlingActions(
            api: api,
            report: _alert(),
            onUpdated: () => updated++,
            onConflict: () => conflicts++,
          ),
        ),
      ));
      await tester.tap(find.text('Tangani Laporan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ya'));
      await tester.pumpAndSettle();
      expect(find.textContaining('tidak memuat status terbaru'), findsOneWidget);
      expect(find.textContaining('Status laporan diperbarui server'), findsNothing);
      expect(updated, 0);
      expect(conflicts, 1);
    });

    testWidgets('status sukses diambil dari respons server, aksi tetap PATCH handling',
        (tester) async {
      var updated = 0;
      late Map<String, dynamic> sent;
      final apiLog = <String>[];
      final api = _api((req) async {
        apiLog.add('${req.method} ${req.url.path}');
        sent = jsonDecode(req.body) as Map<String, dynamic>;
        return _json({'data': {'id': 7, 'status': 'resolved'}});
      });
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SosHandlingActions(
            api: api,
            report: _alert(status: 'acknowledged'),
            onUpdated: () => updated++,
          ),
        ),
      ));
      await tester.tap(find.text('Selesaikan Laporan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ya'));
      await tester.pumpAndSettle();
      expect(sent['action'], 'resolve');
      expect(sent['expected_status'], 'acknowledged');
      expect(find.textContaining('Status laporan diperbarui server: Selesai'),
          findsOneWidget);
      expect(updated, 1);
      expect(apiLog.single, 'PATCH /api/v1/sos/7/handling');
      expect(apiLog.any((e) => e.contains('/me/sos/cancel')), isFalse);
    });

    testWidgets('daftar memuat ulang status dari server setelah acknowledge',
        (tester) async {
      var serverStatus = 'received';
      final patchBodies = <Map<String, dynamic>>[];
      final api = _api((req) async {
        if (req.method == 'PATCH' &&
            req.url.path.endsWith('/sos/7/handling')) {
          patchBodies.add(jsonDecode(req.body) as Map<String, dynamic>);
          serverStatus = 'acknowledged';
          return _json({
            'data': {'id': 7, 'status': serverStatus}
          });
        }
        if (req.method == 'GET' && req.url.path.endsWith('/sos')) {
          return _json({
            'data': [
              {
                'id': 7,
                'status': serverStatus,
                'delivery': {'received_at': '2026-12-15T01:00:00+07:00'},
                'reporter': {'id': 3, 'name': 'Aminah'},
                'group': {'group_name': 'Rombongan A'},
              }
            ]
          });
        }
        return _json({}, 404);
      });
      await tester.pumpWidget(MaterialApp(home: SosListPage(api: api)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Diterima server'), findsOneWidget);

      await tester.tap(find.byType(ListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tangani'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ya'));
      await tester.pumpAndSettle();

      expect(patchBodies.single['action'], 'acknowledge');
      expect(patchBodies.single['expected_status'], 'received');
      expect(find.textContaining('Ditanggapi petugas'), findsOneWidget);
      expect(find.textContaining('Diterima server'), findsNothing);
    });

    testWidgets('polling memperbarui status dan tidak mengosongkan saat error',
        (tester) async {
      var getCount = 0;
      final api = _api((req) async {
        getCount++;
        if (getCount == 1) {
          return _json({
            'data': [
              {
                'id': 7,
                'status': 'received',
                'reporter': {'id': 3, 'name': 'Aminah'},
                'group': {'group_name': 'Rombongan A'},
              }
            ]
          });
        }
        if (getCount == 2) {
          return _json({
            'data': [
              {
                'id': 7,
                'status': 'acknowledged',
                'reporter': {'id': 3, 'name': 'Aminah'},
                'group': {'group_name': 'Rombongan A'},
              }
            ]
          });
        }
        return _json({'message': 'error'}, 500);
      });
      await tester.pumpWidget(MaterialApp(
        home: SosListPage(
          api: api,
          pollInterval: const Duration(seconds: 1),
        ),
      ));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Diterima server'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.textContaining('Ditanggapi petugas'), findsOneWidget);

      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.textContaining('Ditanggapi petugas'), findsOneWidget);
      expect(find.textContaining('gagal dimuat'), findsNothing);

      await tester.pumpWidget(const SizedBox());
    });
  });
}
