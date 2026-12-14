/// Kontak muthawwif dari GET /api/v1/me/muthawwif/contact.
///
/// Tidak ada nomor fallback: bila `available` false, UI harus jujur dan tidak
/// mengarang nomor. [whatsappUri] hanya mengembalikan URI `wa.me` yang lolos
/// validasi; grup WhatsApp dipisahkan dari kontak individu.
class MuthawwifContactInfo {
  const MuthawwifContactInfo({
    required this.available,
    this.reason,
    this.muthawwifName,
    this.muthawwifPhone,
    this.whatsappUrl,
    this.groupWhatsappUrl,
    this.message,
  });

  final bool available;
  final String? reason; // no_muthawwif | no_contact | lainnya
  final String? muthawwifName;
  final String? muthawwifPhone;
  final String? whatsappUrl;
  final String? groupWhatsappUrl;
  final String? message;

  /// Hanya tautan chat individu tanpa query: `wa.me` dengan nomor 6–15 digit.
  /// Query seperti `?text=` ditolak supaya aplikasi tidak pernah membuka chat
  /// dengan pesan yang sudah terisi (apalagi terkirim) atas nama pengguna.
  static final RegExp _waMe = RegExp(r'^https://wa\.me/\+?\d{6,15}$');

  /// URI valid untuk membuka chat — tanpa teks otomatis dan tanpa auto-send.
  Uri? get whatsappUri {
    final raw = whatsappUrl?.trim();
    if (!available || raw == null || raw.isEmpty) return null;
    if (!_waMe.hasMatch(raw)) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host != 'wa.me') return null;
    if (uri.query.isNotEmpty || uri.fragment.isNotEmpty) return null;
    return uri;
  }

  bool get hasUsableWhatsApp => whatsappUri != null;

  /// Alasan yang aman ditampilkan, tanpa membocorkan detail internal.
  String get unavailableLabel {
    switch ((reason ?? '').trim()) {
      case 'no_muthawwif':
        return 'Belum ada muthawwif yang ditugaskan untuk grup Anda.';
      case 'no_contact':
        return 'Muthawwif belum mencantumkan kontak WhatsApp.';
      default:
        return message?.trim().isNotEmpty == true
            ? message!.trim()
            : 'Kontak muthawwif belum tersedia.';
    }
  }

  factory MuthawwifContactInfo.fromJson(Map<String, dynamic> json) {
    final mw = (json['muthawwif'] as Map?)?.cast<String, dynamic>();
    final wa = (json['whatsapp'] as Map?)?.cast<String, dynamic>();
    String? text(Object? value) {
      if (value == null) return null;
      return value is String ? value : value.toString();
    }

    return MuthawwifContactInfo(
      available: json['available'] == true,
      reason: text(json['reason']),
      muthawwifName: text(mw?['name'] ?? json['muthawwif_name']),
      muthawwifPhone: text(wa?['number'] ?? mw?['phone']),
      whatsappUrl: text(wa?['url'] ?? json['whatsapp_url']),
      groupWhatsappUrl: text(json['group_whatsapp_url']),
      message: text(json['message']),
    );
  }
}
