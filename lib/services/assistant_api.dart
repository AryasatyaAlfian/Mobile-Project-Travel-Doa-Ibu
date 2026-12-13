import '../core/api_client.dart';
import '../models/assistant_models.dart';

/// Klien tipis untuk AI Assistant. Tidak mengirim profil, dokumen, NIK,
/// paspor, GPS, atau data SOS — hanya pertanyaan saat ini (kontrak stateless).
class AssistantApi {
  AssistantApi(this._client);

  final ApiClient _client;

  static const int maxMessageLength = 1000;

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
