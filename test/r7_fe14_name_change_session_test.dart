import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:mobile_project_doa_ibu/core/api_client.dart';
import 'package:mobile_project_doa_ibu/core/auth_session.dart';
import 'package:mobile_project_doa_ibu/core/name_change_policy.dart';
import 'package:mobile_project_doa_ibu/core/storage/app_storage.dart';
import 'package:mobile_project_doa_ibu/main.dart';
import 'package:mobile_project_doa_ibu/models/models.dart';
import 'package:mobile_project_doa_ibu/services/travel_api.dart';
import 'package:mobile_project_doa_ibu/ui/login_page.dart';
import 'package:mobile_project_doa_ibu/ui/profile_account_info_page.dart';

const _inactiveMessage =
    'Akun Anda sedang dinonaktifkan. Silakan hubungi admin Travel Doa Ibu.';

Map<String, String> _jsonResponse(Map<String, dynamic> body, int status) =>
    const {'content-type': 'application/json'};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NameChangePolicy', () {
    test('allowed true berarti nama dapat diubah', () {
      final policy = NameChangePolicy.fromProfile({
        'name_change': {'allowed': true, 'available_at': null},
      });
      expect(policy.isEditable, isTrue);
      expect(policy.lockedMessage, isNull);
    });

    test('allowed false dengan available_at menampilkan tanggal aman', () {
      final policy = NameChangePolicy.fromProfile({
        'name_change': {
          'allowed': false,
          'available_at': '2027-01-14T10:00:00+07:00',
        },
      });
      expect(policy.isEditable, isFalse);
      expect(policy.lockedMessage, contains('14 Januari 2027'));
      expect(policy.lockedMessage, isNot(contains('Exception')));
      expect(policy.lockedMessage, isNot(contains('{')));
    });

    test('field hilang atau allowed bukan bool true dianggap terkunci', () {
      expect(NameChangePolicy.fromProfile(const {}).isEditable, isFalse);
      expect(
        NameChangePolicy.fromProfile({
          'name_change': {'allowed': 'true'},
        }).isEditable,
        isFalse,
      );
      final locked = NameChangePolicy.fromProfile(const {});
      expect(locked.lockedMessage, isNotNull);
      expect(locked.lockedMessage, isNot(contains('Exception')));
    });
  });

  group('ProfileAccountInfoPage name_change', () {
    late Map<String, dynamic> profilePayload;
    late int getProfileStatus;
    late int patchStatus;
    late Map<String, dynamic> patchReply;
    late List<http.Request> requests;
    late TravelApi api;

    setUp(() {
      AppStorage.instance.clear();
      AuthSession.reset();
      profilePayload = {
        'name': 'Ahmad Dahlan',
        'email': 'ahmad@traveldoaibu.test',
        'phone': '081299998888',
        'profile': {'gender': 'L', 'birth_date': '1995-05-20'},
        'name_change': {
          'allowed': false,
          'available_at': '2027-01-14T10:00:00+07:00',
        },
      };
      getProfileStatus = 200;
      patchStatus = 200;
      patchReply = {};
      requests = [];
      api = TravelApi(
        ApiClient(
          baseUrl: 'http://test.local/api',
          httpClient: MockClient((request) async {
            requests.add(request);
            if (request.method == 'GET' &&
                request.url.path.endsWith('/me/profile')) {
              if (getProfileStatus != 200) {
                return http.Response(
                  jsonEncode({'message': 'Server sedang bermasalah.'}),
                  getProfileStatus,
                  headers: _jsonResponse(const {}, getProfileStatus),
                );
              }
              return http.Response(
                jsonEncode({'data': profilePayload}),
                200,
                headers: _jsonResponse(const {}, 200),
              );
            }
            if (request.method == 'PATCH' &&
                request.url.path.endsWith('/me/profile')) {
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              if (patchStatus >= 200 && patchStatus < 300) {
                final updated = Map<String, dynamic>.from(profilePayload);
                if (body['name'] is String) {
                  updated['name'] = body['name'];
                  updated['name_change'] = {
                    'allowed': false,
                    'available_at': '2027-02-13T10:00:00+07:00',
                  };
                }
                updated.addAll(patchReply);
                return http.Response(
                  jsonEncode({'data': updated, 'message': 'Profil berhasil diperbarui.'}),
                  patchStatus,
                  headers: _jsonResponse(const {}, patchStatus),
                );
              }
              return http.Response(
                jsonEncode(
                  patchReply.isNotEmpty
                      ? patchReply
                      : {'message': 'Terjadi kesalahan.'},
                ),
                patchStatus,
                headers: _jsonResponse(const {}, patchStatus),
              );
            }
            return http.Response(
              jsonEncode({'data': {}}),
              200,
              headers: _jsonResponse(const {}, 200),
            );
          }),
        ),
      );
      TravelApi.currentUser = AppUser(
        id: 1,
        name: 'Ahmad Dahlan',
        email: 'ahmad@traveldoaibu.test',
        isAdmin: false,
        role: 'jemaah',
        roleLabel: 'Jemaah',
        phone: '081299998888',
      );
    });

    tearDown(() {
      TravelApi.currentUser = null;
      AppStorage.instance.clear();
      AuthSession.reset();
    });

    Future<void> pumpPage(WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: ProfileAccountInfoPage(api: api)));
      await tester.pumpAndSettle();
    }

    testWidgets('allowed=false menonaktifkan hanya field nama dan menampilkan pesan aman', (tester) async {
      await pumpPage(tester);

      expect(find.text('Ahmad Dahlan'), findsWidgets);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      final note = find.byKey(const Key('profile-name-change-note'));
      expect(note, findsOneWidget);
      expect(
        find.descendant(of: note, matching: find.textContaining('14 Januari 2027')),
        findsOneWidget,
      );
      expect(find.textContaining('Exception'), findsNothing);
      expect(find.textContaining('available_at'), findsNothing);
      expect(find.textContaining('{'), findsNothing);

      // Field nama terkunci: tap tidak membuka formulir.
      await tester.ensureVisible(find.byKey(const Key('profile-field-name')));
      await tester.tap(find.byKey(const Key('profile-field-name')));
      await tester.pumpAndSettle();
      expect(find.text('Ubah Nama Lengkap'), findsNothing);

      // Field lain tetap aktif (hanya nama yang dinonaktifkan).
      await tester.ensureVisible(find.byKey(const Key('profile-field-phone')));
      await tester.tap(find.byKey(const Key('profile-field-phone')));
      await tester.pumpAndSettle();
      expect(find.text('Ubah Nomor Telepon'), findsOneWidget);
    });

    testWidgets('allowed=true membuka edit nama, PATCH /me/profile, lalu mengunci lagi dari respons server', (tester) async {
      profilePayload['name_change'] = {'allowed': true, 'available_at': null};
      await pumpPage(tester);

      await tester.ensureVisible(find.byKey(const Key('profile-field-name')));
      await tester.tap(find.byKey(const Key('profile-field-name')));
      await tester.pumpAndSettle();
      expect(find.text('Ubah Nama Lengkap'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Ahmad Dahlan Baru');
      await tester.tap(find.text('Simpan Perubahan'));
      await tester.pumpAndSettle();

      final patch = requests.where((r) => r.method == 'PATCH').toList();
      expect(patch, hasLength(1));
      expect(jsonDecode(patch.single.body), {'name': 'Ahmad Dahlan Baru'});
      expect(find.text('Nama Lengkap berhasil diperbarui.'), findsOneWidget);
      expect(find.textContaining('13 Februari 2027'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(find.textContaining('Gagal menyimpan'), findsNothing);
    });

    testWidgets('gagal simpan 5xx menampilkan pesan aman tanpa exception/JSON mentah', (tester) async {
      profilePayload['name_change'] = {'allowed': true, 'available_at': null};
      patchStatus = 500;
      patchReply = {
        'message':
            'SQLSTATE[HY000] [2002] Connection refused {"trace":"#0 /app/vendor/laravel"}',
      };
      await pumpPage(tester);

      await tester.ensureVisible(find.byKey(const Key('profile-field-name')));
      await tester.tap(find.byKey(const Key('profile-field-name')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Nama Gagal');
      await tester.tap(find.text('Simpan Perubahan'));
      await tester.pumpAndSettle();

      expect(find.textContaining('SQLSTATE'), findsNothing);
      expect(find.textContaining('trace'), findsNothing);
      expect(find.text('Gagal menyimpan Nama Lengkap. Silakan coba lagi.'), findsOneWidget);
      expect(find.text('Nama Lengkap berhasil diperbarui.'), findsNothing);
      expect(find.text('Ahmad Dahlan'), findsWidgets);
    });

    testWidgets('gagal memuat profil tetap mengunci nama dengan pesan aman', (tester) async {
      getProfileStatus = 500;
      await pumpPage(tester);

      expect(find.byKey(const Key('profile-name-change-note')), findsOneWidget);
      expect(find.textContaining('Nama lengkap belum dapat diubah'), findsOneWidget);
      expect(find.textContaining('Exception'), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('profile-field-name')));
      await tester.tap(find.byKey(const Key('profile-field-name')));
      await tester.pumpAndSettle();
      expect(find.text('Ubah Nama Lengkap'), findsNothing);
    });
  });

  group('403 account_inactive terpusat', () {
    setUp(() {
      AppStorage.instance.clear();
      AuthSession.reset();
      TravelApi.currentUser = null;
    });

    tearDown(() {
      TravelApi.currentUser = null;
      AppStorage.instance.clear();
      AuthSession.reset();
    });

    test('ApiClient mengakhiri sesi, membersihkan data, dan menyimpan pesan server', () async {
      AppStorage.instance.set('pref_language', 'id');
      AppStorage.instance.set('sos_pending_intent_v1.1', '{"key":"x"}');
      final api = TravelApi(
        ApiClient(
          baseUrl: 'http://test.local/api',
          httpClient: MockClient((request) async => http.Response(
                jsonEncode({'message': _inactiveMessage, 'code': 'account_inactive'}),
                403,
                headers: _jsonResponse(const {}, 403),
              )),
        ),
      );
      api.client.token = 'token-lama';
      TravelApi.currentUser = AppUser(
        id: 3,
        name: 'Zara Anselma',
        email: 'zara@traveldoaibu.test',
        isAdmin: false,
        role: 'jemaah',
        roleLabel: 'Jemaah',
      );
      AppStorage.instance.set('user_tickets_v1', '[]');
      expect(AppStorage.instance.get('auth_token'), 'token-lama');

      await expectLater(
        api.getProfile(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'statusCode', 403)
              .having((e) => e.errorCode, 'errorCode', 'account_inactive'),
        ),
      );

      expect(api.client.token, isNull);
      expect(AppStorage.instance.get('auth_token'), isNull);
      expect(AppStorage.instance.get('user_profile'), isNull);
      expect(AppStorage.instance.get('pref_language'), isNull);
      expect(AppStorage.instance.get('sos_pending_intent_v1.1'), isNull);
      expect(TravelApi.currentUser, isNull);
      expect(AuthSession.loginNotice.value, _inactiveMessage);
    });

    testWidgets('RootNavigation mengarahkan ke LoginPage dengan pesan server', (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final api = TravelApi(
        ApiClient(
          baseUrl: 'http://test.local/api',
          httpClient: MockClient((request) async {
            final path = request.url.path;
            if (path.endsWith('/me/profile')) {
              return http.Response(
                jsonEncode({'message': _inactiveMessage, 'code': 'account_inactive'}),
                403,
                headers: _jsonResponse(const {}, 403),
              );
            }
            if (path.endsWith('/auth/me')) {
              return http.Response(
                jsonEncode({
                  'data': {
                    'id': 3,
                    'name': 'Zara Anselma',
                    'email': 'zara@traveldoaibu.test',
                    'role': 'jemaah',
                    'is_admin': false,
                  },
                }),
                200,
                headers: _jsonResponse(const {}, 200),
              );
            }
            if (path.endsWith('/packages')) {
              return http.Response(
                jsonEncode({
                  'data': [],
                  'meta': {'current_page': 1, 'last_page': 1, 'total': 0},
                }),
                200,
                headers: _jsonResponse(const {}, 200),
              );
            }
            return http.Response(
              jsonEncode({'data': {}}),
              200,
              headers: _jsonResponse(const {}, 200),
            );
          }),
        ),
      );
      api.client.token = 'token-aktif';
      TravelApi.currentUser = AppUser(
        id: 3,
        name: 'Zara Anselma',
        email: 'zara@traveldoaibu.test',
        isAdmin: false,
        role: 'jemaah',
        roleLabel: 'Jemaah',
      );

      await tester.pumpWidget(MaterialApp(home: RootNavigation(api: api)));
      await tester.pump();
      expect(find.byType(RootNavigation), findsOneWidget);
      expect(find.byType(MainScreen), findsOneWidget);

      Object? error;
      try {
        await api.getProfile();
      } catch (e) {
        error = e;
      }
      expect(error, isA<ApiException>());

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.byKey(const Key('login-session-notice')), findsOneWidget);
      expect(find.text(_inactiveMessage), findsOneWidget);
      expect(api.client.token, isNull);
      expect(TravelApi.currentUser, isNull);
      expect(AppStorage.instance.get('auth_token'), isNull);
    });
  });
}
