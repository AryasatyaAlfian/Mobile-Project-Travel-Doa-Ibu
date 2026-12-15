import 'package:flutter/foundation.dart';

import '../../models/assistant_models.dart';
import '../../services/assistant_api.dart';

enum AssistantChatState {
  idle,
  sending,
  answered,
  unknown,
  outOfScope,
  unavailable,
  escalated,
  refused,
  error,
}

/// State chat eksplisit (bukan boolean loading) + penjaga respons basi.
class AssistantController extends ChangeNotifier {
  AssistantController(this._api, {String? conversationId})
      : _conversationId = conversationId;

  final AssistantApi _api;

  AssistantChatState _state = AssistantChatState.idle;
  AssistantReply? _reply;
  String? _lastQuestion;
  String? _errorMessage;
  String? _conversationId;
  int _seq = 0;
  bool _disposed = false;

  AssistantChatState get state => _state;
  AssistantReply? get reply => _reply;
  String? get lastQuestion => _lastQuestion;
  String? get errorMessage => _errorMessage;

  /// ID sesi chat server yang dipakai untuk pesan lanjutan.
  String? get conversationId => _conversationId;
  bool get isBusy => _state == AssistantChatState.sending;
  bool get canRetry =>
      _lastQuestion != null &&
      (_state == AssistantChatState.error ||
          _state == AssistantChatState.unavailable);

  bool canSend(String input) => !isBusy && input.trim().isNotEmpty;

  /// Kirim pertanyaan. Double-tap diabaikan selama request berjalan, dan
  /// respons lama tidak boleh menimpa state setelah request baru/dispose.
  Future<void> ask(String input) async {
    if (!canSend(input)) return;
    final question = input.trim();
    _lastQuestion = question;
    _errorMessage = null;
    _reply = null;
    _state = AssistantChatState.sending;
    final id = ++_seq;
    _safeNotify();

    try {
      final reply = await _api.ask(question, conversationId: _conversationId);
      if (_disposed || id != _seq) return;
      _reply = reply;
      final nextConversation = reply.conversationId;
      if (nextConversation != null && nextConversation.isNotEmpty) {
        _conversationId = nextConversation;
      }
      switch (reply.status) {
        case AssistantStatus.answered:
          _state = reply.hasAnswer
              ? AssistantChatState.answered
              : AssistantChatState.unavailable;
          break;
        case AssistantStatus.unknown:
          _state = AssistantChatState.unknown;
          break;
        case AssistantStatus.outOfScope:
          _state = AssistantChatState.outOfScope;
          break;
        case AssistantStatus.unavailable:
          _state = AssistantChatState.unavailable;
          break;
        case AssistantStatus.escalated:
          _state = AssistantChatState.escalated;
          break;
        case AssistantStatus.refused:
          _state = AssistantChatState.refused;
          break;
      }
    } on AssistantInputException catch (e) {
      if (_disposed || id != _seq) return;
      _state = AssistantChatState.error;
      _errorMessage = e.message;
    } on AssistantServiceException catch (e) {
      if (_disposed || id != _seq) return;
      if (e.statusCode == 404) {
        // conversation_id tersimpan sudah tidak ada / milik akun lain:
        // buang id agar percobaan berikutnya mulai sesi baru.
        _conversationId = null;
      }
      _state = AssistantChatState.error;
      _errorMessage = e.message;
    } catch (_) {
      if (_disposed || id != _seq) return;
      _state = AssistantChatState.error;
      _errorMessage = 'Jawaban belum diterima. Periksa koneksi lalu coba lagi.';
    }
    _safeNotify();
  }

  Future<void> retry() async {
    final q = _lastQuestion;
    if (q == null) return;
    _state = AssistantChatState.idle;
    await ask(q);
  }

  /// Muat sesi lama dari server untuk membuka kembali percakapan.
  /// Mengembalikan null bila sesi tidak ditemukan (404) dan membersihkan id
  /// tersimpan; error lain diteruskan sebagai [AssistantServiceException].
  Future<AssistantConversationDetail?> openConversation(String id) async {
    final detail = await _api.getConversation(id);
    if (detail == null) {
      _conversationId = null;
      return null;
    }
    _conversationId = detail.id;
    return detail;
  }

  Future<AssistantConversationPage> listConversations({
    int page = 1,
    int perPage = 20,
  }) => _api.listConversations(page: page, perPage: perPage);

  /// Mulai percakapan baru: sesi berikutnya dikirim tanpa `conversation_id`.
  void startNewConversation() {
    _seq++;
    _conversationId = null;
    _state = AssistantChatState.idle;
    _reply = null;
    _lastQuestion = null;
    _errorMessage = null;
    _safeNotify();
  }

  /// Dipanggil saat panel ditutup/logout: respons yang masih terbang dibuang.
  void reset() {
    _seq++;
    _state = AssistantChatState.idle;
    _reply = null;
    _lastQuestion = null;
    _errorMessage = null;
    _safeNotify();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
