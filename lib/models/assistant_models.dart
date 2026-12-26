/// Model respons AI Assistant (kontrak POST /api/v1/assistant/chat).
///
/// Backend mengembalikan `{data: {status, reason, answer, sources, message,
/// escalation, redacted}}`. Status semantik TIDAK boleh disamakan dengan
/// "selesai menjawab": `unknown`/`out_of_scope` tetap 200 tetapi bukan jawaban.
enum AssistantStatus { answered, unknown, outOfScope, unavailable }

const Set<String> _knownStatuses = <String>{
  'answered',
  'unknown',
  'out_of_scope',
  'unavailable',
};

/// True hanya bila backend mengirim salah satu status yang dikenal kontrak.
/// Nilai tak dikenal tetap dipetakan ke [AssistantStatus.unavailable] untuk
/// tampilan, tetapi tidak boleh membuka eskalasi WhatsApp.
bool assistantStatusIsKnown(String? raw) =>
    _knownStatuses.contains((raw ?? '').trim().toLowerCase());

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

/// Konversi nilai JSON yang tidak selalu string menjadi teks yang aman.
/// Payload backend yang menyimpang dari kontrak tidak boleh membuat seluruh
/// respons gagal di-parse (dan tampil seperti gangguan jaringan).
String? _text(Object? value) {
  if (value == null) return null;
  if (value is String) return value;
  if (value is num || value is bool) return value.toString();
  return null;
}

/// `escalation` di backend nyata bisa berupa `null`, boolean, atau objek
/// kontak muthawwif. Objek hanya dianggap permintaan eskalasi bila membawa
/// field kontak — bukan sembarang objek.
bool _escalationRequested(Object? raw) {
  if (raw == true) return true;
  if (raw is Map) {
    const contactKeys = <String>{
      'available',
      'reason',
      'muthawwif',
      'whatsapp',
      'group_whatsapp_url',
    };
    return contactKeys.any(raw.containsKey);
  }
  return false;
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

  factory AssistantSource.fromJson(Map<String, dynamic> json) {
    final title = _text(json['title'] ?? json['name'])?.trim();
    return AssistantSource(
      title: title == null || title.isEmpty ? 'Sumber' : title,
      id: _text(json['id']),
      type: _text(json['type']),
      url: _text(json['url']),
      snippet: _text(json['snippet']),
    );
  }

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
    this.statusRecognized = true,
  });

  final AssistantStatus status;
  final String? answer;
  final String? message;
  final List<AssistantSource> sources;
  final bool escalation;
  final bool redacted;
  final String? reason;

  /// False bila `status` dari backend tidak dikenal kontrak. Nilainya tetap
  /// ditampilkan sebagai [AssistantStatus.unavailable], tetapi bukan alasan
  /// sah untuk menawarkan eskalasi WhatsApp.
  final bool statusRecognized;

  /// True hanya bila backend benar-benar memberi jawaban dalam cakupan.
  bool get hasAnswer =>
      status == AssistantStatus.answered && (answer?.trim().isNotEmpty ?? false);

  /// Boleh menawarkan eskalasi WhatsApp? Hanya untuk status yang memang
  /// "tidak bisa dijawab", bukan karena input kosong, status tak dikenal,
  /// atau error jaringan/HTTP (401/403/422/429).
  bool get canEscalate =>
      statusRecognized &&
      escalation &&
      (status == AssistantStatus.unknown ||
          status == AssistantStatus.outOfScope ||
          status == AssistantStatus.unavailable);

  factory AssistantReply.fromJson(Map<String, dynamic> json) {
    final rawStatus = _text(json['status']);
    final answer = _text(json['answer'])?.trim();
    return AssistantReply(
      status: assistantStatusFrom(rawStatus),
      answer: (answer == null || answer.isEmpty) ? null : answer,
      message: _text(json['message']),
      sources: AssistantSource.listFrom(json['sources']),
      escalation: _escalationRequested(json['escalation']),
      redacted: json['redacted'] == true,
      reason: _text(json['reason']),
      statusRecognized: assistantStatusIsKnown(rawStatus),
    );
  }

  static const unavailableFallback = AssistantReply(
    status: AssistantStatus.unavailable,
    message: 'Layanan AI sedang tidak tersedia. Coba lagi beberapa saat.',
  );
}
