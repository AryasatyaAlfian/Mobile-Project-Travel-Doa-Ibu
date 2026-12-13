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

  static final RegExp _waMe = RegExp(r'^https://wa\.me/\+?\d{6,15}(\?[A-Za-z0-9=&%._~-]*)?$');

  /// URI valid untuk membuka chat — tanpa teks otomatis dan tanpa auto-send.
  Uri? get whatsappUri {
    final raw = whatsappUrl?.trim();
    if (!available || raw == null || raw.isEmpty) return null;
    if (!_waMe.hasMatch(raw)) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host != 'wa.me') return null;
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
    return MuthawwifContactInfo(
      available: json['available'] == true,
      reason: json['reason'] as String?,
      muthawwifName: (mw?['name'] ?? json['muthawwif_name']) as String?,
      muthawwifPhone: (wa?['number'] ?? mw?['phone']) as String?,
      whatsappUrl: (wa?['url'] ?? json['whatsapp_url']) as String?,
      groupWhatsappUrl: json['group_whatsapp_url'] as String?,
      message: json['message'] as String?,
    );
  }
}
