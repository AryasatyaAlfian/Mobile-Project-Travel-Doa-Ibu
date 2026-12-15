/// Memori sesi AI Assistant di perangkat.
///
/// Backend 80bf908 menyimpan riwayat percakapan di server per `conversation_id`
/// (`POST /assistant/chat`, `GET /assistant/conversations`,
/// `GET /assistant/conversations/{id}`). Karena itu klien TIDAK menyimpan
/// salinan transkrip: yang disimpan hanya `conversation_id` terakhir per user
/// id, agar:
/// - POST pertama tanpa `conversation_id`, lalu id dari respons dikirim pada
///   pesan lanjutan;
/// - panel yang dibuka kembali memuat riwayat dari server;
/// - akun lain tidak pernah memakai sesi akun sebelumnya;
/// - logout / ganti akun membersihkan state.
class AssistantConversationMemory {
  AssistantConversationMemory();

  /// Dipakai [showAssistantPanel] dalam sesi aplikasi yang sama.
  static final AssistantConversationMemory shared = AssistantConversationMemory();

  final Map<int, String> _conversationIds = {};

  String? conversationIdFor(int userId) => _conversationIds[userId];

  void setConversationId(int userId, String? conversationId) {
    final id = conversationId?.trim();
    if (id == null || id.isEmpty) {
      _conversationIds.remove(userId);
      return;
    }
    _conversationIds[userId] = id;
  }

  void clear(int userId) => _conversationIds.remove(userId);

  void clearAll() => _conversationIds.clear();
}
