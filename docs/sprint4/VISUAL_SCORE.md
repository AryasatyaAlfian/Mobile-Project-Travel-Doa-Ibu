# VISUAL_SCORE — Sprint 4 Asisten AI S1–S7 (perangkat nyata)

Status: **di bawah target ≥90%** (angka nyata di bawah, bukan klaim).
Kandidat diukur: worktree `feat/s4-visual-proof` (basis `86da06d`) + perubahan
iterasi 1–2 di dokumen ini.

## Metode

1. **APK QA (mock API, bukan backend produksi).**
   `flutter build apk --debug -t tool/qa_main.dart --dart-define=QA_SCREEN=cycle`
   di LUCIFER `C:/Users/syahr/protein-s4-vis` (toolchain hanya lewat
   `ssh lucifer-tunnel`). `tool/qa_main.dart` memakai `MockClient` (fixture
   `reference_spec.json`); `QA_SCREEN=cycle` memaksa urutan state S1→S7 (+S7K
   keyboard) pada `AssistantPanel` yang sama dengan aplikasi dan mencetak
   `QA_READY:<state>` ke logcat.
2. **Perangkat.** `adb -s 192.168.110.143:5555`; `wm size 804x1748` (override;
   physical 1600x2560) + density 320 (physical, tanpa override) → logical
   402×874, dpr 2, sehingga `screencap` menghasilkan 804×1748 px.
3. **Tangkapan layar.** Untuk setiap `QA_READY:<state>`: `screencap -p
   /sdcard/qa_<state>.png` lalu `adb pull` (dilewati ±0.6 dtk setelah log agar
   frame stabil). Hasil final: `docs/sprint4/device/S1.png` … `S7.png`, plus
   `S7K.png` (state keyboard; tidak ada frame referensi untuk S7K). Riwayat
   iterasi: `docs/sprint4/device/history/iter0/` dan `history/iter1/`.
4. **Referensi.** `PROTEIN_SPRINT4_FIGMA_REFERENCE_PACKAGE/references/S*_2x.png`
   (804×1748), pasangan S1..S7.
5. **Skor (full-frame 804×1748).** `scikit-image 0.26.0`
   `structural_similarity(dev, ref, channel_axis=2, data_range=255)` → **SSIM %**
   (metrik utama). Pendamping (fallback yang diwajibkan bila scikit-image tidak
   ada, tetap dihitung): `1 − RMSE/255` (%) dan **% piksel dengan
   max(|ΔR|,|ΔG|,|ΔB|) < 40**; `MAE` (0–255) sebagai informasi.
6. **Bukti angka.** Skrip pembanding membaca PNG di
   `docs/sprint4/device/` dan `references/` di atas; semua angka di tabel dapat
   direproduksi dari file yang dikomit.

## Tabel skor per state (SSIM %, target ≥90)

| State | iter0 — kandidat awal | iter1 — warna latar | iter2 — final (CTA + inset) | 1−RMSE/255 % (final) | Piksel ΔRGB<40 % (final) | RMSE (final) | MAE (final) |
|---|---:|---:|---:|---:|---:|---:|---:|
| S1 | 60.90 | 61.29 | **62.37** | 63.69 | 52.46 | 92.58 | 58.2 |
| S2 | 73.25 | 73.62 | **73.70** | 65.73 | 52.25 | 87.40 | 53.5 |
| S3 | 66.90 | 67.29 | **67.41** | 63.81 | 50.22 | 92.28 | 58.4 |
| S4 | 61.02 | 63.44 | **63.10** | 63.10 | 46.90 | 94.09 | 60.6 |
| S5 | 65.45 | 67.39 | **67.09** | 63.58 | 45.37 | 92.87 | 60.7 |
| S6 | 68.37 | 68.73 | **68.79** | 64.14 | 49.24 | 91.44 | 58.0 |
| S7 | 66.39 | 66.76 | **66.88** | 63.57 | 48.62 | 92.89 | 59.3 |
| **Rata-rata** | **65.90** | **66.73** | **67.05** | **63.77** | **48.72** | — | — |

Semua state **< 90%**. Tidak ada state yang mencapai target.

### Riwayat lengkap metrik pendamping

| Iterasi | S1 RMSE / 1−RMSE / <40 | S2 | S3 | S4 | S5 | S6 | S7 |
|---|---|---|---|---|---|---|---|
| iter0 | 96.31 / 62.23 / 51.92 | 90.76 / 64.41 / 51.95 | 95.22 / 62.66 / 49.92 | 97.40 / 61.80 / 46.28 | 96.22 / 62.27 / 44.91 | 94.47 / 62.95 / 48.96 | 95.91 / 62.39 / 48.34 |
| iter1 | 93.01 / 63.53 / 52.20 | 87.47 / 65.70 / 52.28 | 92.35 / 63.78 / 50.24 | 93.42 / 63.36 / 49.02 | 92.38 / 63.77 / 47.48 | 91.51 / 64.11 / 49.28 | 92.99 / 63.53 / 48.65 |
| iter2 | 92.58 / 63.69 / 52.46 | 87.40 / 65.73 / 52.25 | 92.28 / 63.81 / 50.22 | 94.09 / 63.10 / 46.90 | 92.87 / 63.58 / 45.37 | 91.44 / 64.14 / 49.24 | 92.89 / 63.57 / 48.62 |

## Perubahan tiap iterasi (maksimal 2 siklus perbaikan)

- **iter0** — kandidat awal yang difoto (latar body putih, kartu katalog paket
  ekstra di S4/S5 dari fixture, padding konten 16 dp).
- **iter1 — warna.** `lib/ui/assistant/assistant_panel.dart`: latar body dan baris
  follow-up diubah dari `AssistantTokens.surface` (`#FFFFFF`) menjadi
  `AssistantTokens.bg` (`#FFF8EC`), sesuai latar panel referensi (bubble tetap
  putih). S1/S2/S3/S5/S6/S7 naik +0.4–2.4 poin; S4 +2.4.
- **iter2 — CTA + inset.** 
  - `tool/qa_main.dart`: fixture S4/S5 kembali menyertakan
    `sources: package-13` agar CTA emas "Lihat Paket Umrah" muncul di dalam
    bubble, sementara katalog `/packages` fixture dikosongkan sehingga kartu
    paket tambahan (tidak ada di referensi) tidak dirender.
  - `assistant_panel.dart`: inset konten diselaraskan dengan geometri panel
    referensi (370 dp di dalam 402 dp): header padding 16/12 → 32/28 dp,
    ListView 16 → 24 dp, follow-up 16 → 24 dp, composer 16 → 32 dp (lebar input
    menjadi 284 dp seperti referensi). S1 +1.08, S2 +0.08, S3 +0.12, S6 +0.06,
    S7 +0.12; S4/S5 sedikit turun (−0.34/−0.30) karena CTA yang kini ada berada
    pada koordinat vertikal yang berbeda dari referensi.

Setelah iterasi ke-2 (batas maksimal) skor tetap jauh di bawah 90%, jadi
perbaikan dihentikan dan angka nyata dilaporkan.

## Diagnostik tambahan (bukan pengganti skor utama)

SSIM pada **wilayah panel referensi saja** (crop x=32..772, y=140..1356,
koordinat sama tanpa pergeseran), iter2: S1 67.57 · S2 86.48 · S3 76.64 ·
S4 69.95 · S5 76.19 · S6 78.84 · S7 75.84. Bahkan dengan crop ini belum ada
state yang ≥90%.

## Penyebab skor < 90% (terukur, bukan asumsi)

1. **Shell berbeda karena keputusan PRD.** Referensi memakai panel mengambang
   370×608 dp di (16, 70) di atas beranda ber-scrim 45%; implementasi wajib
   full-screen (`MESSAGE_FOR_HERMES.txt`: "Pertahankan chat full-screen sesuai
   keputusan terakhir"; `docs/sprint4/assistant-ui-s1-s7.md`). Area di luar
   panel referensi — status bar/scrim atas 140 px, margin kiri-kanan 32 px,
   dan area bawah y>1356 px berisi beranda + bottom nav (total ±36% frame) —
   secara struktural berbeda dengan layar penuh sehingga mustahil SSIM ≥90%
   tanpa membatalkan keputusan full-screen.
2. **Offset vertikal 40 dp.** Header full-screen menutupi status bar sehingga
   berakhir di y=208 px, sedangkan kepala panel referensi berakhir di y=288 px
   (panel mulai y=140 px). Semua konten bergeser ±80 px lebih tinggi dari
   referensi (terukur: chip tanggal referensi mulai y=319 px vs perangkat
   y=236 px).
3. **Konten yang tidak ada di implementasi:** timestamp per pesan (`17.30` /
   `17.31`) di bawah bubble referensi tidak dirender; jam/baterai status bar
   perangkat (2:xx / 30%) berbeda dari mock `17.30`; S4 referensi ter-scroll
   sehingga pill "Hari ini" tidak terlihat, sedangkan di perangkat tetap tampil.
4. **Tipografi.** Font referensi tidak diketahui (SVG mengubah teks menjadi
   path, `reference_spec.json: font_family=null`), sehingga lebar glyph dan
   pemotongan baris berbeda tipis (mis. kalimat pembuka S4 satu baris di
   perangkat vs dua baris di referensi; bubble pengguna perangkat lebih lebar).
5. **Composer terpaku di bawah layar penuh** sedangkan di referensi composer
   berada di dalam panel (y≈1240–1335 px), meninggalkan ruang kosong krem besar
   di perangkat — sumber selisih piksel besar di setiap state.

## Verifikasi akhir

- `flutter analyze` (LUCIFER): `No issues found!` (exit 0).
- `flutter test` (LUCIFER): `All tests passed!` — 550 test (exit 0).
- Reset perangkat wajib sudah dijalankan:
  `adb -s 192.168.110.143:5555 shell wm size reset` dan
  `wm density reset`. Verifikasi: `wm size` → `Physical size: 1600x2560`
  (tanpa baris Override), `wm density` → `Physical density: 320` (tanpa
  Override).
