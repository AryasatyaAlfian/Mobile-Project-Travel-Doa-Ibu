# Sprint 4 — Catatan Implementasi UI AI Assistant (S1–S7)

Dokumen ini mencatat bagaimana tujuh frame Figma (`references/S1..S7`) dipetakan ke
widget, token yang dipakai, dan adaptasi shell yang disetujui PM. Referensi teks
(SVG path) tidak menyimpan nama font, jadi seluruh nilai tipografi di sini adalah
hasil pengukuran geometri + pembandingan visual terhadap PNG 804×1748.

## 1. Adaptasi shell (panel mengambang → layar penuh)

| Referensi Figma | Aplikasi |
| --- | --- |
| Panel 370×608 pada (16,70) dengan scrim 45% di atas beranda | Route penuh `AssistantPanel` (Scaffold) — tidak ada scrim, tidak ada bottom sheet |
| Sudut panel radius 26 | Tidak dipakai (layar penuh) |
| Header 74 px di dalam panel | Header 74 px + `SafeArea` atas, warna `#ECC485` menutupi status bar |
| Tombol minimize (chevron) + close (X) 34 px | Dua tombol 34 px: kembali (chevron) dan tutup (X); keduanya menutup route karena panel tidak lagi mengambang |
| Mascot 92×78 di dalam panel | Dipindah ke beranda sebagai launcher interaktif (lihat §4) |

Hierarki, warna, radius, jarak, dan komponen internal dipertahankan; hanya shell
luarnya yang berubah.

## 2. Token (`lib/ui/assistant/assistant_tokens.dart`)

| Token | Nilai | Pemakaian |
| --- | --- | --- |
| `bg` | `#FFF8EC` | Latar composer & area luar |
| `gold` | `#ECC485` | Header, bubble pengguna, tombol kirim, border chip/CTA |
| `surface` | `#FFFFFF` | Bubble asisten, kartu paket, input |
| `ink` | `#121413` | Teks utama & ikon |
| `border` | `#E7E7E7` | Border bubble/input/tanggal |
| `secondary` | `#A7A39B` | Placeholder & label typing |
| `dateText` | `#6F7170` | “Hari ini”, label saran |
| `online` | `#2E9E50` | Titik online 7 px |
| `sparkle` | `#8A6A3A` | Ikon sparkle, check, titik typing |
| `checkCircle` | `#FBEBD0` | Lingkaran check 14 px |

Geometri: bubble radius 18 dengan sudut “ekor” 6 (kiri-atas untuk asisten,
kanan-atas untuk pengguna), lebar maksimum 284, padding 14×12, avatar pesan 26,
avatar header 44 (gambar 40), input 46 (radius 23), tombol kirim 46, chip 32–50
(radius 16), baris checklist 19.

## 3. Pemetaan state

- **S1 — panel awal.** Header (avatar 44, judul 16/700, titik online + “Online”),
  chip tanggal “Hari ini”, bubble sapaan dengan avatar 26, label
  “Pertanyaan yang sering ditanyakan”, lalu lima chip saran vertikal (ikon
  sparkle, border emas 1.2, radius 16). Composer pill + tombol kirim emas.
- **S2 — typing.** Baris avatar + pill putih 36 px berisi tiga titik 8 px
  (`#8A6A3A`, opacity 1 / .65 / .35) + label “Asisten AI sedang mengetik…” di
  sampingnya. Animasi denyut hanya berjalan saat aplikasi foreground; tanpa
  sinyal foreground (mis. widget test) tampil statis persis seperti SVG.
- **S3 — jawaban dokumen.** Bubble pengguna emas rata kanan; jawaban asisten
  putih; baris yang diawali `- ` dirender sebagai checklist 14 px + teks, bukan
  teks mentah.
- **S4 — daftar paket + aksi.** Sembilan baris checklist di dalam satu bubble dan
  CTA emas penuh (`Lihat Paket Umrah`, tinggi 34, radius 17) di dalam bubble yang
  sama, sesuai frame. Kartu katalog resmi (bila `sources` memuat
  `package-<id>`) tetap ditampilkan di bawahnya.
- **S5 — durasi.** Penekanan `**teks**` menjadi bold (angka durasi), lalu CTA emas
  di dalam bubble.
- **S6 / S7 — pemandu & manasik.** Jawaban teks dengan awalan tebal; S7
  menebalkan frekuensi manasik.
- **Follow-up.** Baris horizontal 40 px di atas input berisi saran awal yang belum
  ditanyakan. Chip berikutnya boleh terpotong sebagai affordance scroll, sesuai
  Lampiran D PRD.

## 4. Mascot launcher (beranda)

- Aset asli `mascot_floating_reference.png` (957×808, alpha penuh sampai tepi)
  dipakai apa adanya sebagai `assets/images/mascot_launcher.png`, dipasang pada
  frame 92×78 (rasio 1.184 sama dengan aset).
- Menggantikan FAB “Tanya Asisten” di `HomepageJemaah`; posisi kanan-bawah dengan
  jarak 96 px dari bawah sehingga tidak menutup bottom navigation.
- Animasi mengambang 4 px, periode 3.6 s, `easeInOut`; berhenti saat aplikasi
  tidak foreground (`WidgetsBindingObserver`) dan saat reduce-motion aktif.
- Semantik tombol `Buka Asisten AI`, area sentuh 92×78.

## 5. Overlay dekoratif

Tidak ada lagi elemen dekoratif (maskot/`Positioned`) di dalam layar chat. Seluruh
isi chat berada dalam satu `ListView`; composer, CTA, dan bubble tidak pernah
tertutup lapisan lain. Regression test `assistant_ui_spec_test.dart` memastikan
tidak ada `Image` bermaskot di dalam panel.

## 6. Keyboard

`Scaffold(resizeToAvoidBottomInset: false)` + padding `viewInsets.bottom` manual.
Composer memakai `viewPadding` hanya saat keyboard tertutup, sehingga tidak ada
celah ganda di atas keyboard. `didChangeMetrics` menggulir ke pesan terakhir saat
keyboard muncul/hilang.

## 7. Bukti

- `flutter analyze` → no issues.
- `flutter test` → seluruh suite lulus (lihat laporan).
- Render 804×1748 tiap state di `docs/sprint4/qa-renders/` dihasilkan dari widget
  tree yang sama dengan aplikasi (bukan mockup):
  `flutter test test/qa_render_test.dart --dart-define=QA_EMIT=true --dart-define=QA_FONT_DIR=<dir font Poppins>`.
- `device_home_mascot_launcher.png` adalah tangkapan perangkat nyata (804×1748)
  beranda dengan launcher maskot.
- Batasan: tangkapan layar perangkat untuk state chat tidak dapat diulang pada
  sesi ini karena perangkat QA dipakai bersamaan oleh proses lain (fokus aplikasi
  berpindah dan `screencap` mengembalikan frame aplikasi lain); bukti visual chat
  karena itu memakai render widget di atas.
