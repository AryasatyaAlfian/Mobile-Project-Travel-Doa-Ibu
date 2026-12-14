import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/models/models.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/package_detail_page.dart';

Map<String, dynamic> _packageJson({
  String slug = 'paket-uji',
  String? shareUrl,
  String? shareText,
}) => {
  'id': 1,
  'name': 'Paket Uji',
  'slug': slug,
  'formatted_price': 'Rp 30.000.000',
  'duration': '12 Hari',
  'excerpt': 'Paket uji',
  'share_url': shareUrl,
  'share_text': shareText,
};

TravelPackage _package({
  String slug = 'paket-uji',
  String? shareUrl,
  String? shareText,
}) => TravelPackage.fromJson(
  _packageJson(slug: slug, shareUrl: shareUrl, shareText: shareText),
);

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

  testWidgets('bagikan memakai share_url dan share_text dari backend', (
    tester,
  ) async {
    _setPhoneSize(tester);
    final shared = <String>[];
    final api = TravelApi(
      ApiClient(
        baseUrl: 'http://test.local/api',
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/packages/paket-uji') {
            return http.Response(
              jsonEncode({
                'data': _packageJson(
                  shareUrl: 'https://traveldoaibu.id/paket/paket-uji',
                  shareText:
                      'Paket Uji — Travel Doa Ibu. https://traveldoaibu.id/paket/paket-uji',
                ),
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/me/favorites') {
            return http.Response(
              jsonEncode({'data': []}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{"message":"Unexpected"}', 404);
        }),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: PackageDetailPage(
          package: _package(
            shareUrl: 'https://traveldoaibu.id/paket/paket-uji',
            shareText:
                'Paket Uji — Travel Doa Ibu. https://traveldoaibu.id/paket/paket-uji',
          ),
          api: api,
          onShare: (text, {subject}) async {
            shared.add(text);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.share_outlined));
    await tester.pumpAndSettle();

    expect(shared, [
      'Paket Uji — Travel Doa Ibu. https://traveldoaibu.id/paket/paket-uji',
    ]);
    expect(find.text('Tautan paket telah disalin'), findsNothing);
  });

  testWidgets('bagikan tanpa share_url/share_text menampilkan pesan aman', (
    tester,
  ) async {
    _setPhoneSize(tester);
    var shared = 0;
    final api = TravelApi(
      ApiClient(
        baseUrl: 'http://test.local/api',
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/packages/paket-uji') {
            return http.Response(
              jsonEncode({'data': _packageJson()}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/me/favorites') {
            return http.Response(
              jsonEncode({'data': []}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{"message":"Unexpected"}', 404);
        }),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: PackageDetailPage(
          package: _package(),
          api: api,
          onShare: (text, {subject}) async {
            shared++;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.share_outlined));
    await tester.pumpAndSettle();

    expect(shared, 0);
    expect(
      find.text('Tautan berbagi belum tersedia untuk paket ini.'),
      findsOneWidget,
    );
  });

  testWidgets('favorit memakai /me/favorites dan mengikuti akun aktif', (
    tester,
  ) async {
    _setPhoneSize(tester);
    final calls = <String>[];
    TravelApi.currentUser = AppUser(
      id: 1,
      name: 'Akun Satu',
      email: 'satu@test.local',
      isAdmin: false,
    );
    final api = TravelApi(
      ApiClient(
        baseUrl: 'http://test.local/api',
        httpClient: MockClient((request) async {
          calls.add('${request.method} ${request.url.path}');
          if (request.url.path == '/api/packages/paket-uji') {
            return http.Response(
              jsonEncode({'data': _packageJson()}),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.url.path == '/api/me/favorites' &&
              request.method == 'GET') {
            final userId = TravelApi.userNotifier.value?.id;
            return http.Response(
              jsonEncode({
                'data': userId == 1
                    ? [
                        {
                          'id': 1,
                          'name': 'Paket Uji',
                          'slug': 'paket-uji',
                          'formatted_price': 'Rp 30.000.000',
                        },
                      ]
                    : [],
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.method == 'PUT' &&
              request.url.path == '/api/me/favorites/paket-uji') {
            return http.Response(
              jsonEncode({
                'message': 'Paket ditambahkan ke favorit.',
                'data': {'slug': 'paket-uji', 'is_favorite': true},
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          if (request.method == 'DELETE' &&
              request.url.path == '/api/me/favorites/paket-uji') {
            return http.Response(
              jsonEncode({
                'message': 'Paket dihapus dari favorit.',
                'data': {'slug': 'paket-uji', 'is_favorite': false},
              }),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('{"message":"Unexpected"}', 404);
        }),
      ),
    );
    api.client.token = 'token-akun-satu';

    await tester.pumpWidget(
      MaterialApp(
        home: PackageDetailPage(package: _package(), api: api),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(calls.contains('GET /api/me/favorites'), isTrue);

    // Ganti akun: favorit akun lama tidak boleh bertahan.
    TravelApi.currentUser = AppUser(
      id: 2,
      name: 'Akun Dua',
      email: 'dua@test.local',
      isAdmin: false,
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    expect(find.byIcon(Icons.favorite), findsNothing);

    // Toggle favorit pada akun aktif.
    await tester.tap(find.byIcon(Icons.favorite_border));
    await tester.pumpAndSettle();
    expect(calls, contains('PUT /api/me/favorites/paket-uji'));
    expect(find.byIcon(Icons.favorite), findsOneWidget);

    await tester.tap(find.byIcon(Icons.favorite));
    await tester.pumpAndSettle();
    expect(calls, contains('DELETE /api/me/favorites/paket-uji'));
    expect(find.byIcon(Icons.favorite_border), findsOneWidget);
  });
}
