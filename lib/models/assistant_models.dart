/// Model respons AI Assistant (kontrak `POST /api/v1/assistant/chat`,
/// backend 80bf908).
///
/// Backend mengembalikan `{data: {conversation_id, status, reason, answer,
/// sources, message, escalation, redacted}}`.
/// - `status`: `answered`, `unknown`, `out_of_scope`, `unavailable`,
///   `escalated`, `refused`.
/// - `redacted`: daftar `List<String>` kategori data pribadi yang disamarkan
///   (`passport`, `nik`, `phone`, `email`, `location`, `number`), BUKAN boolean.
/// - `escalation` (jemaah): objek kontak (`available`, `reason`, `muthawwif`,
///   `whatsapp`, `group_whatsapp_url`, dan pada status `escalated` ditambah
///   `travel_contact` = kontak kantor travel). `null` untuk role lain/answered.
enum AssistantStatus {
  answered,
  unknown,
  outOfScope,
  unavailable,
  escalated,
  refused,
}

const Set<String> _knownStatuses = <String>{
  'answered',
  'unknown',
  'out_of_scope',
  'unavailable',
  'escalated',
  'refused',
};

/// Label status asisten yang ditampilkan di UI.
String assistantStatusLabel(AssistantStatus status) {
  switch (status) {
    case AssistantStatus.answered:
      return 'Dijawab asisten';
    case AssistantStatus.unknown:
      return 'Belum ada informasi resmi';
    case AssistantStatus.outOfScope:
      return 'Di luar cakupan';
    case AssistantStatus.unavailable:
      return 'Asisten tidak tersedia';
    case AssistantStatus.escalated:
      return 'Diteruskan ke muthawwif';
    case AssistantStatus.refused:
      return 'Permintaan ditolak asisten';
  }
}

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
    case 'escalated':
      return AssistantStatus.escalated;
    case 'refused':
      return AssistantStatus.refused;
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

int? _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

DateTime? _date(Object? value) {
  final raw = _text(value);
  if (raw == null || raw.trim().isEmpty) return null;
  return DateTime.tryParse(raw.trim());
}

/// `redacted` dari backend adalah daftar kategori (bukan boolean).
/// Payload lama (`true`/`false`) atau cacat (bukan list, item non-string)
/// menghasilkan daftar kosong tanpa melempar.
List<String> _redactedList(Object? raw) {
  if (raw is! List) return const <String>[];
  final out = <String>[];
  for (final item in raw) {
    if (item is! String) continue;
    final value = item.trim();
    if (value.isEmpty || out.contains(value)) continue;
    out.add(value);
  }
  return List<String>.unmodifiable(out);
}

/// Tautan chat `wa.me` tanpa query/teks otomatis; selain format ini ditolak.
Uri? waMeUri(String? raw) {
  final value = raw?.trim();
  if (value == null || value.isEmpty) return null;
  if (!RegExp(r'^https://wa\.me/\+?\d{6,15}$').hasMatch(value)) return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'wa.me' ||
      uri.query.isNotEmpty ||
      uri.fragment.isNotEmpty) {
    return null;
  }
  return uri;
}

/// Kontak resmi kantor travel (`escalation.travel_contact`) — berbeda dari
/// kontak muthawwif pembimbing. Dipakai hanya bila kontak muthawwif tidak
/// tersedia.
class AssistantTravelContact {
  const AssistantTravelContact({
    this.name,
    this.whatsapp,
    this.whatsappUrl,
    this.phone,
    this.email,
  });

  final String? name;
  final String? whatsapp;
  final String? whatsappUrl;
  final String? phone;
  final String? email;

  Uri? get whatsappUri => waMeUri(whatsappUrl);

  factory AssistantTravelContact.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const AssistantTravelContact();
    return AssistantTravelContact(
      name: _text(json['name']),
      whatsapp: _text(json['whatsapp']),
      whatsappUrl: _text(json['whatsapp_url']),
      phone: _text(json['phone']),
      email: _text(json['email']),
    );
  }
}

/// Hasil parse `escalation` (boolean lama, null, atau objek kontak).
class AssistantEscalationInfo {
  const AssistantEscalationInfo({
    this.requested = false,
    this.available = false,
    this.reason,
    this.muthawwifName,
    this.muthawwifPhone,
    this.whatsappUrl,
    this.groupWhatsappUrl,
    this.travelContact,
  });

  final bool requested;

  /// True bila kontak WhatsApp muthawwif tersedia (`escalation.available`).
  final bool available;

  /// Alasan dari objek escalation: `no_muthawwif`, `no_contact`, atau
  /// `muthawwif_contact`.
  final String? reason;
  final String? muthawwifName;
  final String? muthawwifPhone;
  final String? whatsappUrl;
  final String? groupWhatsappUrl;
  final AssistantTravelContact? travelContact;

  Uri? get whatsappUri => available ? waMeUri(whatsappUrl) : null;
  Uri? get travelWhatsappUri => travelContact?.whatsappUri;

  bool get hasMuthawwifWhatsApp => available && whatsappUri != null;
  bool get hasTravelWhatsApp => travelWhatsappUri != null;

  factory AssistantEscalationInfo.fromRaw(Object? raw) {
    if (raw == true) {
      // Kontrak lama: boolean true berarti eskalasi diminta, kontak diambil
      // dari GET /me/muthawwif/contact saat tombol ditekan.
      return const AssistantEscalationInfo(requested: true, available: true);
    }
    if (raw is! Map) return const AssistantEscalationInfo();

    const contactKeys = <String>{
      'available',
      'reason',
      'muthawwif',
      'whatsapp',
      'group_whatsapp_url',
      'travel_contact',
    };
    if (!contactKeys.any(raw.containsKey)) return const AssistantEscalationInfo();

    final muthawwif = (raw['muthawwif'] as Map?)?.cast<String, dynamic>();
    final whatsapp = (raw['whatsapp'] as Map?)?.cast<String, dynamic>();
    final travel = (raw['travel_contact'] as Map?)?.cast<String, dynamic>();

    final available = raw.containsKey('available')
        ? raw['available'] == true
        : true;

    return AssistantEscalationInfo(
      requested: true,
      available: available,
      reason: _text(raw['reason']),
      muthawwifName: _text(muthawwif?['name'] ?? raw['muthawwif_name']),
      muthawwifPhone: _text(whatsapp?['number'] ?? muthawwif?['phone']),
      whatsappUrl: _text(whatsapp?['url'] ?? raw['whatsapp_url']),
      groupWhatsappUrl: _text(raw['group_whatsapp_url']),
      travelContact:
          travel == null ? null : AssistantTravelContact.fromJson(travel),
    );
  }
}

/// Jenis kontak manusia untuk CTA WhatsApp. `travel` (kantor travel) tidak
/// boleh dilabeli sebagai muthawwif.
enum AssistantContactKind { none, muthawwif, travel }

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
  final String? type; // mis. "package", "faq", "manasik", "my_departure"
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
    this.escalationInfo = const AssistantEscalationInfo(),
    this.redacted = const [],
    this.reason,
    this.statusRecognized = true,
    this.conversationId,
  });

  final AssistantStatus status;
  final String? answer;
  final String? message;
  final List<AssistantSource> sources;

  /// True bila respons meminta eskalasi (boolean lama atau objek kontak).
  final bool escalation;
  final AssistantEscalationInfo escalationInfo;

  /// Kategori data pribadi yang disamarkan backend (`List<String>`).
  final List<String> redacted;
  final String? reason;

  /// False bila `status` dari backend tidak dikenal kontrak. Nilainya tetap
  /// ditampilkan sebagai [AssistantStatus.unavailable], tetapi bukan alasan
  /// sah untuk menawarkan eskalasi WhatsApp.
  final bool statusRecognized;

  /// ID sesi chat dari server; disimpan klien dan dikirim ulang pada pesan
  /// lanjutan. Null bila respons tidak menyertakannya.
  final String? conversationId;

  /// Indikator UI "data disamarkan" diturunkan dari daftar kategori, bukan
  /// boolean.
  bool get wasRedacted => redacted.isNotEmpty;

  /// True hanya bila backend benar-benar memberi jawaban dalam cakupan.
  bool get hasAnswer =>
      status == AssistantStatus.answered && (answer?.trim().isNotEmpty ?? false);

  /// Status `escalated`: pertanyaan diteruskan ke muthawwif manusia / kantor
  /// travel.
  bool get isEscalated => status == AssistantStatus.escalated;

  /// Status `refused`: asisten menolak menjawab (mis. kebijakan/keamanan).
  bool get isRefused => status == AssistantStatus.refused;

  /// Teks yang ditampilkan satu bubble: `answer` untuk `answered`, selain itu
  /// `message` (fallback ke `answer`). `escalated` dengan `answer == message`
  /// tetap satu teks, tidak diduplikasi.
  String? get primaryText {
    final a = answer?.trim();
    final m = message?.trim();
    final hasA = a != null && a.isNotEmpty;
    final hasM = m != null && m.isNotEmpty;
    if (status == AssistantStatus.answered) {
      return hasA ? a : (hasM ? m : null);
    }
    return hasM ? m : (hasA ? a : null);
  }

  /// Alasan eskalasi efektif: alasan objek `escalation` lalu `reason` level
  /// atas (`muthawwif_contact`, `no_muthawwif`, `no_contact`).
  String? get escalationReason {
    final r = escalationInfo.reason?.trim();
    if (r != null && r.isNotEmpty) return r;
    final top = reason?.trim();
    return (top == null || top.isEmpty) ? null : top;
  }

  bool get _requested => escalation || escalationInfo.requested;

  /// Kontak manusia yang tersedia: muthawwif (bila `available`) atau kantor
  /// travel (`travel_contact`) saat muthawwif tidak tersedia.
  bool get _contactAvailable {
    if (!_requested) return false;
    if (escalationInfo.requested) {
      return escalationInfo.available ||
          escalationInfo.travelWhatsappUri != null;
    }
    // Bentuk boolean lama (`escalation: true`) — kontak diambil lewat
    // GET /me/muthawwif/contact saat tombol ditekan.
    return escalation;
  }

  AssistantContactKind get contactKind {
    if (!_requested) return AssistantContactKind.none;
    if (escalationInfo.requested) {
      if (escalationInfo.available) return AssistantContactKind.muthawwif;
      if (escalationInfo.travelWhatsappUri != null) {
        return AssistantContactKind.travel;
      }
      return AssistantContactKind.none;
    }
    return escalation ? AssistantContactKind.muthawwif : AssistantContactKind.none;
  }

  Uri? get muthawwifWhatsappUri => escalationInfo.whatsappUri;
  Uri? get travelWhatsappUri => escalationInfo.travelWhatsappUri;

  /// Boleh menawarkan eskalasi WhatsApp? Hanya untuk status yang memang perlu
  /// manusia (`escalated`/`unknown`/`out_of_scope`/`unavailable`), ada
  /// permintaan eskalasi dari kontrak, dan kontak manusia tersedia.
  /// `answered` dan `refused` tidak pernah membuka WhatsApp; error HTTP juga
  /// tidak (keputusan berasal dari status semantik payload, bukan kode HTTP).
  bool get canEscalate =>
      statusRecognized &&
      _requested &&
      _contactAvailable &&
      (status == AssistantStatus.escalated ||
          status == AssistantStatus.unknown ||
          status == AssistantStatus.outOfScope ||
          status == AssistantStatus.unavailable);

  factory AssistantReply.fromJson(Map<String, dynamic> json) {
    final rawStatus = _text(json['status']);
    final answer = _text(json['answer'])?.trim();
    final info = AssistantEscalationInfo.fromRaw(json['escalation']);
    final cid = _text(json['conversation_id'])?.trim();
    return AssistantReply(
      status: assistantStatusFrom(rawStatus),
      answer: (answer == null || answer.isEmpty) ? null : answer,
      message: _text(json['message']),
      sources: AssistantSource.listFrom(json['sources']),
      escalation: info.requested,
      escalationInfo: info,
      redacted: _redactedList(json['redacted']),
      reason: _text(json['reason']),
      statusRecognized: assistantStatusIsKnown(rawStatus),
      conversationId: (cid == null || cid.isEmpty) ? null : cid,
    );
  }

  static const unavailableFallback = AssistantReply(
    status: AssistantStatus.unavailable,
    message: 'Layanan AI sedang tidak tersedia. Coba lagi beberapa saat.',
  );
}

/// Ringkasan sesi chat untuk `GET /assistant/conversations`.
class AssistantConversationSummary {
  const AssistantConversationSummary({
    required this.id,
    required this.title,
    required this.messagesCount,
    this.lastMessageAt,
    this.createdAt,
  });

  final String id;
  final String title;
  final int messagesCount;
  final DateTime? lastMessageAt;
  final DateTime? createdAt;

  factory AssistantConversationSummary.fromJson(Map<String, dynamic> json) {
    return AssistantConversationSummary(
      id: _text(json['id']) ?? '',
      title: _text(json['title'])?.trim() ?? '',
      messagesCount: _int(json['messages_count']) ?? 0,
      lastMessageAt: _date(json['last_message_at']),
      createdAt: _date(json['created_at']),
    );
  }
}

class AssistantConversationPage {
  const AssistantConversationPage({
    required this.items,
    required this.currentPage,
    required this.lastPage,
    required this.perPage,
    required this.total,
  });

  final List<AssistantConversationSummary> items;
  final int currentPage;
  final int lastPage;
  final int perPage;
  final int total;

  bool get hasMore => currentPage < lastPage;

  factory AssistantConversationPage.fromJson(Map<String, dynamic> json) {
    final data = json['data'];
    final meta = (json['meta'] as Map?)?.cast<String, dynamic>() ?? const {};
    final items = <AssistantConversationSummary>[];
    if (data is List) {
      for (final item in data) {
        if (item is Map) {
          final parsed =
              AssistantConversationSummary.fromJson(item.cast<String, dynamic>());
          if (parsed.id.isNotEmpty) items.add(parsed);
        }
      }
    }
    final current = _int(meta['current_page']) ?? 1;
    final last = _int(meta['last_page']) ?? current;
    return AssistantConversationPage(
      items: items,
      currentPage: current,
      lastPage: last < current ? current : last,
      perPage: _int(meta['per_page']) ?? 20,
      total: _int(meta['total']) ?? items.length,
    );
  }
}

/// Satu pesan pada `GET /assistant/conversations/{id}`.
class AssistantHistoryMessage {
  const AssistantHistoryMessage({
    required this.role,
    required this.content,
    this.id,
    this.status,
    this.sources = const [],
    this.createdAt,
  });

  final int? id;
  final String role; // "user" | "assistant"
  final String content;
  final String? status;
  final List<AssistantSource> sources;
  final DateTime? createdAt;

  bool get isUser => role.trim().toLowerCase() == 'user';

  /// Status semantik pesan asisten (untuk label/warna saat sesi dibuka ulang).
  AssistantStatus? get tone {
    final raw = status;
    if (raw == null || !assistantStatusIsKnown(raw)) return null;
    return assistantStatusFrom(raw);
  }

  factory AssistantHistoryMessage.fromJson(Map<String, dynamic> json) {
    return AssistantHistoryMessage(
      id: _int(json['id']),
      role: _text(json['role'])?.trim().toLowerCase() ?? 'assistant',
      content: _text(json['content']) ?? '',
      status: _text(json['status']),
      sources: AssistantSource.listFrom(json['sources']),
      createdAt: _date(json['created_at']),
    );
  }
}

class AssistantConversationDetail {
  const AssistantConversationDetail({
    required this.id,
    required this.title,
    this.lastMessageAt,
    this.messages = const [],
  });

  final String id;
  final String title;
  final DateTime? lastMessageAt;
  final List<AssistantHistoryMessage> messages;

  factory AssistantConversationDetail.fromJson(Map<String, dynamic> json) {
    final rawMessages = json['messages'];
    final messages = <AssistantHistoryMessage>[];
    if (rawMessages is List) {
      for (final item in rawMessages) {
        if (item is Map) {
          messages.add(AssistantHistoryMessage.fromJson(
            item.cast<String, dynamic>(),
          ));
        }
      }
    }
    return AssistantConversationDetail(
      id: _text(json['id']) ?? '',
      title: _text(json['title'])?.trim() ?? '',
      lastMessageAt: _date(json['last_message_at']),
      messages: List<AssistantHistoryMessage>.unmodifiable(messages),
    );
  }
}
