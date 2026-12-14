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

  Future<AssistantReply> ask(String message) async {
    final text = message.trim();
    if (text.isEmpty) {
      throw const AssistantInputException('Pertanyaan masih kosong.');
    }
    if (text.length > maxMessageLength) {
      throw const AssistantInputException(
        'Pertanyaan terlalu panjang (maksimum 1000 karakter).',
      );
    }
    if (qaFixture) return _fixtureReply(text);
    try {
      final res = await _client.post('/assistant/chat', {'message': text});
      final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? res;
      return AssistantReply.fromJson(data);
    } on ApiException catch (e) {
      if (e.statusCode == 503) {
        return AssistantReply(
          status: AssistantStatus.unavailable,
          message: e.message.isNotEmpty
              ? e.message
              : AssistantReply.unavailableFallback.message,
          escalation: true,
          reason: e.errorCode,
        );
      }
      rethrow;
    }
  }
}

class AssistantInputException implements Exception {
  const AssistantInputException(this.message);
  final String message;

  @override
  String toString() => message;
}
