import 'package:mobile_project_doa_ibu/models/muthawwif_models.dart';

/// Fixture test — bukan data produksi dan tidak boleh dipakai di `lib/`.
/// Preset demo dihapus dari aplikasi (F-01); test yang butuh grup utuh
/// membangunnya secara eksplisit di sini.
MuthawwifGroupInfo sampleMuthawwifGroup({
  String? muthawwifName = 'Ust. Ahmad Fadli, Lc.',
  String? muthawwifPhone = '+62 812 3456 7890',
}) {
  return MuthawwifGroupInfo(
    id: 1,
    name: 'Rombongan Umrah Reguler Januari 2027',
    code: 'AGR-12',
    departureDate: '12 Januari 2027',
    returnDate: '20 Januari 2027',
    durationDays: 9,
    airline: 'Garuda Indonesia (GA-980)',
    hotelMakkah: 'Anjum Hotel Makkah',
    hotelMadinah: 'Dar Al Iman Madinah',
    muthawwifName: muthawwifName,
    muthawwifPhone: muthawwifPhone,
    muthawwifWhatsapp: 'https://wa.me/6281234567890',
    membersCount: 24,
    safeCount: 22,
    outOfRadiusCount: 2,
    sosActiveCount: 0,
  );
}
