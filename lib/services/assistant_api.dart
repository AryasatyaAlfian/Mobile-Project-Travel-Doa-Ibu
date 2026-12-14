import '../core/api_client.dart';
import '../models/assistant_models.dart';

/// Klien tipis untuk AI Assistant. Tidak mengirim profil, dokumen, NIK,
/// paspor, GPS, atau data SOS — hanya pertanyaan saat ini (kontrak stateless).
class AssistantApi {
  AssistantApi(this._client);

  final ApiClient _client;

  static const int maxMessageLength = 1000;

  /// Fixture QA HANYA aktif bila build diberi --dart-define=AI_QA_FIXTURE=true
  /// (debug QA). Tidak pernah aktif di build distribusi.
  static const bool qaFixture = bool.fromEnvironment('AI_QA_FIXTURE');

  Future<AssistantReply> _fixtureReply(String text) async {
    await Future<void>.delayed(const Duration(seconds: 2)); // typing terlihat
    final t = text.toLowerCase();
    if (t.contains('dokumen')) {
      return const AssistantReply(
        status: AssistantStatus.answered,
        answer: 'Dokumen yang perlu disiapkan: paspor berlaku minimal 8 bulan, '
            'buku nikah (bila pasangan), dan dokumen pendukung lainnya. '
            '(QA FIXTURE — bukan jawaban AI live)',
      );
    }
    if (t.contains('paket')) {
      return AssistantReply(
        status: AssistantStatus.answered,
        answer: 'Berikut paket yang tersedia di katalog. (QA FIXTURE)',
        sources: const [
          AssistantSource(id: 'package-13', type: 'package', title: 'Paket Lombok'),
        ],
      );
    }
    if (t.contains('pemandu')) {
      return const AssistantReply(
        status: AssistantStatus.answered,
        answer: 'Pemandu wisata mendampingi sesuai program perjalanan. (QA FIXTURE)',
      );
    }
    if (t.contains('manasik')) {
      return const AssistantReply(
        status: AssistantStatus.answered,
        answer: 'Manasik umrah dilaksanakan sebelum keberangkatan. (QA FIXTURE)',
      );
    }
    return const AssistantReply(
      status: AssistantStatus.unknown,
      message: 'Belum ada informasi resmi untuk pertanyaan ini.',
      escalation: true,
    );
  }

  Future<AssistantReply> ask(String message, {String? conversationId}) async {
    final text = message.trim();
    if (text.isEmpty) {
      throw const AssistantInputException('Pertanyaan masih kosong.');
    }
    if (text.length > maxMessageLength) {
      throw const AssistantInputException(
        'Pertanyaan terlalu panjang (maksimum 1000 karakter).',
      );
    }
    final cid = conversationId?.trim();
    if (qaFixture) return _fixtureReply(text);
    try {
      // Kontrak backend: hanya `message` (+ `conversation_id` UUID bila
      // melanjutkan sesi). Profil, dokumen, NIK/paspor, GPS/SOS, dan riwayat
      // lokal tidak pernah dikirim — memori ada di server per sesi.
      final body = <String, dynamic>{
        'message': text,
        if (cid != null && cid.isNotEmpty) 'conversation_id': cid,
      };
      final res = await _client.post('/assistant/chat', body);
      final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? res;
      return AssistantReply.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 503) {
        // 503 dari backend tetap membawa `data` lengkap (status unavailable,
        // conversation_id, escalation, redacted[]). Pakai bila berbentuk
        // kontrak; bila proxy/HTML, jatuh ke pesan aman tanpa eskalasi palsu.
        final data = e.data;
        if (data != null) {
          final parsed = AssistantReply.fromJson(data);
          if (parsed.statusRecognized && parsed.status == AssistantStatus.unavailable) {
            return parsed;
          }
        }
        final serverMessage = e.message.trim();
        return AssistantReply(
          status: AssistantStatus.unavailable,
          message: serverMessage.isEmpty ||
                  serverMessage == 'Terjadi kesalahan (503).'
              ? AssistantReply.unavailableFallback.message
              : serverMessage,
          // Jangan membuka eskalasi hanya dari kode HTTP: tanpa payload
          // kontrak yang membawa kontak, tombol WhatsApp tidak ditawarkan.
          reason: e.errorCode,
        );
      }
      throw _serviceError(e);
    }
  }

  /// `GET /api/v1/assistant/conversations` — daftar sesi milik akun (paginasi).
  Future<AssistantConversationPage> listConversations({
    int page = 1,
    int perPage = 20,
  }) async {
    try {
      final res = await _client.get(
        '/assistant/conversations',
        query: {'page': page, 'per_page': perPage},
      );
      return AssistantConversationPage.fromJson(res);
    } on ApiException catch (e) {
      throw _serviceError(e);
    }
  }

  /// `GET /api/v1/assistant/conversations/{id}` — buka kembali sesi lama.
  /// 404 (tidak ada / milik akun lain) dikembalikan sebagai `null` agar UI
  /// bisa menghapus id tersimpan dan berkata jujur, bukan menampilkan error
  /// jaringan.
  Future<AssistantConversationDetail?> getConversation(String id) async {
    final cid = id.trim();
    if (cid.isEmpty) return null;
    try {
      final res = await _client.get(
        '/assistant/conversations/${Uri.encodeComponent(cid)}',
      );
      final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? res;
      return AssistantConversationDetail.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      throw _serviceError(e);
    }
  }

  /// Menerjemahkan error HTTP/transport menjadi pesan yang aman ditampilkan.
  /// Tidak pernah menyalin pesan server untuk 401/403/5xx (bisa memuat detail
  /// internal); 422 memakai pesan validasi karena memang untuk pengguna.
  /// Semua error ini TIDAK membuka eskalasi WhatsApp.
  static AssistantServiceException _serviceError(ApiException e) {
    final code = e.statusCode;
    switch (code) {
      case 401:
        return const AssistantServiceException(
          'Sesi Anda berakhir. Silakan masuk kembali.',
          statusCode: 401,
        );
      case 403:
        return const AssistantServiceException(
          'Akun ini tidak memiliki akses ke Asisten AI.',
          statusCode: 403,
        );
      case 404:
        return const AssistantServiceException(
          'Sesi percakapan tidak ditemukan. Mulai percakapan baru.',
          statusCode: 404,
        );
      case 408:
        return const AssistantServiceException(
          'Server tidak merespons. Coba lagi.',
          statusCode: 408,
        );
      case 422:
        final fieldErrors = e.errors['message'];
        final cidErrors = e.errors['conversation_id'];
        final validation = fieldErrors != null && fieldErrors.isNotEmpty
            ? fieldErrors.first
            : (cidErrors != null && cidErrors.isNotEmpty
                ? cidErrors.first
                : e.message);
        return AssistantServiceException(validation, statusCode: 422);
      case 429:
        final wait = e.retryAfterSeconds;
        return AssistantServiceException(
          wait != null && wait > 0
              ? 'Terlalu banyak pertanyaan. Coba lagi dalam $wait detik.'
              : 'Terlalu banyak pertanyaan. Coba lagi beberapa saat.',
          statusCode: 429,
          retryAfterSeconds: wait,
        );
      default:
        if (code == null) {
          // Timeout/kegagalan transport dari ApiClient tidak membawa status.
          return const AssistantServiceException(
            'Tidak dapat menghubungi server. Periksa koneksi lalu coba lagi.',
          );
        }
        if (code >= 500) {
          return AssistantServiceException(
            'Asisten AI sedang bermasalah. Coba lagi beberapa saat.',
            statusCode: code,
          );
        }
        return AssistantServiceException(
          'Permintaan asisten gagal ($code). Coba lagi.',
          statusCode: code,
        );
    }
  }
}

/// Error tak terduga saat memanggil asisten (HTTP 401/403/408/422/429/5xx
/// selain 503, atau transport). Pesan sudah aman ditampilkan dan tidak
/// dianggap sebagai alasan eskalasi WhatsApp.
class AssistantServiceException implements Exception {
  const AssistantServiceException(
    this.message, {
    this.statusCode,
    this.retryAfterSeconds,
  });

  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;

  @override
  String toString() => message;
}

class AssistantInputException implements Exception {
  const AssistantInputException(this.message);
  final String message;

  @override
  String toString() => message;
}
