# VISUAL REVIEW — Sprint 4 Chat S1–S7 (code-level + screenshot)

Kandidat: `7db1723` · Viewport runtime: 402×874 dp (804×1748 px, density 320)
Referensi: `PROTEIN_SPRINT4_FIGMA_REFERENCE_PACKAGE/references/S1..S7_*_2x.png` (804×1748)
Screenshot implementasi: `~/work/protein-sprint4/evidence/qa/`

## Metode & batas penilaian

1. Referensi dibaca dari PNG 2x yang disediakan (bukan dari MCP Figma) dan dari
   `reference_spec.json` + Lampiran D PRD (warna, geometri, copy).
2. Implementasi dibaca dari source kandidat **dan** dari screenshot APK nyata pada
   viewport 402×874.
3. **Tidak ada skor piksel/SSIM yang diklaim.** Referensi memakai shell panel mengambang
   (x=16, y=70, 370×608, radius 26) di atas beranda + scrim, sedangkan implementasi
   full-screen sesuai keputusan PM. Perbandingan piksel penuh akan menghukum adaptasi
   shell yang justru diperintahkan, sehingga diff dinilai per komponen.
4. Status komponen: **MATCH** (sama dengan referensi), **DEVIATE** (ada tetapi beda),
   **MISSING** (tidak ada).

## Ringkasan eksekutif

| State | Komponen utama | Verdict visual |
|---|---|---|
| S1 | Header emas + avatar aset + 2 tombol; pill "Hari ini"; bubble sapaan + avatar + jam; label; 5 chip emas | **FAIL** — 9 dari 12 komponen DEVIATE/MISSING |
| S2 | Bubble user emas kanan; bubble mengetik 3 titik + label | **FAIL** — bubble user biru; indikator spinner |
| S3 | Bubble jawaban putih + border + avatar + jam | **FAIL** — bubble abu-abu, tanpa avatar/jam |
| S4 | 9 checklist + CTA emas di dalam bubble + follow-up chips | **FAIL** — teks polos, CTA bar terpisah, tanpa follow-up |
| S5 | Jawaban durasi + penekanan angka + CTA | **FAIL** — sama seperti S4 |
| S6 | Jawaban pemandu, lead-in tebal | **FAIL** — teks polos |
| S7 | Jawaban manasik + penekanan + follow-up | **FAIL** — teks polos |

Kegagalan kritis menurut PRD §14 yang terpenuhi: **maskot diganti ikon generik**,
**saran lanjutan hilang**, **state sukses/error menyesatkan (SOS)**. Chat sendiri sudah
full-screen (bukan kegagalan kritis).

---

## Referensi nilai yang dipakai (dari `reference_spec.json` + Lampiran D)

| Token | Nilai referensi | Nilai implementasi (kandidat) | Status |
|---|---|---|---|
| Latar chat | `#FFF8EC` | `Colors.white` (`assistant_panel.dart:208`) | DEVIATE |
| Header | `#ECC485` (y 70–144, tinggi 74) | Putih + `Divider` (`:209-220`) | DEVIATE |
| Surface bubble asisten | `#FFFFFF`, border `#E7E7E7` | `#F2F5F7`, tanpa border (`:318-330`) | DEVIATE |
| Bubble user | `#ECC485`, teks `#121413`, sudut kanan atas lebih rapat | `#0E75BB`, teks putih, radius 14 seragam (`:318-330`) | DEVIATE |
| Teks utama | `#121413` | `#1F1F1F` | DEVIATE |
| Teks sekunder/placeholder | `#A7A39B` | `Colors.grey.shade600/700` | DEVIATE |
| Label tanggal | `#6F7170`, "Hari ini" | tidak ada | MISSING |
| Titik online | `#2E9E50` | `#34A853` (`:253`) | DEVIATE |
| Sparkles/check | `#8A6A3A` | tidak ada | MISSING |
| Lingkaran check | `#FBEBD0` | tidak ada | MISSING |
| Avatar header | aset 40×40 + ring 44 | `CircleAvatar(radius: 18, child: Icon(Icons.support_agent))` (`:243`) | DEVIATE (kritis) |
| Avatar bubble | 26×26 di x=25 | tidak ada | MISSING |
| Minimize + close | 2 lingkaran Ø34 | hanya 1 `IconButton` close (`:266-272`) | MISSING (1 kontrol) |
| Input | 284×46, radius 23 | `OutlineInputBorder(radius 14)`, lebar bebas (`:493-505`) | DEVIATE |
| Tombol kirim | Ø46 emas, ikon gelap | `IconButton.filled`, ukuran default, warna tema (`:507-512`) | DEVIATE |
| Maskot | `mascot_floating_reference.png` di beranda | `Icons.support_agent` di FAB (`homepage_jemaah.dart:126`) | MISSING (kritis) |

---

## S1 — Panel awal

**Referensi:** header emas dengan avatar aset, judul "Asisten AI Doa Ibu", titik hijau +
"Online", dua tombol lingkaran (chevron bawah & X); pill "Hari ini" di tengah; bubble
sapaan putih 272×81 dengan avatar 26×26 dan jam; label abu "Pertanyaan yang sering
ditanyakan"; lima chip mulai x=60, tinggi 33/50, gap 8, border emas tipis + ikon sparkle;
composer pill putih + tombol kirim lingkaran emas.

**Implementasi:**

| Komponen | Temuan | Bukti |
|---|---|---|
| Shell | Full-screen `Scaffold` + `SafeArea` — sesuai keputusan PM | `assistant_panel.dart:205-215`; screenshot |
| Latar | Putih, bukan krem `#FFF8EC` | screenshot `S1_current_impl_402x874.png` |
| Header | Putih, avatar ikon teal, satu tombol X | screenshot |
| Sapaan | "Assalamualaikum, Zara. Ada yang bisa dibantu?" + paragraf bantuan — **copy berbeda** dari frame ("Assalamu'alaikum, Zara! Saya Asisten AI Doa Ibu. Ada yang bisa saya bantu seputar paket perjalanan Anda?") | `:277-287` |
| Label "Pertanyaan yang sering ditanyakan" | **Tidak ada** di kandidat | grep tidak menemukan string |
| Lima saran | Teks & urutan **persis** frame, dapat dipilih, full-width, wrap 2 baris | `:15-21`; screenshot |
| Gaya chip | Border gelap + teks teal tema, tanpa ikon sparkle | screenshot |
| Tanggal & jam | Tidak ada | — |
| Composer | Ada, placeholder benar; tombol kirim nonaktif saat kosong | screenshot |
| Maskot | Tidak ada (baik di panel maupun launcher) | — |

**Verdict: FAIL.** Konten teks inti (5 saran, judul, placeholder) benar; hampir seluruh
visual, dua kontrol header, dan identitas asisten tidak sesuai.

## S2 — Indikator mengetik

**Referensi:** bubble user rata kanan emas + jam; bubble asisten berisi tiga titik dengan
opacity coklat berbeda dan label "Asisten AI sedang mengetik..."; composer tidak meloncat.

**Implementasi:** bubble user biru `#0E75BB` tanpa jam; indikator = `CircularProgressIndicator`
12×12 + teks di dalam bubble abu `#F2F5F7` (`assistant_panel.dart:411-437`); composer tetap.
Screenshot `S2_current_impl_402x874.png` menangkap state setelah jawaban tiba (indikator
spinner tidak sempat terekam karena latensi `screencap` > durasi 2 detik fixture).

**Verdict: FAIL** (warna/komponen), fungsi *typing → jawaban* benar dan tidak menduplikasi.

## S3 — Jawaban teks

**Referensi:** bubble putih border tipis, avatar asisten di luar bubble, jam di bawah.

**Implementasi:** bubble abu `#F2F5F7` tanpa border, tanpa avatar, tanpa jam; teks
`SelectableText` 13.5/1.4 (`:331-343`). Jawaban panjang dapat digulir (ListView).

**Verdict: FAIL.**

## S4 — Daftar paket + aksi

**Referensi:** sembilan baris checklist dengan lingkaran check `#FBEBD0`, CTA emas
"Lihat Paket Umrah" **di dalam** bubble jawaban, lalu chip saran lanjutan horizontal di
atas composer.

**Implementasi:** jawaban dirender sebagai teks polos (bullet "- " dari backend menjadi
teks biasa); **tidak ada** ikon check; CTA berupa bar `FilledButton.tonalIcon` full-width
di bawah daftar pesan (`:439-460`); kartu paket (`:347-409`) adalah komponen tambahan yang
tidak ada di frame; **tidak ada** chip saran lanjutan (setelah pesan pertama
`_emptyState` tidak lagi dirender).

**Verdict: FAIL.** CTA berfungsi membuka katalog (dibuktikan test), tetapi state visual S4
tidak diimplementasikan.

## S5 — Durasi + aksi

**Referensi:** jawaban durasi dengan penekanan tebal pada angka (9/12/15 hari), CTA emas
di dalam bubble, follow-up chips.

**Implementasi:** teks polos tanpa penekanan, CTA bar terpisah, tanpa follow-up.
**Verdict: FAIL.**

## S6 — Jawaban pemandu

**Referensi:** lead-in tebal, bubble putih, aksi/kontak bila tersedia, empty state bila
belum ditugaskan.
**Implementasi:** teks polos; aksi WhatsApp muncul hanya bila `reply.escalation == true`
(`:206-207`) — untuk jawaban `answered` tidak ada. **Verdict: FAIL** (visual/komponen).

## S7 — Jawaban manasik

**Referensi:** lead-in tebal, penekanan frekuensi manasik, sumber bila ada, follow-up chips.
**Implementasi:** teks polos; `sources` tidak dirender sama sekali. **Verdict: FAIL.**

---

## Komponen lintas-state

| Komponen | Referensi | Implementasi | Status |
|---|---|---|---|
| Chip saran lanjutan | baris horizontal di atas composer, bisa digulir | tidak ada | MISSING |
| Sumber (sources) | ditampilkan bila API menyediakan | tidak dirender | MISSING |
| Jam/tanggal pesan | metadata/waktu kejadian | tidak ada | MISSING |
| Kontrol ciutkan | chevron bawah, simpan draft | tidak ada | MISSING |
| Status layanan | "Online" hanya bila layanan tersedia | selalu "Online · nama" termasuk saat 503 | DEVIATE (menyesatkan) |
| Maskot launcher | aset pengguna | ikon Material | MISSING (kritis) |

## Screenshot yang dihasilkan

| File | Isi |
|---|---|
| `evidence/qa/S1_current_impl_402x874.png` | S1 kandidat, 402×874, APK nyata |
| `evidence/qa/S2_current_impl_402x874.png` | S2/S3 setelah jawaban (bubble biru + abu) |
| `evidence/qa/probe_current_install.png` | Login screen perangkat (bukti tidak ada sesi) |
| `evidence/qa/qa_probe_change_password_false_success.log` | Log probe false-success |
| `evidence/qa/S1_composer_keyboard_open.png`, `S2_typing_current_impl.png`, `S3_current_impl_402x874.png` | **Tidak valid** — perangkat diambil alih sesi lain (browser foreground); jangan dipakai |

S1–S7 untuk state S4–S7 tidak dapat dipotret karena fixture kandidat tidak merender
checklist/CTA-dalam-bubble; screenshot akan identik dengan S3 (teks polos). Itu sendiri
merupakan bukti state tersebut belum ada.
