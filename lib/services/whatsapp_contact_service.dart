import '../core/api_client.dart';
import '../models/muthawwif_contact_info.dart';

/// Opener disuntikkan supaya unit test tidak butuh plugin/OS.
typedef ExternalOpener = Future<bool> Function(Uri uri);

class WhatsAppContactService {
  WhatsAppContactService(this._client, {this.opener});

  final ApiClient _client;
  final ExternalOpener? opener;

  /// Kontak untuk pengguna yang sedang login (bukan dari cache lintas akun).
  Future<MuthawwifContactInfo> fetch() async {
    final res = await _client.get('/me/muthawwif/contact');
    final data = (res['data'] as Map?)?.cast<String, dynamic>() ?? res;
    return MuthawwifContactInfo.fromJson(data);
  }

  /// Buka WhatsApp tanpa mengirim pesan otomatis. False bila URI invalid,
  /// kontak tidak tersedia, atau tidak ada aplikasi/browser yang bisa membuka.
  Future<bool> openWhatsApp(MuthawwifContactInfo info) async {
    final uri = info.whatsappUri;
    if (uri == null) return false;
    final open = opener;
    if (open == null) return false;
    try {
      return await open(uri);
    } catch (_) {
      return false;
    }
  }
}
