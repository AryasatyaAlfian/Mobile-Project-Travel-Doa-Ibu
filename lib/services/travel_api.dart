import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../core/auth_session.dart';
import '../core/storage/app_storage.dart';
import '../models/models.dart';
import '../models/payment_models.dart';
import 'assistant_memory.dart';
import 'midtrans_redirect.dart';
import 'ticket_service.dart';

/// Status hasil `GET /me/tracker`.
///
/// Sebelumnya semua kegagalan dilebur menjadi peta kosong `{}`, sehingga UI
/// tidak bisa membedakan 403, gangguan jaringan, 5xx, dan "belum ada
/// penugasan". Hasil sekarang selalu terklasifikasi.
/// Status pengambilan data tracker grup (bukan status akun).
enum TrackerFetchStatus { ok, unauthorized, network, server }

/// Hasil pengambilan tracker grup: sukses, atau gagal dengan sebabnya.
class TrackerFetchResult {
  const TrackerFetchResult(
    this.status, {
    this.data = const {},
    this.message = '',
    this.statusCode,
  });

  final TrackerFetchStatus status;
  final Map<String, dynamic> data;
  final String message;
  final int? statusCode;

  bool get isOk => status == TrackerFetchStatus.ok;

  /// Pesan siap tampil; tidak pernah mengklaim data kosong.
  String get failureLabel {
    switch (status) {
      case TrackerFetchStatus.ok:
        return '';
      case TrackerFetchStatus.unauthorized:
        return 'Tidak berhak melihat data grup ini.';
      case TrackerFetchStatus.network:
        return 'Tidak dapat terhubung ke server.';
      case TrackerFetchStatus.server:
        return 'Server gagal memuat data grup.';
    }
  }
}

enum TrackerStatus { ok, empty, unauthorized, network, server }

/// Hasil terklasifikasi dari [TravelApi.getTracker].
class TrackerResult {
  TrackerResult._(
    this.status, {
    this.data = const {},
    this.message = '',
    this.statusCode,
  });

  /// 200 dan berisi grup atau anggota rombongan.
  factory TrackerResult.ok(Map<String, dynamic> data) =>
      TrackerResult._(TrackerStatus.ok, data: data);

  /// 200 tetapi akun tidak punya grup maupun anggota rombongan.
  factory TrackerResult.empty([Map<String, dynamic> data = const {}]) =>
      TrackerResult._(TrackerStatus.empty, data: data);

  /// 401/403 — pengguna tidak berhak mengakses data pelacakan.
  factory TrackerResult.unauthorized([String message = '', int? statusCode]) =>
      TrackerResult._(
        TrackerStatus.unauthorized,
        message: message,
        statusCode: statusCode,
      );

  /// Timeout/soket — server tidak terjangkau.
  factory TrackerResult.network([String message = '']) =>
      TrackerResult._(TrackerStatus.network, message: message);

  /// 5xx atau respons rusak — kegagalan di sisi server.
  factory TrackerResult.server([String message = '', int? statusCode]) =>
      TrackerResult._(TrackerStatus.server, message: message, statusCode: statusCode,
      );

  final TrackerStatus status;

  /// Payload `data` apa adanya. Kosong untuk unauthorized/network/server.
  final Map<String, dynamic> data;

  /// Pesan asli dari server/klien (opsional, untuk diagnostik).
  final String message;

  /// Kode HTTP bila ada.
  final int? statusCode;

  /// True hanya untuk data valid dan siap ditampilkan.
  bool get isOk => status == TrackerStatus.ok;

  /// True untuk keadaan yang masuk akal dicoba ulang (gangguan sementara).
  bool get canRetry =>
      status == TrackerStatus.network || status == TrackerStatus.server;
}


/// Semua endpoint REST API `/api/v1` yang dipakai aplikasi mobile.
enum SosCancelStatus { cancelled, none, rejected, failed }

class SosCancelOutcome {
  const SosCancelOutcome(this.status, {this.message = '', this.report});

  final SosCancelStatus status;
  final String message;
  final Map<String, dynamic>? report;

  bool get isCancelled => status == SosCancelStatus.cancelled;
  int? get reportId => (report?['id'] as num?)?.toInt();
  String? get reportStatus => report?['status'] as String?;
}

class TravelApi {
  TravelApi([ApiClient? client]) : client = client ?? ApiClient() {
    AuthSession.onAccountInactive = _handleAccountInactive;
  }

  final ApiClient client;

  /// 403 `account_inactive` sudah dicatat terpusat oleh [ApiClient]; di sini
  /// state pengguna di memori ikut dilepas agar tidak ada data akun lama yang
  /// tertinggal di layar.
  static void _handleAccountInactive(String message) {
    _currentUser = null;
    userNotifier.value = null;
    AssistantConversationMemory.shared.clearAll();
    TicketService.instance.clearCache();
  }

  /// Permintaan sinkronisasi status yang sedang berjalan per akun+order.
  final Map<String, Future<OnlinePaymentSync>> _onlinePaymentSyncInFlight = {};

  /// Booking yang POST online-payments-nya timeout; percobaan berikutnya
  /// wajib rekonsiliasi lewat GET riwayat sebelum boleh POST lagi.
  final Set<String> _onlinePaymentNeedsReconcile = {};

  /// Profil pengguna yang sedang login saat ini (disimpan persisten ke storage & memori)
  static AppUser? _currentUser;
  static final ValueNotifier<AppUser?> userNotifier = ValueNotifier<AppUser?>(null,
  );

  static AppUser? get currentUser {
    if (_currentUser == null) {
      final token = ApiClient().token;
      if (token == null || token.isEmpty) return null;

      final cached = AppStorage.instance.get('user_profile');
      if (cached != null && cached.isNotEmpty) {
        try {
          _currentUser = AppUser.fromJson(jsonDecode(cached) as Map<String, dynamic>,
          );
          userNotifier.value = _currentUser;
        } catch (_) {}
      }
    }
    return _currentUser;
  }

  static set currentUser(AppUser? val) {
    _currentUser = val;
    if (val != null) {
      AppStorage.instance.set('user_profile', jsonEncode(val.toJson()));
    } else {
      AppStorage.instance.remove('user_profile');
    }
    userNotifier.value = val;
  }

  AppUser? get user => currentUser;
  set user(AppUser? val) => currentUser = val;

  // ---- Konten publik ----

  Future<Map<String, dynamic>> settings() async =>
      (await client.get('/settings'))['data'] as Map<String, dynamic>;

  Future<List<PackageCategory>> categories() async {
    final json = await client.get('/categories');
    return (json['data'] as List).cast<Map<String, dynamic>>().map(PackageCategory.fromJson).toList();
  }

  Future<Paginated<TravelPackage>> packages({
    String? category,
    String? search,
    bool? featured,
    int page = 1,
    int? perPage = 50,
  }) async {
    final json = await client.get('/packages', query: {
      if (category != null && category.isNotEmpty) 'category': category,
      if (search != null && search.isNotEmpty) 'q': search,
      if (featured == true) 'featured': 1,
      'page': page,
      'per_page': ?perPage,
    },
    );
    return Paginated.fromJson(json, TravelPackage.fromJson);
  }

  /// Seluruh paket, bukan hanya halaman pertama.
  ///
  /// Backend memaginasi `/packages` (default 12, maks. 50 per halaman) dan
  /// dokumentasi API mewajibkan klien membaca sampai `meta.last_page`; tanpa
  /// ini paket ke-13 dan seterusnya tidak pernah tampil di katalog.
  Future<List<TravelPackage>> allPackages({
    String? category,
    String? search,
    bool? featured,
    int perPage = 50,
    int maxPages = 40,
  }) async {
    final items = <TravelPackage>[];
    var page = 1;
    var lastPage = 1;
    do {
      final chunk = await packages(
        category: category,
        search: search,
        featured: featured,
        page: page,
        perPage: perPage,
      );
      items.addAll(chunk.items);
      lastPage = chunk.lastPage;
      page++;
    } while (page <= lastPage && page <= maxPages);
    return items;
  }

  /// Memuat seluruh halaman paket mengikuti meta.last_page
  Future<Paginated<TravelPackage>> fetchAllPackages({
    String? category,
    String? search,
    bool? featured,
    int perPage = 50,
  }) async {
    final firstPage = await packages(
      category: category,
      search: search,
      featured: featured,
      page: 1,
      perPage: perPage,
    );
    final allItems = List<TravelPackage>.from(firstPage.items);
    for (int p = 2; p <= firstPage.lastPage; p++) {
      final nextPage = await packages(
        category: category,
        search: search,
        featured: featured,
        page: p,
        perPage: perPage,
      );
      allItems.addAll(nextPage.items);
    }
    return Paginated<TravelPackage>(
      items: allItems,
      currentPage: 1,
      lastPage: 1,
      total: allItems.length,
    );
  }

  Future<TravelPackage> package(String slug) async =>
      TravelPackage.fromJson((await client.get('/packages/$slug'))['data'] as Map<String, dynamic>,
  );

  Future<Paginated<Testimonial>> testimonials({int page = 1}) async =>
      Paginated.fromJson(await client.get('/testimonials', query: {'page': page}), Testimonial.fromJson,
      );

  Future<Paginated<BlogPost>> posts({int page = 1}) async =>
      Paginated.fromJson(await client.get('/posts', query: {'page': page}), BlogPost.fromJson,
  );

  Future<BlogPost> post(String slug) async =>
      BlogPost.fromJson((await client.get('/posts/$slug'))['data'] as Map<String, dynamic>,
  );

  Future<List<Map<String, dynamic>>> faqs() async {
    try {
      final res = await client.get('/faqs');
      final data = (res['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      final result = <Map<String, dynamic>>[];
      for (final cat in data) {
        final items = (cat['faqs'] as List?)?.cast<Map<String, dynamic>>() ?? [];
        result.addAll(items);
      }
      return result;
    } catch (_) {
      return [];
    }
  }

  // ---- Form (tersimpan ke tabel yang sama dengan form web) ----

  /// Mengembalikan pesan sukses dari server.
  Future<Map<String, dynamic>> submitBooking(BookingRequest request) async {
    final response = await client.post('/bookings', request.toJson());
    final data = (response['data'] as Map?)?.cast<String, dynamic>();
    if (data == null) {
      throw ApiException('Respons pemesanan dari server tidak valid.');
    }
    return {
      'message': response['message'] as String? ?? 'Pemesanan diterima.',
      'data': data,
    };
  }

  Future<String> submitContact({
    required String name,
    required String whatsapp,
    required String email,
    required String subject,
    required String message,
  }) async =>
      (await client.post('/contact', {
        'name': name,
        'whatsapp': whatsapp,
        'email': email,
        'subject': subject,
        'message': message,
      }))['message'] as String;

  // ---- Auth (akun sama dengan login web) ----

  Future<AppUser> login(String email, String password) async {
    final json = await client.post('/auth/login', {
      'email': email,
      'password': password,
      'device_name': 'mobile_project_doa_ibu',
    });
    client.token = json['token'] as String;
    final user = AppUser.fromJson(json['user'] as Map<String, dynamic>);
    currentUser = user;
    AuthSession.clearNotice();
    await AppStorage.instance.flush();
    return user;
  }

  /// Google login and registration share the server's verified ID-token flow.
  Future<AppUser> loginWithGoogle(String idToken) async {
    if (idToken.trim().isEmpty) {
      throw ApiException('Token Google tidak tersedia. Silakan masuk ulang.');
    }
    final json = await client.post('/auth/google', {
      'id_token': idToken,
      'device_name': 'mobile_project_doa_ibu',
    });
    final token = json['token'];
    final profile = json['user'];
    if (token is! String || token.trim().isEmpty || profile is! Map<String, dynamic>) {
      throw ApiException('Respons autentikasi server tidak valid. Silakan coba lagi.',
      );
    }
    final AppUser user;
    try {
      user = AppUser.fromJson(profile);
    } catch (_) {
      throw ApiException('Respons autentikasi server tidak valid. Silakan coba lagi.',
      );
    }
    client.token = token;
    currentUser = user;
    AuthSession.clearNotice();
    await AppStorage.instance.flush();
    return user;
  }

  Future<AppUser> register({
    required String name,
    required String email,
    required String password,
    required String passwordConfirmation,
    String? phone,
  }) async {
    final json = await client.post('/auth/register', {
      'name': name,
      'email': email,
      'password': password,
      'password_confirmation': passwordConfirmation,
      if (phone != null && phone.isNotEmpty) 'phone': phone,
      'device_name': 'mobile_project_doa_ibu',
    });
    client.token = json['token'] as String;
    final user = AppUser.fromJson(json['user'] as Map<String, dynamic>);
    currentUser = user;
    await AppStorage.instance.flush();
    return user;
  }

  Future<void> logout() async {
    final prevToken = client.token;
    client.token = null;
    currentUser = null;
    if (prevToken != null && prevToken.isNotEmpty) {
      try {
        await client.post('/auth/logout');
      } catch (_) {}
    }
    AssistantConversationMemory.shared.clearAll();
    AuthSession.clearNotice();
  }

  // ---- Lupa Password (Terintegrasi REST API /auth/password/*) ----

  /// Mengirimkan permintaan OTP reset password ke email.
  /// Backend: POST /api/v1/auth/password/forgot
  Future<Map<String, dynamic>> requestPasswordReset(String email) async {
    final json = await client.post('/auth/password/forgot', {'email': email});
      return {
        'message': json['message'] as String? ?? 'Kode verifikasi telah dikirimkan ke email Anda.',
        'resend_after': (json['resend_after'] as num?)?.toInt() ?? 60,
      };
    }

  /// Verifikasi kode OTP 6 digit dan mengembalikan reset_token untuk step reset.
  /// Backend: POST /api/v1/auth/password/verify-otp
  Future<String> verifyPasswordResetOtp({required String email, required String otp,
  }) async {
      final json = await client.post('/auth/password/verify-otp', {
        'email': email,
        'otp': otp,
      });
      final token = json['reset_token'] as String?;
      if (token == null || token.isEmpty) {
        throw ApiException('Token reset password tidak valid dari server.');
      }
      return token;
    }

  /// Reset kata sandi baru menggunakan reset_token dari verifikasi OTP.
  /// Backend: POST /api/v1/auth/password/reset
  Future<String> resetPassword({
    required String email,
    required String resetToken,
    required String password,
    required String passwordConfirmation,
  }) async {
      final json = await client.post('/auth/password/reset', {
        'email': email,
        'reset_token': resetToken,
        'password': password,
        'password_confirmation': passwordConfirmation,
      });
      return json['message'] as String? ?? 'Kata sandi berhasil diubah.';
  }

  /// Memuat profil user terbaru dari `/auth/me`
  Future<AppUser?> me() async {
    if (client.token == null) return currentUser;
    try {
      final json = await client.get('/auth/me');
      final userMap = (json['data'] ?? json['user']) as Map<String, dynamic>;
      final user = AppUser.fromJson(userMap);
      currentUser = user;
      return user;
    } catch (_) {
      return currentUser;
    }
  }

  /// Mengambil data muthawwif pembimbing jemaah saat ini.
  /// Mengembalikan null jika jemaah belum memiliki muthawwif (HTTP 404).
  Future<Muthawwif?> myMuthawwif() async {
    try {
      final json = await client.get('/me/muthawwif');
      final data = (json['data'] ?? json) as Map<String, dynamic>;
      return Muthawwif.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    } catch (_) {
      return null;
    }
  }

  // ---- Field Safety & Maps Tracker (Konsumsi Endpoint Resmi Backend) ----

  /// Backend: POST /api/v1/me/location
  Future<Map<String, dynamic>> sendLocation({
    required double latitude,
    required double longitude,
    double? accuracyM,
    DateTime? recordedAt,
  }) async {
    try {
      final json = await client.post('/me/location', {
        'latitude': latitude,
        'longitude': longitude,
        'accuracy_m': ?accuracyM,
        'recorded_at': (recordedAt ?? DateTime.now()).toUtc().toIso8601String(),
      });
      return (json['data'] ?? json) as Map<String, dynamic>;
    } on ApiException {
      rethrow;
    }
  }

  /// Backend: POST /api/v1/me/location/status
  Future<Map<String, dynamic>> sendLocationStatus({
    required String state,
    DateTime? reportedAt,
  }) async {
    try {
      final json = await client.post('/me/location/status', {
        'state': state,
        'reported_at': (reportedAt ?? DateTime.now()).toUtc().toIso8601String(),
      });
      return (json['data'] ?? json) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Backend: POST /api/v1/sos (wajib header Idempotency-Key).
  ///
  /// Satu laporan = satu key. Retry request yang sama WAJIB memakai key yang
  /// sama; key baru hanya untuk laporan baru. Error tidak ditelan: [ApiException]
  /// diteruskan agar UI bisa membedakan terkirim vs gagal.
  Future<Map<String, dynamic>> sendSos({
    double? latitude,
    double? longitude,
    double? accuracyM,
    DateTime? recordedAt,
    String? message,
    String? unavailableReason,
    required String idempotencyKey,
  }) async {
    final hasFix = latitude != null &&
        longitude != null &&
        !(latitude == 0 && longitude == 0);
    final payload = <String, dynamic>{
      if (message != null && message.isNotEmpty) 'message': message,
      if (hasFix)
        'location': <String, dynamic>{
          'latitude': latitude,
          'longitude': longitude,
          'accuracy_m': ?accuracyM,
          'recorded_at': (recordedAt ?? DateTime.now()).toUtc().toIso8601String(),
        }
      else
        'location_unavailable_reason': unavailableReason ?? 'unavailable',
    };
    return sendSosPayload(idempotencyKey: idempotencyKey, payload: payload);
  }

  /// Kirim payload SOS apa adanya (dipakai retry intent yang dipersistenkan).
  Future<Map<String, dynamic>> sendSosPayload({
    required String idempotencyKey,
    required Map<String, dynamic> payload,
  }) async {
    final json = await client.postWithHeaders(
      '/sos',
      payload,
      {'Idempotency-Key': idempotencyKey,
    });
    final data = (json['data'] ?? json) as Map<String, dynamic>;
    final replayed = json['replayed'];
    // Server menandai replay idempotensi di level atas. Teruskan agar UI bisa
    // membedakan "baru diterima" vs "sudah pernah diterima" tanpa menebak.
    if (replayed is bool) return {...data, 'replayed': replayed};
    return data;
  }

  /// Backend: GET /api/v1/me/tracker
  ///
  /// Hasil selalu terklasifikasi sebagai [TrackerStatus.ok], [TrackerStatus.empty],
  /// [TrackerStatus.unauthorized], [TrackerStatus.network], atau
  /// [TrackerStatus.server]. Exception tidak lagi ditelan menjadi `{}`.
  Future<TrackerResult> getTracker() async {
    final Map<String, dynamic> json;
    try {
      json = await client.get('/me/tracker');
    } on ApiException catch (e) {
      final code = e.statusCode;
      if (code == 401 || code == 403) {
        return TrackerResult.unauthorized(e.message, code);
      }
      if (code == null) {
        // ApiClient memberi statusCode null untuk timeout dan kegagalan soket.
        return TrackerResult.network(e.message);
      }
      // 5xx dan 4xx lain (selain otorisasi) = kegagalan memuat data.
      return TrackerResult.server(e.message, code);
    } on FormatException {
      return TrackerResult.server('Respons server tidak valid.');
    } catch (e) {
      return TrackerResult.network('$e');
    }

    final raw = json['data'];
    final Map<String, dynamic> data;
    if (raw is Map<String, dynamic>) {
      data = raw;
    } else if (raw is Map) {
      data = raw.cast<String, dynamic>();
    } else {
      data = json;
    }
    final rawGroup = data['group'];
    final groupId = rawGroup is Map ? rawGroup['id'] : null;
    final hasGroup = groupId != null;
    final members = data['members'];
    final hasMembers = members is List && members.isNotEmpty;
    // Kontrak nyata: akun tanpa grup mengirim `group: {id: null, name: null}`
    // dan `members: []`. Bentuk objek group saja tidak cukup — id harus ada.
    // Empty bila group.id null ATAU daftar anggota kosong.
    if (!hasGroup || !hasMembers) return TrackerResult.empty(data);
    return TrackerResult.ok(data);
  }

  /// Backend: GET /api/v1/me/muthawwif/contact
  Future<Map<String, dynamic>> myMuthawwifContact() async {
    try {
      final json = await client.get('/me/muthawwif/contact');
      return (json['data'] ?? json) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  // ---- Admin ----

  Future<List<Map<String, dynamic>>> adminBookings({String? status}) async {
    final json = await client.get('/admin/bookings', query: {'status': status});
    return (json['data'] as List).cast<Map<String, dynamic>>();
  }

  Future<void> updateBookingStatus(int id, String status) => client.patch('/admin/bookings/$id', {'status': status});

  /// Backend: PUT /api/v1/me/password
  /// Mengubah password akun pengguna yang sedang login
  Future<String> changePassword({
    required String currentPassword,
    required String password,
    required String passwordConfirmation,
  }) async {
    try {
      final json = await client.put('/me/password', {
        'current_password': currentPassword,
        'password': password,
        'password_confirmation': passwordConfirmation,
      });
      return json['message'] as String? ?? 'Password berhasil diubah.';
    } on ApiException {
      // Jangan pernah melaporkan sukses saat server gagal (5xx) atau koneksi
      // putus: pengguna akan mengira sandi sudah berganti dan terkunci di
      // percobaan login berikutnya. Semua kegagalan diteruskan ke UI.
      rethrow;
    }
  }

  /// Backend: GET /api/v1/me/bookings — tiket milik akun aktif (tanpa seed).
  Future<List<Map<String, dynamic>>> myBookings() async {
    final bookings = <Map<String, dynamic>>[];
    var page = 1;
    while (true) {
      final response = await client.get('/me/bookings', query: {'page': page});
      final rows =
          (response['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      bookings.addAll(rows);
      final meta = (response['meta'] as Map?)?.cast<String, dynamic>();
      final lastPage = (meta?['last_page'] as num?)?.toInt();
      if (rows.isEmpty || lastPage == null || page >= lastPage) break;
      page++;
    }
    return bookings;
  }

  Future<Map<String, dynamic>> cancelBooking(
    int bookingId, {
    String? reason,
  }) async {
    final response = await client.post('/me/bookings/$bookingId/cancel', {
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });
    return {
      'message': response['message'] as String? ?? 'Pemesanan dibatalkan.',
      'data': (response['data'] as Map?)?.cast<String, dynamic>() ?? const {},
    };
  }

  Future<List<Map<String, dynamic>>> favoritePackages() async {
    final response = await client.get('/me/favorites');
      return (response['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    }

  Future<void> setPackageFavorite(String slug, {required bool favorite}) async {
    if (favorite) {
      await client.put('/me/favorites/$slug');
    } else {
      await client.delete('/me/favorites/$slug');
    }
  }

  Future<Map<String, dynamic>> paymentInfo() async {
    final response = await client.get('/payment-info');
    return (response['data'] as Map?)?.cast<String, dynamic>() ?? const {};
  }

  /// Detail pesanan milik sendiri, termasuk `billing` dan `open_online_payment`.
  Future<Map<String, dynamic>> bookingDetail(int bookingId) async {
    final response = await client.get('/me/bookings/$bookingId');
    final data = response['data'];
    if (data is! Map) {
      throw ApiException('Respons detail pesanan dari server tidak valid.');
    }
    return Map<String, dynamic>.from(data);
  }

  /// Ringkasan tagihan (`billing`) dari detail pesanan.
  Future<BookingBilling> bookingBilling(int bookingId) async {
    final data = await bookingDetail(bookingId);
    final billing = data['billing'];
    if (billing is! Map) {
      throw ApiException('Rincian tagihan pesanan tidak tersedia.');
    }
    return BookingBilling.fromJson(Map<String, dynamic>.from(billing));
  }

  /// Riwayat bukti pembayaran manual milik pesanan.
  Future<List<Map<String, dynamic>>> bookingPayments(int bookingId) async {
    final response = await client.get('/me/bookings/$bookingId/payments');
    final rows = response['data'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  String get _onlineAccountKey => client.token ?? '';

  void _ensureSameOnlineAccount(String accountKey) {
    if ((client.token ?? '') != accountKey) {
      throw OnlinePaymentException.staleAccount();
    }
  }

  String _validatedOnlinePurpose(String purpose) {
    final normalized = purpose.trim();
    if (!PaymentAmountRules.purposes.contains(normalized)) {
      throw OnlinePaymentException(
        'Pilihan pembayaran tidak dikenal. Gunakan full, dp, atau remaining.',
        kind: OnlinePaymentErrorKind.invalidPurpose,
      );
    }
    return normalized;
  }

  /// Riwayat transaksi online (`GET /me/bookings/{id}/online-payments`),
  /// dipakai untuk rekonsiliasi bila `order_id` lokal hilang.
  Future<List<OnlinePayment>> bookingOnlinePayments(int bookingId) async {
    if (bookingId <= 0) {
      throw OnlinePaymentException.invalidRequest('ID pesanan tidak valid.');
    }
    final accountKey = _onlineAccountKey;
    try {
      final rows = await _fetchBookingOnlinePayments(bookingId);
      _ensureSameOnlineAccount(accountKey);
      return rows;
    } on OnlinePaymentException {
      rethrow;
    } on ApiException catch (error) {
      throw OnlinePaymentException.fromApiException(error);
    }
  }

  Future<List<OnlinePayment>> _fetchBookingOnlinePayments(int bookingId) async {
    final response = await client.get('/me/bookings/$bookingId/online-payments');
    final rows = response['data'];
    if (rows is! List) {
      throw OnlinePaymentException.invalidResponse();
    }
    final payments = <OnlinePayment>[];
    for (final raw in rows) {
      if (raw is! Map) {
        throw OnlinePaymentException.invalidResponse();
      }
      final payment = OnlinePayment.fromJson(Map<String, dynamic>.from(raw));
      if (payment.orderId.isEmpty) {
        throw OnlinePaymentException.invalidResponse();
      }
      payments.add(payment);
    }
    return payments;
  }

  /// POST `/me/bookings/{id}/online-payments` dengan body HANYA
  /// `{"purpose": "full|dp|remaining"}`.
  ///
  /// 201 = transaksi baru (`reused=false`), 200 = transaksi terbuka yang sama
  /// dipakai ulang (`reused=true`). Nominal selalu dari server; [expectedAmount]
  /// hanya untuk menandai perubahan nominal agar UI meminta peninjauan.
  Future<OnlinePaymentStart> createOnlinePayment(
    int bookingId, {
    String purpose = 'full',
    int? expectedAmount,
  }) async {
    if (bookingId <= 0) {
      throw OnlinePaymentException.invalidRequest('ID pesanan tidak valid.');
    }
    final normalizedPurpose = _validatedOnlinePurpose(purpose);
    final accountKey = _onlineAccountKey;
    final reconcileKey = '$accountKey|$bookingId';

    if (_onlinePaymentNeedsReconcile.contains(reconcileKey)) {
      final open = await _reconcileOpenOnlinePayment(
        bookingId,
        purpose: normalizedPurpose,
        accountKey: accountKey,
      );
      _onlinePaymentNeedsReconcile.remove(reconcileKey);
      if (open != null) {
        return _startFromPayment(
          open,
          bookingId: bookingId,
          purpose: normalizedPurpose,
          expectedAmount: expectedAmount,
          reused: true,
          message: 'Transaksi sebelumnya ditemukan dan dilanjutkan.',
        );
      }
    }

    ApiResponse response;
    try {
      response = await client.postWithStatus(
        '/me/bookings/$bookingId/online-payments',
        {'purpose': normalizedPurpose},
      );
    } on OnlinePaymentException {
      rethrow;
    } on ApiException catch (error) {
      final mapped = OnlinePaymentException.fromApiException(error);
      if (mapped.kind == OnlinePaymentErrorKind.timeout) {
        _onlinePaymentNeedsReconcile.add(reconcileKey);
      }
      throw mapped;
    }
    _ensureSameOnlineAccount(accountKey);
    _onlinePaymentNeedsReconcile.remove(reconcileKey);

    if (response.statusCode != 200 && response.statusCode != 201) {
      throw OnlinePaymentException.invalidResponse();
    }
    final rawData = response.body['data'];
    if (rawData is! Map) {
      throw OnlinePaymentException.invalidResponse();
    }
    final payment = OnlinePayment.fromJson(Map<String, dynamic>.from(rawData));
    return _startFromPayment(
      payment,
      bookingId: bookingId,
      purpose: normalizedPurpose,
      expectedAmount: expectedAmount,
      reused: response.statusCode == 200,
      message: response.body['message']?.toString() ?? '',
    );
  }

  Future<OnlinePayment?> _reconcileOpenOnlinePayment(
    int bookingId, {
    required String purpose,
    required String accountKey,
  }) async {
    List<OnlinePayment> payments;
    try {
      payments = await _fetchBookingOnlinePayments(bookingId);
    } on OnlinePaymentException {
      rethrow;
    } on ApiException catch (error) {
      throw OnlinePaymentException.fromApiException(error);
    }
    _ensureSameOnlineAccount(accountKey);
    for (final payment in payments) {
      if (payment.purpose == purpose && payment.isOpen) return payment;
    }
    return null;
  }

  OnlinePaymentStart _startFromPayment(
    OnlinePayment payment, {
    required int bookingId,
    required String purpose,
    int? expectedAmount,
    required bool reused,
    required String message,
  }) {
    if (payment.orderId.isEmpty) {
      throw OnlinePaymentException.invalidResponse();
    }
    if (payment.bookingId != null && payment.bookingId != bookingId) {
      throw OnlinePaymentException.invalidResponse();
    }
    if (payment.purpose != purpose) {
      throw OnlinePaymentException.invalidResponse();
    }
    if (payment.amount <= 0) {
      throw OnlinePaymentException.invalidResponse();
    }
    if (!MidtransRedirect.isAllowed(
      payment.redirectUrl,
      isProduction: payment.isProduction,
    )) {
      throw OnlinePaymentException.invalidRedirect();
    }
    return OnlinePaymentStart(
      payment: payment,
      reused: reused,
      message: message,
      amountChanged: expectedAmount != null && payment.amount.round() != expectedAmount,
    );
  }

  /// GET `/me/online-payments/{order_id}`.
  ///
  /// `synced` dibaca di envelope TERLUAR dan dipertahankan (`false` =
  /// sinkronisasi gagal; status terakhir tetap dikembalikan). Permintaan
  /// bersamaan untuk order+akun yang sama digabung.
  Future<OnlinePaymentSync> syncOnlinePayment(String orderId) {
    final normalized = orderId.trim();
    if (normalized.isEmpty) {
      return Future.error(
        OnlinePaymentException.invalidRequest('ID transaksi tidak valid.'),
      );
    }
    final accountKey = _onlineAccountKey;
    final key = '$accountKey|$normalized';
    final inFlight = _onlinePaymentSyncInFlight[key];
    if (inFlight != null) return inFlight;

    late final Future<OnlinePaymentSync> future;
    future = _fetchOnlinePaymentStatus(normalized, accountKey).whenComplete(() {
      if (identical(_onlinePaymentSyncInFlight[key], future)) {
        _onlinePaymentSyncInFlight.remove(key);
      }
    });
    _onlinePaymentSyncInFlight[key] = future;
    return future;
  }

  Future<OnlinePaymentSync> _fetchOnlinePaymentStatus(
    String orderId,
    String accountKey,
  ) async {
    final Map<String, dynamic> body;
    try {
      body = await client.get('/me/online-payments/${Uri.encodeComponent(orderId)}');
    } on OnlinePaymentException {
      rethrow;
    } on ApiException catch (error) {
      throw OnlinePaymentException.fromApiException(error);
    }
    _ensureSameOnlineAccount(accountKey);
    final rawData = body['data'];
    if (rawData is! Map) {
      throw OnlinePaymentException.invalidResponse();
    }
    final payment = OnlinePayment.fromJson(Map<String, dynamic>.from(rawData));
    if (payment.orderId.isEmpty || payment.orderId != orderId) {
      throw OnlinePaymentException.invalidResponse();
    }
    // `synced=false` di envelope terluar = pemeriksaan ke Midtrans gagal.
    // Respons normal boleh tidak menyertakan `synced` (dianggap tersinkron).
    final rawSynced = body['synced'];
    final synced = rawSynced != false;
    return OnlinePaymentSync(
      payment: payment,
      synced: synced,
      message: body['message']?.toString() ?? '',
    );
  }

  /// Dipertahankan untuk pemanggil lama; gunakan [createOnlinePayment] agar
  /// status reuse dan validasi redirect terbaca.
  Future<Map<String, dynamic>> startOnlinePayment(
    int bookingId, {
    String purpose = 'full',
  }) async {
    final started = await createOnlinePayment(bookingId, purpose: purpose);
    return started.payment.toJson();
  }

  Future<Map<String, dynamic>> submitManualPayment({
    required int bookingId,
    required String method,
    required String filePath,
    required String filename,
    required int amount,
    required DateTime transferredAt,
    String? bankName,
    String? senderName,
  }) async {
    final response = await client.postMultipart(
      '/me/bookings/$bookingId/payments',
      field: 'proof',
      filePath: filePath,
      filename: filename,
      fields: {
        'method': method,
        'amount': '$amount',
        'transferred_at': transferredAt.toIso8601String().substring(0, 10),
        if (bankName != null && bankName.isNotEmpty) 'bank_name': bankName,
        if (senderName != null && senderName.isNotEmpty)
          'sender_name': senderName,
      },
    );
    return {
      'message': response['message'] as String? ?? 'Bukti pembayaran terkirim.',
      'data': (response['data'] as Map?)?.cast<String, dynamic>() ?? const {},
    };
  }

  Future<Map<String, dynamic>> bookingTicket(int bookingId) async {
    final response = await client.get('/bookings/$bookingId/ticket');
    return (response['data'] as Map?)?.cast<String, dynamic>() ?? const {};
  }

  /// Backend: GET /api/v1/me/profile
  Future<Map<String, dynamic>> getProfile() async {
    try {
      final json = await client.get('/me/profile');
      final data = (json['data'] ?? json) as Map<String, dynamic>;
      if (data['name'] != null && currentUser != null) {
        currentUser = AppUser(
          id: currentUser!.id,
          name: data['name'] as String? ?? currentUser!.name,
          email: data['email'] as String? ?? currentUser!.email,
          isAdmin: currentUser!.isAdmin,
          role: currentUser!.role,
          roleLabel: currentUser!.roleLabel,
          phone: data['phone'] as String? ?? currentUser!.phone,
        );
      }
      return data;
    } on ApiException catch (e) {
      if (e.statusCode != null && e.statusCode! >= 400 && e.statusCode! < 500) {
        rethrow;
      }
      return {};
    } catch (_) {
      return {};
    }
  }

  /// Backend: PATCH /api/v1/me/profile
  Future<Map<String, dynamic>> updateProfile(Map<String, dynamic> fields,
  ) async {
    try {
      final json = await client.patch('/me/profile', fields);
      final data = (json['data'] ?? json) as Map<String, dynamic>;
      if (currentUser != null) {
        currentUser = AppUser(
          id: currentUser!.id,
          name: fields['name'] as String? ?? currentUser!.name,
          email: currentUser!.email,
          isAdmin: currentUser!.isAdmin,
          role: currentUser!.role,
          roleLabel: currentUser!.roleLabel,
          phone: fields['phone'] as String? ?? currentUser!.phone,
        );
      }
      if (data['name'] != null && currentUser != null) {
        currentUser = AppUser(
          id: currentUser!.id,
          name: data['name'] as String? ?? currentUser!.name,
          email: data['email'] as String? ?? currentUser!.email,
          isAdmin: currentUser!.isAdmin,
          role: currentUser!.role,
          roleLabel: currentUser!.roleLabel,
          phone: data['phone'] as String? ?? currentUser!.phone,
        );
      }
      return data;
    } on ApiException {
      // Jangan menelan kegagalan sebagai sukses: form harus bisa menampilkan
      // pesan aman untuk 5xx, timeout, maupun koneksi putus.
      rethrow;
    }
  }

  /// Backend: GET /api/v1/admin/departure-groups
  Future<List<Map<String, dynamic>>> getAdminDepartureGroups({String? month, int? packageId,
  }) async {
    final query = <String, String>{};
    if (month != null) query['month'] = month;
    if (packageId != null) query['package_id'] = packageId.toString();

    final queryString = Uri(queryParameters: query).query;
    final path = query.isEmpty
        ? '/admin/departure-groups'
        : '/admin/departure-groups?$queryString';
    try {
      final json = await client.get(path);
      final list = (json['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      return list;
    } catch (_) {
      return [];
    }
  }

  /// Backend: GET /api/v1/sos — melempar [ApiException] bila gagal.
  ///
  /// Versi lama menelan error menjadi `[]`, sehingga UI menampilkan
  /// "tidak ada SOS" padahal request gagal. Jangan kembalikan perilaku itu.
  Future<List<Map<String, dynamic>>> getSosReports({
    String? status,
    int? page,
    int perPage = 20,
  }) async {
    final json = await client.get('/sos', query: {
      if (status != null && status.isNotEmpty) 'status': status,
      'page': ?page,
      'per_page': perPage,
    },
    );
    return (json['data'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
  }

  /// Backend: GET /api/v1/departure-groups/{id}/tracker
  /// Hasil terklasifikasi `GET /departure-groups/{id}/tracker`.
  ///
  /// Versi lama menelan semua kegagalan menjadi `{}`, sehingga UI menghitung
  /// statistik nol dan menampilkan seolah grup kosong padahal request gagal.
  Future<TrackerFetchResult> getDepartureGroupTrackerStrict(
    int departureGroupId,
  ) async {
    try {
      final json = await client
          .get('/departure-groups/$departureGroupId/tracker',
      );
      final data = (json['data'] as Map<String, dynamic>?) ?? json;
      return TrackerFetchResult(TrackerFetchStatus.ok, data: data);
    } on ApiException catch (e) {
      final code = e.statusCode;
      if (code == null) {
        return TrackerFetchResult(TrackerFetchStatus.network,
            message: e.message,
        );
      }
      final status = code == 401 || code == 403
          ? TrackerFetchStatus.unauthorized
          : TrackerFetchStatus.server;
      return TrackerFetchResult(status, message: e.message, statusCode: code);
    } catch (e) {
      return TrackerFetchResult(TrackerFetchStatus.network, message: '$e');
    }
  }

  Future<Map<String, dynamic>> getDepartureGroupTracker(int departureGroupId,
  ) async {
    try {
      final json = await client.get('/departure-groups/$departureGroupId/tracker',
      );
      return (json['data'] as Map<String, dynamic>?) ?? {};
    } catch (_) {
      return {};
    }
  }

  /// Backend: PATCH /api/v1/sos/{id}/handling
  /// Melempar [ApiException] bila gagal: kegagalan simpan TIDAK boleh tampil
  /// sebagai "selesai" (AC MFE-028). Konflik status datang sebagai 409.
  Future<Map<String, dynamic>> handleSosReport(
    int sosReportId, {
    required String action,
    required String expectedStatus,
    String? note,
  }) async {
    assert(action == 'acknowledge' || action == 'resolve');
    final json = await client.patch('/sos/$sosReportId/handling', {
      'action': action,
      'expected_status': expectedStatus,
      if (note != null && note.isNotEmpty) 'note': note,
    });
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  /// Versi ketat dari [getSosReports]: kegagalan jaringan/izin tidak lagi
  /// berubah menjadi daftar kosong yang menipu (false empty state).
  Future<List<Map<String, dynamic>>> getSosReportsStrict({
    String? status,
    int? page,
    int perPage = 20,
  }) => getSosReports(status: status, page: page, perPage: perPage);

  /// Backend: GET /api/v1/muthawwif
  Future<List<Map<String, dynamic>>> getMuthawwifList() async {
    try {
      final json = await client.get('/muthawwif');
      final list = (json['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      return list;
    } catch (_) {
      return [];
    }
  }

  /// Backend: GET /api/v1/departures (Role: admin & muthawwif)
  Future<List<Map<String, dynamic>>> getDepartures({String? month}) async {
    final path = month != null ? '/departures?month=$month' : '/departures';
    try {
      final json = await client.get(path);
      final list = (json['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      return list;
    } catch (_) {
      return [];
    }
  }

  /// Versi strict dari [getDepartures]: error dilempar, bukan ditelan jadi [],
  /// dan seluruh halaman diambil bila backend mengirim `meta.last_page`.
  /// Dipakai layar tracker muthawwif agar bisa membedakan "tidak ada grup"
  /// dari "request gagal" (yang harus memunculkan tombol coba lagi).
  Future<List<Map<String, dynamic>>> getDeparturesStrict({String? month,
  }) async {
    final rows = <Map<String, dynamic>>[];
    var page = 1;
    while (true) {
      final query = <String, dynamic>{'page': page};
      if (month != null) query['month'] = month;
      final json = await client.get('/departures', query: query);
      final list = (json['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      rows.addAll(list);
      final meta = (json['meta'] as Map?)?.cast<String, dynamic>();
      final lastPage = (meta?['last_page'] as num?)?.toInt();
      if (list.isEmpty || lastPage == null || page >= lastPage) break;
      page++;
      if (page > 50) break;
    }
    return rows;
  }

  /// Seperti [getMuthawwifJemaah], tetapi mengambil seluruh halaman dan
  /// melempar error alih-alih menelan kegagalan menjadi daftar kosong.
  ///
  /// Penting untuk penemuan grup: grup yang ditugaskan bisa muncul di halaman
  /// kedua daftar jemaah, dan kegagalan 401/403/5xx tidak boleh disamakan
  /// dengan "muthawwif tidak punya jemaah".
  Future<List<Map<String, dynamic>>> getMuthawwifJemaahStrict({
    String? query,
    int? departureGroupId,
  }) async {
    final rows = <Map<String, dynamic>>[];
    var page = 1;
    while (true) {
      final params = <String, dynamic>{'page': page};
      if (query != null && query.isNotEmpty) params['q'] = query;
      if (departureGroupId != null) {
        params['departure_group_id'] = departureGroupId;
      }
      final json = await client.get('/jemaah', query: params);
      final list = (json['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      rows.addAll(list);
      final meta = (json['meta'] as Map?)?.cast<String, dynamic>();
      final lastPage = (meta?['last_page'] as num?)?.toInt();
      if (list.isEmpty || lastPage == null || page >= lastPage) break;
      page++;
      if (page > 50) break;
    }
    return rows;
  }

  /// Backend: GET /api/v1/jemaah (Role: admin & muthawwif)
  Future<List<Map<String, dynamic>>> getMuthawwifJemaah({String? query, int? departureGroupId,
  }) async {
    final queryParams = <String, String>{};
    if (query != null && query.isNotEmpty) {
      queryParams['q'] = query;
    }
    if (departureGroupId != null) {
      queryParams['departure_group_id'] = departureGroupId.toString();
    }
    final queryString = Uri(queryParameters: queryParams).query;
    final path = queryString.isEmpty ? '/jemaah' : '/jemaah?$queryString';
    try {
      final json = await client.get(path);
      final list = (json['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      return list;
    } catch (_) {
      return [];
    }
  }

  /// Backend: GET /api/v1/jemaah/{id} (Role: admin & muthawwif)
  Future<Map<String, dynamic>> getJemaahDetail(int userId) async {
    try {
      final json = await client.get('/jemaah/$userId');
      return (json['data'] as Map<String, dynamic>?) ?? {};
    } catch (_) {
      return {};
    }
  }

  /// Backend: GET /api/v1/documents — melempar error agar UI bisa membedakan kosong vs gagal.
  Future<List<Map<String, dynamic>>> getDocumentsStrict() async {
    final json = await client.get('/documents');
    return (json['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
  }

  /// Backend: GET /api/v1/documents — dokumen milik akun yang login.
  Future<List<Map<String, dynamic>>> getDocuments() async {
    try {
      final json = await client.get('/documents');
      return (json['data'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    } catch (_) {
      return [];
    }
  }

  /// Backend: POST /api/v1/documents/upload (multipart).
  Future<Map<String, dynamic>> uploadDocument(String filePath, {required String filename, required String documentType,
  }) async {
    final json = await client.postMultipart(
      '/documents/upload',
      field: 'document',
      filePath: filePath,
      filename: filename,
      fields: {'document_type': documentType},
    );
    return (json['data'] as Map<String, dynamic>?) ?? {};
  }

  /// Backend: GET /api/v1/documents/{id}/content (Bearer token).
  Future<List<int>> downloadDocument(int id) => client.getBytes('/documents/$id/content');

  Future<SosCancelOutcome> cancelActiveSos() async {
    try {
      final json = await client.post('/me/sos/cancel');
      final message = (json['message'] as String?)?.trim() ?? '';
      final data = json['data'];
      if (data == null) {
        return SosCancelOutcome(
          SosCancelStatus.none,
          message: message.isEmpty
              ? 'Tidak ada SOS aktif untuk dibatalkan.'
              : message,
        );
      }
      if (data is! Map) {
        return const SosCancelOutcome(
          SosCancelStatus.failed,
          message: 'Respons pembatalan SOS dari server tidak valid.',
        );
      }
      final report = data.cast<String, dynamic>();
      final id = (report['id'] as num?)?.toInt();
      if (id == null || id <= 0) {
        return const SosCancelOutcome(
          SosCancelStatus.failed,
          message: 'Respons pembatalan SOS tidak memuat id laporan.',
        );
      }
      return SosCancelOutcome(
        SosCancelStatus.cancelled,
        message: message.isEmpty ? 'Panggilan darurat dibatalkan.' : message,
        report: report,
      );
    } on ApiException catch (e) {
      switch (e.statusCode) {
        case 401:
          return const SosCancelOutcome(
            SosCancelStatus.failed,
            message: 'Sesi berakhir. Masuk ulang lalu coba batalkan kembali.',
          );
        case 403:
          return const SosCancelOutcome(
            SosCancelStatus.rejected,
            message: 'Akun ini tidak berhak membatalkan SOS.',
          );
        case 422:
          return SosCancelOutcome(
            SosCancelStatus.rejected,
            message: e.message.trim().isEmpty
                ? 'Pembatalan SOS tidak dapat diproses.'
                : e.message.trim(),
          );
        default:
          return SosCancelOutcome(
            SosCancelStatus.failed,
            message: e.statusCode == null
                ? 'Pembatalan SOS gagal. Periksa koneksi lalu coba lagi.'
                : 'Pembatalan SOS gagal (${e.statusCode}). Coba lagi.',
          );
      }
    } catch (_) {
      return const SosCancelOutcome(
        SosCancelStatus.failed,
        message: 'Pembatalan SOS gagal. Periksa koneksi lalu coba lagi.',
      );
    }
  }
}
