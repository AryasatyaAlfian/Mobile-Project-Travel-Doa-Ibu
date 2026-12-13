/// Model respons AI Assistant (kontrak POST /api/v1/assistant/chat).
///
/// Backend mengembalikan `{data: {status, reason, answer, sources, message,
/// escalation, redacted}}`. Status semantik TIDAK boleh disamakan dengan
/// "selesai menjawab": `unknown`/`out_of_scope` tetap 200 tetapi bukan jawaban.
enum AssistantStatus { answered, unknown, outOfScope, unavailable }

AssistantStatus assistantStatusFrom(String? raw) {
  switch ((raw ?? '').trim().toLowerCase()) {
    case 'answered':
      return AssistantStatus.answered;
    case 'unknown':
      return AssistantStatus.unknown;
    case 'out_of_scope':
      return AssistantStatus.outOfScope;
    case 'unavailable':
      return AssistantStatus.unavailable;
    default:
      // Status tak dikenal diperlakukan sebagai unavailable supaya UI tidak
      // menampilkan teks apa pun sebagai jawaban resmi.
      return AssistantStatus.unavailable;
  }
}

class AssistantSource {
  const AssistantSource({
    required this.title,
    this.id,
    this.type,
    this.url,
    this.snippet,
  });

  final String title;
  final String? id;
  final String? type; // mis. "package", "faq", "manasik"
  final String? url;
  final String? snippet;

  bool get isPackage => (type ?? '').toLowerCase() == 'package';

  factory AssistantSource.fromJson(Map<String, dynamic> json) => AssistantSource(
        title: (json['title'] ?? json['name'] ?? 'Sumber') as String,
        id: json['id']?.toString(),
        type: json['type'] as String?,
        url: json['url'] as String?,
        snippet: json['snippet'] as String?,
      );

  static List<AssistantSource> listFrom(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => AssistantSource.fromJson(e.cast<String, dynamic>()))
        .where((s) => s.title.trim().isNotEmpty)
        .toList(growable: false);
  }
}

class AssistantReply {
  const AssistantReply({
    required this.status,
    this.answer,
    this.message,
    this.sources = const [],
    this.escalation = false,
    this.redacted = false,
    this.reason,
  });

  final AssistantStatus status;
  final String? answer;
  final String? message;
  final List<AssistantSource> sources;
  final bool escalation;
  final bool redacted;
  final String? reason;

  /// True hanya bila backend benar-benar memberi jawaban dalam cakupan.
  bool get hasAnswer =>
      status == AssistantStatus.answered && (answer?.trim().isNotEmpty ?? false);

  /// Boleh menawarkan eskalasi WhatsApp? Hanya untuk status yang memang
  /// "tidak bisa dijawab", bukan karena input kosong atau error jaringan.
  bool get canEscalate =>
      escalation &&
      (status == AssistantStatus.unknown ||
          status == AssistantStatus.outOfScope ||
          status == AssistantStatus.unavailable);

  factory AssistantReply.fromJson(Map<String, dynamic> json) {
    final answer = (json['answer'] as String?)?.trim();
    return AssistantReply(
      status: assistantStatusFrom(json['status'] as String?),
      answer: (answer == null || answer.isEmpty) ? null : answer,
      message: json['message'] as String?,
      sources: AssistantSource.listFrom(json['sources']),
      escalation: json['escalation'] == true,
      redacted: json['redacted'] == true,
      reason: json['reason'] as String?,
    );
  }

  static const unavailableFallback = AssistantReply(
    status: AssistantStatus.unavailable,
    message: 'Layanan AI sedang tidak tersedia. Coba lagi beberapa saat.',
  );
}
