# QA FINDINGS — Sprint 4 Mobile (kandidat 7db1723)

Disusun oleh QA independen. Severity: **P0** blocker rilis / risiko keselamatan data,
**P1** melanggar AC atau integrasi, **P2** kualitas/ketahanan.

---

## P0

### D-01 — SOS terkirim dengan satu tap, tanpa konfirmasi
- **Lokasi:** `lib/ui/maps_page.dart:895` (`onTap: _isSosActive ? null : _triggerSos`), `:451-524`.
- **Perilaku:** tap tombol SOS langsung `POST /sos`. Tidak ada state `idle → konfirmasi →
  mengirim` seperti PRD §10.2 dan AC MFE-023.
- **Dampak:** laporan darurat palsu ke petugas nyata; melanggar SOS-01 dan AC
  "Konfirmasi mengirim satu permintaan".
- **Bukti:** kode; tidak ada widget/dialog konfirmasi di `maps_page.dart`. Test
  `sos_intent_test` hanya menguji pengirim, bukan alur UI.
- **Perbaikan:** dialog konfirmasi eksplisit; intent dibuat setelah "Ya"; tombol batal
  sebelum kirim tidak boleh menghasilkan POST.

### D-02 — UI mengklaim "✓ Terkirim" dan "SOS aktif" saat pengiriman gagal
- **Lokasi:** `maps_page.dart:455` (`_isSosActive = true` sebelum hasil), `:912-930`
  (label tombol), `:1017-1090` (kartu "SOS aktif · Menunggu respon mutawwif").
- **Perilaku:** pada `outcome.isSuccess == false`, hanya `_sosSending` direset;
  `_isSosActive` tetap `true`, sehingga tombol menampilkan "✓ Terkirim" dan kartu
  menyatakan SOS aktif.
- **Dampak:** jemaah mengira bantuan sedang datang padahal laporan tidak tersimpan.
  Melanggar SOS-04 dan daftar kegagalan kritis PRD §14 ("state error/success menyesatkan").
- **Bukti:** alur kontrol `_triggerSos`; `SosSendOutcome.isSuccess` hanya true untuk
  sent/replayed.
- **Perbaikan:** state eksplisit `sending | stored | failed | unknown`; hanya `stored`
  yang boleh menampilkan "Terkirim"; sediakan tombol "Coba lagi" dengan key yang sama.

### D-03 — "Batalkan" setelah SOS terkirim menampilkan pesan palsu
- **Lokasi:** `maps_page.dart:527-548`.
- **Perilaku:** `_cancelSos` hanya menghentikan timer lalu snackbar
  "Panggilan Darurat Dibatalkan." Laporan sudah ada di server dan tidak ditarik.
- **Dampak:** informasi menyesatkan; tidak ada mekanisme pembatalan di kontrak.
- **Perbaikan:** ubah copy menjadi "Berhenti menampilkan status" atau sediakan endpoint
  pembatalan yang sah; jangan menyatakan laporan dibatalkan.

### D-04 — Ubah sandi melaporkan sukses saat server gagal
- **Lokasi:** `lib/services/travel_api.dart:586-604`.
- **Perilaku:** `on ApiException` hanya melempar ulang untuk 4xx; 5xx dan kegagalan
  jaringan/timeout mengembalikan `'Password berhasil diubah.'`.
- **Bukti empiris:** `evidence/qa/qa_probe_change_password_false_success.log`
  → `Expected: throws anything / Actual: emitted 'Password berhasil diubah.'`
  pada respons HTTP 500.
- **Dampak:** AC A21/PWD-01 FAIL; pengguna dikunci dari akun dengan keyakinan sandi
  sudah berubah.
- **Perbaikan:** hapus fallback sukses; lempar error dan tampilkan state gagal.

### D-05 — Status SOS jemaah (MFE-024) tidak ada
- **Lokasi:** tidak ada layar; `SosListPage` hanya dibuka dari
  `lib/ui/widgets/admin_sos_alert_dialog.dart:231`.
- **Dampak:** AC A07 FAIL; jemaah tidak bisa memantau `received/acknowledged/resolved`
  laporan sendiri, padahal PRD §10.3 mewajibkannya.
- **Perbaikan:** halaman daftar+detail SOS jemaah dari `GET /sos` dan `GET /sos/{id}`,
  polling berhenti saat route tidak aktif.

### D-06 — Maskot launcher tidak dipakai (ikon generik)
- **Lokasi:** `lib/ui/homepage_jemaah.dart:126` (`icon: const Icon(Icons.support_agent, size: 20)`).
- **Dampak:** kegagalan kritis PRD §6/§14 ("maskot diganti … ikon generik"); AC UI-01/UI-07 FAIL.
- **Catatan:** working tree `main` sudah mencoba memperbaikinya
  (`Image.asset('assets/images/mascot_floating.png')`) tetapi **asetnya belum di-commit**
  (`?? assets/images/mascot_floating.png`) — build dari commit bersih akan gagal memuat aset.
- **Perbaikan:** commit aset 957×808 (194.144 byte), pakai di FAB dengan rasio benar,
  tambahkan animasi floating 3–5 dp/3–4 s + hormati reduce motion.

---

## P1

### D-07 — Kontrol ciutkan tidak ada
- `assistant_panel.dart:236-274` hanya punya tombol Tutup. AC A02 menyebut eksplisit
  "Kontrol ciutkan dan tutup berfungsi". Referensi punya dua tombol Ø34.
- Perbaikan: chevron minimize yang menyimpan draft & kembali ke beranda.

### D-08 — Implementasi visual S1–S7 jauh dari referensi
- Latar putih (ref `#FFF8EC`), header putih (ref `#ECC485`), avatar ikon Material (ref
  aset), bubble user biru `#0E75BB` (ref emas `#ECC485`), bubble asisten `#F2F5F7` (ref
  putih + border `#E7E7E7`), tanpa pill "Hari ini", tanpa label "Pertanyaan yang sering
  ditanyakan", tanpa avatar bubble, tanpa jam, tanpa ikon sparkle/check, chip border gelap.
- Test hijau tidak menutup ini: `assistant_panel_test` hanya menguji keberadaan teks.
- Bukti: `evidence/qa/S1_current_impl_402x874.png`, `S2_current_impl_402x874.png`;
  rincian per komponen di `docs/VISUAL_REVIEW_S1_S7.md`.

### D-09 — Saran lanjutan dan `sources` tidak dirender
- Setelah pesan pertama, `_emptyState` tidak lagi dipakai dan tidak ada baris chip
  (PRD §5.2: "Saran lanjutan … bisa digulir horizontal"; AC A03).
- `reply.sources` hanya dipakai untuk CTA/kartu; judul sumber tidak ditampilkan (S7).

### D-10 — Tidak ada kontrol "coba lagi" pada kegagalan AI
- `AssistantController.canRetry` ada (`assistant_controller.dart:29-32`) tetapi tidak
  dipakai UI mana pun (grep: hanya definisi). AC A13/AI-02/AI-03 menuntut jalur coba lagi.

### D-11 — Membuka tracker dapat mengirim SOS otomatis
- `maps_page.dart:171-186`: `_resumePendingSos()` di `initState` mengirim ulang intent
  tertunda tanpa aksi pengguna. PRD §10.1: "Membuka tracker … tidak mengirim SOS";
  §10.2 melarang auto-send setelah pengguna meninggalkan alur.
- Perbaikan: tawarkan "Kirim ulang laporan tertunda?" dengan aksi eksplisit.

### D-12 — Reset password mengarang keberhasilan
- `travel_api.dart:325-347` mengembalikan "Kode verifikasi 6 digit telah dikirimkan…"
  saat server 5xx/offline; `:351-377` menerima OTP 6 digit apa pun dan membuat
  `mock_reset_token_*`. Dibuktikan probe (`...emitted {'message': 'Kode verifikasi 6 digit…'}`).
- Dampak: alur lupa sandi tidak bisa dipercaya; juga jalur pembuatan sesi palsu.
- Perbaikan: hapus fallback mock; aktifkan hanya di test dengan injeksi eksplisit.

### D-13 — `serverClientId` Google kemungkinan salah project
- `google_auth_service.dart:34-37` default `782459815456-…`; dokumen proyek
  `docs/google-sign-in-android-local.md:29` menyebut Web client `405719934940-…`.
- `.github/workflows/build-apk.yml:32-34` tidak mengirim `GOOGLE_SERVER_CLIENT_ID`,
  jadi APK CI memakai default tersebut. Bila backend memverifikasi audience
  `405719934940`, semua login Google APK CI ditolak.
- Perbaikan: jadikan `GOOGLE_SERVER_CLIENT_ID` wajib (gagal build bila kosong), samakan
  dengan Web client project yang dipakai backend, catat di build manifest.

### D-14 — Artefak CI menunjuk API produksi & signing memakai keystore demo
- `.github/workflows/build-apk.yml:32-34` membangun `--release` dengan
  `API_BASE_URL=https://doaibu.sangcakapuniverse.my.id/api/v1`.
- `android/app/build.gradle.kts:25-34` menyimpan `doaibu-demo.jks` + password plaintext;
  `:49` build release memakai keystore itu.
- `AndroidManifest.xml:16` `usesCleartextTraffic="true"` tanpa pembatasan build type.
- Dampak: APK uji mengenai produksi, dan siapa pun dengan akses repo dapat menandatangani
  update untuk `applicationId` yang sama. BUILD-01 FAIL.
- Perbaikan: build uji wajib `AI_QA_FIXTURE`/staging URL eksplisit; keystore rilis di
  secret store; cleartext hanya di debug manifest.

### D-15 — `applicationId com.example.*`
- `android/app/build.gradle.kts:36-38`. Package `com.example.*` tidak dapat didaftarkan
  sebagai Android OAuth client di Google Cloud dan tidak layak untuk distribusi.
- Dampak: kandidat risiko utama kegagalan login Google; AC GOOGLE-01/08.

---

## P2

| ID | Temuan | Lokasi |
|---|---|---|
| D-16 | Indikator mengetik berupa spinner, referensi tiga titik coklat | `assistant_panel.dart:411-437` |
| D-17 | 429/`Retry-After` tidak dimanfaatkan; 401/403 jadi pesan generik | `api_client.dart:171-198`, `assistant_api.dart:67-83` |
| D-18 | Status "Online · nama" selalu tampil walau layanan 503 | `assistant_panel.dart:253-258` |
| D-19 | Tidak ada fallback WhatsApp Web saat aplikasi tidak terpasang; `groupWhatsappUrl` tidak dipakai | `assistant_panel.dart:170-204`, `muthawwif_contact_info.dart:31` |
| D-20 | `myBookings`/`getMuthawwifList`/`getDepartures` menelan error menjadi `[]` (empty state menipu) | `travel_api.dart:606-614, 772-790` |
| D-21 | Versi Flutter lokal 3.41.2 vs CI 3.47.9 | `.github/workflows/quality.yml` |
| D-22 | `Breakpoints.classify` selalu `compact`; `main.dart:252` menyisakan variabel `wide` yang tidak pernah true | `lib/core/breakpoints.dart:19-23` |

---

## Regresi / area risiko dari perubahan Sprint 4

1. **Phone-only breakpoints** (`breakpoints.dart:19-23`): semua perangkat dipaksa
   `compact`. Layout tablet/fold (`medium`/`expanded`) menjadi dead code, termasuk
   `gridColumns` 3–4 dan `pagePadding` 28/36. Tablet kini hanya kolom 560 dp di tengah —
   perubahan perilaku produk yang harus disetujui PM, bukan sekadar refactor.
   `test/responsive_layout_test.dart` masih lulus karena menguji batas lebar, bukan
   keberadaan layout tablet.
2. **Assistant full-screen** (`Navigator.push` + `Scaffold`): back button sekarang keluar
   dari route chat; tidak ada penyimpanan draft, sehingga draft hilang saat close/back —
   PRD §5.2 menuntut draft tersimpan dalam sesi akun.
3. **Kartu paket dalam chat** (`_packageCard`): kartu baru muncul bila `sources` berisi
   `id` berpola `package-\d+`; sumber dengan format lain tidak menampilkan kartu (aman),
   tetapi `_loadCards` memanggil `GET /packages` penuh setiap jawaban dan tidak
   memverifikasi visibilitas paket di sisi klien — bergantung 100% pada API.
4. **SOS**: lihat D-01..D-03, D-11. Idempotency lintas restart justru baik
   (`sos_intent.dart`), tetapi alur UI-nya yang berbahaya.
5. **Launcher FAB** `bottom: 96` di beranda: pada layar kecil dengan text scale 1.3,
   FAB dapat menutupi kartu paket terakhir; belum diuji visual.
6. **Asset mascot belum di-commit**: perubahan working tree `main` merujuk
   `assets/images/mascot_floating.png` yang masih untracked — integrasi commit berikutnya
   bisa gagal build/runtime.

---

## Catatan lingkungan (side effect QA)

- APK harness QA (`tool/qa_preview.dart`, `AI_QA_FIXTURE=true`) dipasang di perangkat
  `192.168.110.143:5555` menimpa aplikasi yang ada (applicationId sama). Data aplikasi
  tidak dihapus, tetapi binary yang terpasang sekarang adalah harness preview.
- `wm size` dikembalikan ke 1600×2560 setelah pengambilan screenshot.
- Perangkat sempat dipakai sesi lain (browser foreground) saat pengambilan S2/S3 lanjutan;
  screenshot yang tidak valid sudah ditandai di `docs/VISUAL_REVIEW_S1_S7.md`.
