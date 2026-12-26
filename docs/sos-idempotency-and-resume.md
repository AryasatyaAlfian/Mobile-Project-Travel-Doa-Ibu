# SOS: idempotensi, resume aman, dan hak akses

Dokumen ini mencatat kebijakan yang dipakai aplikasi mobile PROTEIN untuk alur
SOS jemaah → petugas, plus bukti kontrak backend lokal yang diverifikasi.

## Kontrak backend (lokal, `C:/Users/syahr/protein-web`)

- `POST /api/v1/sos` — role **jemaah** saja; wajib header `Idempotency-Key`.
  - `201` laporan baru dibuat.
  - `200` replay key+payload identik (`replayed: true`).
  - `422` key sama dengan payload berbeda (`idempotency_key_reused`) atau
    validasi lokasi/pesan gagal.
  - `401` token tidak ada/kedaluwarsa; `403` role bukan jemaah.
- `GET /api/v1/sos?status=&page=&per_page=` — server menyaring menurut role:
  admin = semua, muthawwif = jemaah yang **saat ini** ditugaskan,
  jemaah = laporan miliknya. Tidak ada endpoint ini yang mengembalikan daftar
  kosong saat gagal; error tetap error.
- `PATCH /api/v1/sos/{id}/handling` — role **admin/muthawwif**; body
  `{action: acknowledge|resolve, expected_status, note?}`.
  - `200` status berubah.
  - `403` bukan petugas / bukan muthawwif yang ditugaskan.
  - `409 code=sos_status_changed` bila status sudah diubah petugas lain.
  - `422` aksi tidak sah untuk status tersebut.

## Kebijakan resume intent (gap a)

Intent SOS dipersistenkan **sebelum** request dan baru dihapus setelah server
memberi kepastian (`200/201`) atau payload ditolak permanen (`422/403`).
Key + payload disimpan apa adanya, sehingga retry tidak mengambil GPS baru.

Saat aplikasi dibuka:

1. **Tidak pernah mengirim otomatis.** Tidak ada request SOS pada saat startup.
2. Intent berumur **≤ 15 menit** (`SosPendingPolicy.defaultMaxResumeAge`,
   dapat dikonfigurasi) ditampilkan lewat bottom sheet konfirmasi yang memuat
   umur laporan, status lokasi, dan peringatan bahwa laporan tidak dikirim
   otomatis. Hanya tap **"Kirim ulang SOS"** yang memanggil `resumePending`
   dengan `userConfirmed: true`; tanpa flag itu service menolak mengirim.
   - **"Abaikan"** menghapus intent (pengguna menyatakan situasi sudah aman).
   - Sheet ditutup tanpa memilih (mis. tombol back) → intent dibiarkan, tidak
     dikirim; akan ditawarkan lagi pada pembukaan berikutnya selama masih segar.
3. Intent berumur **> 15 menit** dianggap basi: tidak dikirim, intent dihapus,
   dan pengguna diberi tahu. Alasannya: lokasi/pesan darurat lama bisa
   menyesatkan petugas dan memicu false alarm; pengguna bisa menekan SOS lagi
   untuk membuat laporan **baru** dengan lokasi terkini.
4. Menekan tombol SOS saat ada intent segar = konfirmasi eksplisit untuk retry
   dengan key+payload lama (mencegah laporan ganda). Bila intent sudah basi,
   tombol SOS membuat laporan baru (key baru) dan membuang intent lama.

Batas 15 menit dipilih karena satu sesi respons darurat normal berada di bawah
belasan menit; setelah itu konteks lapangan biasanya sudah berubah. Nilai ini
dipusatkan di `SosPendingPolicy` agar mudah diubah.

### GPS dan offline

- Fix perangkat (`LocationTrackingService.lastPosition`) dipakai lebih dulu,
  lengkap dengan `accuracy_m`.
- Bila fix perangkat tidak ada, SOS memakai `last_location` tracker **beserta
  `recorded_at` aslinya**, sehingga server dapat menandai lokasi usang
  (`is_stale`) alih-alih menganggapnya fix baru.
- Bila tidak ada koordinat sama sekali, payload mengirim
  `location_unavailable_reason` (mis. `gps_disabled`) dan UI menyatakan lokasi
  tidak tersedia.
- Saat offline/timeout, payload dibekukan di perangkat dan dikirim ulang persis
  sama (termasuk waktu fix dan akurasi), bukan mengambil GPS baru.

## Status dan tampilan (gap c)

| status server | label UI | arti |
| --- | --- | --- |
| `received` | Diterima server | tersimpan, **belum** ditanggapi petugas |
| `acknowledged` | Ditanggapi petugas | petugas sudah mengambil alih |
| `resolved` | Selesai | petugas menyatakan selesai |

Daftar petugas memakai ikon/warna berbeda untuk ketiganya (amber, biru, hijau).
Banner jemaah juga jujur: `MENGIRIM SOS...` → `SOS TERKIRIM` hanya setelah
server membalas 2xx, dan `BELUM TERKIRIM` + ajakan mencoba lagi saat offline/5xx.

## Pagination dan filter (gap d)

- Filter status (`Semua/Diterima/Ditanggapi/Selesai`) selalu mereset ke halaman 1
  dan mengganti daftar, tidak mencampur hasil filter lama.
- Halaman berikutnya yang gagal **tidak** menghapus halaman 1; error tampil di
  footer dan tombol "Muat lebih banyak" mencoba halaman yang sama lagi.
- Item dengan `id` yang sama dari halaman berikutnya tidak diduplikasi.
- 401/403 pada daftar menampilkan pesan akses, bukan "Belum ada laporan".

## Bukti uji

- Unit/widget: `test/sos_intent_test.dart`, `test/sos_handling_test.dart`,
  `test/sos_list_pagination_test.dart`, `test/maps_page_test.dart`.
- E2E lokal (LUCIFER, `127.0.0.1:8000`, persona seeder):
  - Zara (jemaah) `POST /sos` → `201`; replay identik → `200 replayed=true`;
    key sama + payload beda → `422 idempotency_key_reused`.
  - Tanpa token `GET /sos` → `401`; Felix (muthawwif) `POST /sos` → `403`.
  - Zara `PATCH handling` → `403`; Felix menangani laporan Nadia → `403`.
  - Felix `acknowledge` laporan Zara → `200 acknowledged`; ulang dengan
    `expected_status=received` → `409 sos_status_changed`; `resolve` → `200 resolved`.
  - Daftar: Zara hanya laporan sendiri, Nadia tidak melihat laporan Zara,
    Felix melihat laporan jemaah binaannya, Raina (admin) melihat semua.

## Risiko / batasan

- Aplikasi belum mem-poll status `acknowledged/resolved` untuk layar jemaah;
  status tersebut baru terlihat di layar petugas. Banner jemaah membedakan
  "sedang mengirim / terkirim / belum terkirim", bukan status penanganan.
- `403` pada `POST /sos` menghapus intent karena role akun tidak akan berubah
  dengan retry key yang sama. `401` menyimpan intent agar bisa dikirim ulang
  setelah login.
- Kebijakan 15 menit adalah keputusan produk berbasis keamanan; ubah lewat
  `SosPendingPolicy` bila operasi menghendaki batas lain.
