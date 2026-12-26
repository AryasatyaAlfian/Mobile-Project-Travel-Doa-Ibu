import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/assistant/assistant_panel.dart';

TravelApi _api(Future<http.Response> Function(http.Request) handler) => TravelApi(
      ApiClient(httpClient: MockClient(handler), baseUrl: 'https://staging.test/api/v1'),
    );

http.Response _json(Object body, [int code = 200]) => http.Response(
      jsonEncode(body),
      code,
      headers: {'content-type': 'application/json'},
    );

void main() {
  testWidgets('sapaan memakai nama akun, chip saran tidak dikarang', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AssistantPanel(
          api: _api((_) async => _json({'data': {}})),
          userName: 'Aminah',
        ),
      ),
    ));
    expect(find.textContaining('Aminah'), findsWidgets);
    expect(find.text('Dokumen apa saja yang diperlukan?'), findsOneWidget);
    expect(find.text('Apakah ada manasik umrah sebelum keberangkatan?'), findsOneWidget);
    expect(find.text('Dokumen apa saja yang diperlukan?'), findsOneWidget);
  });

  testWidgets('keadaan awal panel sesuai frame Figma 669:1069', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AssistantPanel(
          api: _api((_) async => _json({'data': {}})),
          userName: 'Zara',
        ),
      ),
    ));
    expect(find.text('Asisten AI Doa Ibu'), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
    expect(find.text('Hari ini'), findsOneWidget);
    expect(
      find.text("Assalamu'alaikum, Zara! Saya Asisten AI Doa Ibu. Ada yang bisa saya bantu seputar paket perjalanan Anda?"),
      findsOneWidget,
    );
    expect(find.text('Pertanyaan yang sering ditanyakan'), findsOneWidget);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.hintText, 'Tulis pertanyaan Anda…');
  });

  testWidgets('jawaban answered tampil sebagai bubble asisten', (tester) async {
    final api = _api((req) async => _json({
          'data': {
            'status': 'answered',
            'answer': 'Manasik adalah bimbingan ibadah sebelum keberangkatan.',
            'sources': [],
          }
        }));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AssistantPanel(api: api))));
    await tester.enterText(find.byType(TextField), 'Apa itu manasik?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.textContaining('bimbingan ibadah'), findsOneWidget);
  });

  testWidgets('unknown tidak ditampilkan sebagai jawaban resmi', (tester) async {
    final api = _api((_) async => _json({
          'data': {'status': 'unknown', 'message': 'Belum ada informasi.', 'escalation': true}
        }));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AssistantPanel(api: api))));
    await tester.enterText(find.byType(TextField), 'Hotel?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Belum ada informasi'), findsOneWidget);
    expect(find.textContaining('Hubungi Muthawwif'), findsOneWidget);
  });

  testWidgets('503 menampilkan status tidak tersedia, bukan jawaban', (tester) async {
    final api = _api((_) async => _json({'message': 'Layanan sibuk'}, 503));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AssistantPanel(api: api))));
    await tester.enterText(find.byType(TextField), 'Halo');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Layanan sibuk'), findsOneWidget);
    expect(find.textContaining('Hubungi Muthawwif'), findsOneWidget);
  });

  testWidgets('escalation objek kontak dari backend menampilkan WhatsApp',
      (tester) async {
    final api = _api((_) async => _json({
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
        }));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Hotel?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hubungi Muthawwif'), findsOneWidget);
  });

  testWidgets('kontak kosong menampilkan alasan jujur tanpa nomor', (tester) async {
    final api = _api((req) async {
      if (req.url.path.contains('muthawwif/contact')) {
        return _json({
          'data': {'available': false, 'reason': 'no_contact'}
        });
      }
      return _json({
        'data': {'status': 'unknown', 'message': 'Tidak ada info.', 'escalation': true}
      });
    });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: AssistantPanel(api: api))));
    await tester.enterText(find.byType(TextField), 'Tanya');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Hubungi Muthawwif'));
    await tester.pumpAndSettle();
    expect(find.textContaining('belum mencantumkan kontak'), findsOneWidget);
  });

  testWidgets('CTA Lihat Paket Umrah muncul hanya saat sumber package', (tester) async {
    var opened = false;
    final api = _api((_) async => _json({
          'data': {
            'status': 'answered',
            'answer': 'Berikut paket yang tersedia.',
            'sources': [
              {'id': 'package-3', 'type': 'package', 'title': 'Paket Umrah 9 Hari'}
            ],
          }
        }));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AssistantPanel(api: api, onViewPackages: () => opened = true),
      ),
    ));
    await tester.enterText(find.byType(TextField), 'Paket apa saja?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.text('Lihat Paket Umrah'), findsOneWidget);
    await tester.tap(find.text('Lihat Paket Umrah'));
    await tester.pumpAndSettle();
    expect(opened, isTrue);
  });

  testWidgets('CTA tidak muncul untuk jawaban tanpa sumber package', (tester) async {
    final api = _api((_) async => _json({
          'data': {'status': 'answered', 'answer': 'Manasik adalah...', 'sources': []}
        }));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Apa itu manasik?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.text('Lihat Paket Umrah'), findsNothing);
  });

  testWidgets('kartu paket dari katalog resmi untuk sumber package-<id>', (tester) async {
    final api = _api((req) async {
      if (req.url.path.contains('/packages')) {
        return _json({
          'data': [
            {
              'id': 3,
              'name': 'Paket Umrah 9 Hari',
              'slug': 'paket-umrah-9-hari',
              'formatted_price': 'Rp 32.500.000',
              'duration': '9 Hari',
            }
          ],
          'meta': {'current_page': 1, 'last_page': 1}
        });
      }
      return _json({
        'data': {
          'status': 'answered',
          'answer': 'Ada beberapa paket.',
          'sources': [
            {'id': 'package-3', 'type': 'package', 'title': 'Paket Umrah'}
          ],
        }
      });
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Paket?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.text('Paket Umrah 9 Hari'), findsOneWidget);
    expect(find.textContaining('32.500.000'), findsOneWidget);
  });

  testWidgets('id package malformed tidak membuat kartu', (tester) async {
    var packagesCalled = false;
    final api = _api((req) async {
      if (req.url.path.contains('/packages')) {
        packagesCalled = true;
        return _json({'data': [], 'meta': {}});
      }
      return _json({
        'data': {
          'status': 'answered',
          'answer': 'Teks saja.',
          'sources': [
            {'id': 'package-abc', 'type': 'package', 'title': 'X'}
          ],
        }
      });
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Paket?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(packagesCalled, isFalse);
  });

  testWidgets('sumber campuran hanya memakai sumber package untuk kartu', (tester) async {
    final api = _api((req) async {
      if (req.url.path.contains('/packages')) {
        return _json({
          'data': [
            {
              'id': 3,
              'name': 'Paket Tiga',
              'slug': 'paket-tiga',
              'formatted_price': 'Rp 30.000.000',
              'duration': '9 Hari',
            }
          ],
          'meta': {'current_page': 1, 'last_page': 1}
        });
      }
      return _json({
        'data': {
          'status': 'answered',
          'answer': 'Berikut informasi dan paketnya.',
          'sources': [
            {'id': 'faq-1', 'type': 'faq', 'title': 'FAQ Manasik'},
            {'id': 'package-3', 'type': 'package', 'title': 'Paket Umrah'},
            {'id': 'manasik-1', 'type': 'manasik', 'title': 'Panduan'},
          ],
        }
      });
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Paket?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.text('Paket Tiga'), findsOneWidget);
    expect(find.text('FAQ Manasik'), findsNothing);
    expect(find.text('Panduan'), findsNothing);
    expect(find.text('Lihat Paket Umrah'), findsNWidgets(2)); // kartu + CTA
  });

  testWidgets('id package duplikat/dobel hanya menghasilkan satu kartu per paket',
      (tester) async {
    final api = _api((req) async {
      if (req.url.path.contains('/packages')) {
        return _json({
          'data': [
            {'id': 3, 'name': 'Paket Tiga', 'slug': 'p3', 'formatted_price': 'Rp 1'},
            {'id': 5, 'name': 'Paket Lima', 'slug': 'p5', 'formatted_price': 'Rp 2'},
            {'id': 7, 'name': 'Paket Tujuh', 'slug': 'p7', 'formatted_price': 'Rp 3'},
          ],
          'meta': {'current_page': 1, 'last_page': 1}
        });
      }
      return _json({
        'data': {
          'status': 'answered',
          'answer': 'Ada dua paket.',
          'sources': [
            {'id': 'package-3', 'type': 'package', 'title': 'Paket Umrah'},
            {'id': 'package-3', 'type': 'package', 'title': 'Paket Umrah'},
            {'id': 'package-5', 'type': 'package', 'title': 'Paket Umrah'},
            {'id': 'package-999', 'type': 'package', 'title': 'Paket Umrah'},
          ],
        }
      });
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Paket?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.text('Paket Tiga'), findsOneWidget);
    expect(find.text('Paket Lima'), findsOneWidget);
    expect(find.text('Paket Tujuh'), findsNothing);
  });

  testWidgets('katalog gagal: jawaban tetap, tanpa kartu, CTA tetap ada', (tester) async {
    final api = _api((req) async {
      if (req.url.path.contains('/packages')) {
        return _json({'message': 'Server error'}, 500);
      }
      return _json({
        'data': {
          'status': 'answered',
          'answer': 'Paket tersedia di katalog.',
          'sources': [
            {'id': 'package-3', 'type': 'package', 'title': 'Paket Umrah'}
          ],
        }
      });
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Paket?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.textContaining('katalog'), findsOneWidget);
    expect(find.text('Paket Tiga'), findsNothing);
    expect(find.text('Lihat Paket Umrah'), findsOneWidget); // hanya CTA
  });

  testWidgets('unknown dengan sumber package tidak menampilkan CTA paket',
      (tester) async {
    final api = _api((_) async => _json({
          'data': {
            'status': 'unknown',
            'message': 'Belum ada informasi.',
            'escalation': true,
            'sources': [
              {'id': 'package-3', 'type': 'package', 'title': 'Paket Umrah'}
            ],
          }
        }));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Paket?');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.text('Lihat Paket Umrah'), findsNothing);
    expect(find.textContaining('Hubungi Muthawwif'), findsOneWidget);
  });

  testWidgets('401 tidak menampilkan eskalasi WhatsApp', (tester) async {
    final api = _api((_) async => _json({'message': 'Unauthenticated.'}, 401));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Halo');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sesi Anda berakhir'), findsOneWidget);
    expect(find.textContaining('Hubungi Muthawwif'), findsNothing);
  });

  testWidgets('answered tanpa teks jawaban tidak dianggap eskalasi', (tester) async {
    final api = _api((_) async => _json({
          'data': {
            'status': 'answered',
            'answer': '   ',
            'escalation': true,
          }
        }));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Halo');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.textContaining('tidak tersedia'), findsOneWidget);
    expect(find.textContaining('Hubungi Muthawwif'), findsNothing);
  });

  testWidgets('status tak dikenal + escalation true tidak membuka WhatsApp',
      (tester) async {
    final api = _api((_) async => _json({
          'data': {
            'status': 'answered_v2',
            'answer': 'Teks baru.',
            'escalation': true,
          }
        }));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Halo');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Hubungi Muthawwif'), findsNothing);
  });

  testWidgets('kontak 401 menampilkan sesi berakhir saat tombol WhatsApp ditekan',
      (tester) async {
    final api = _api((req) async {
      if (req.url.path.contains('muthawwif/contact')) {
        return _json({'message': 'Unauthenticated.'}, 401);
      }
      return _json({
        'data': {'status': 'unknown', 'message': 'Tidak ada info.', 'escalation': true}
      });
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: AssistantPanel(api: api, onViewPackages: () {})),
    ));
    await tester.enterText(find.byType(TextField), 'Tanya');
    await tester.pump();
    await tester.tap(find.byTooltip('Kirim'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Hubungi Muthawwif'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sesi Anda berakhir'), findsOneWidget);
  });
}
