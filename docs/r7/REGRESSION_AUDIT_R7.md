# REGRESSION AUDIT R7 — W5 QA

- Commit diaudit: **`6aa7e0a78a8e9cd3395eaf06f716c2327275cc0a`** (`s4-next`; worktree `~/work/wt-r7-w5`, branch `feat/r7-qa`).
- Waktu audit: **15 Des 2026, 05:27–06:15 WIB**.
- Runner: LUCIFER `C:\Users\syahr\protein-r7-w5` (arsip bersih dari worktree commit di atas), Flutter 3.41.2 / Dart 3.11.0.
- Lingkungan: perangkat `192.168.110.143:5555` **tidak terjangkau**; backend QA `127.0.0.1:8001` **mati**; tidak ada APK master R7 di LUCIFER.

## 1. Baseline (commit 6aa7e0a)

| Gate | Perintah | Hasil |
|---|---|---|
| Pub get | `C:\src\flutter\bin\flutter.bat pub get` | `PUBGET_RC=0` |
| Analyze | `C:\src\flutter\bin\flutter.bat analyze` | **`ANALYZE_RC=0`** — `No issues found! (ran in 71.0s)` |
| Test penuh | `C:\src\flutter\bin\flutter.bat test --reporter expanded` | **`TEST_RC=0`** — `01:24 +567: All tests passed!` → **567 lulus, 0 gagal, 0 skip** |
| Log LUCIFER | `analyze_r7w5.log`, `test_full_r7w5.log`, `pubget_r7w5.log` | ada di `C:\Users\syahr\protein-r7-w5` |

Tidak ada nama tes gagal pada baseline ini. (Angka pembanding lama 569/569 adalah untuk commit `5c57dd5`; baseline commit ini 567 lulus.)

## 2. Audit regresi pasca-merge upstream `4732f1b`

| # | Area | Status | Bukti / temuan |
|---|---|---|---|
| 1 | Menu **Status SOS Saya** di Profil | **PASS (tes)** | `lib/ui/profile_page.dart:490-499` (`profile-menu-sos-status` → `SosStatusPage`); `test/jemaah_sos_status_test.dart:298` "menu profil jemaah membuka halaman Status SOS Saya" lulus; halaman `sos_pages.dart:982+` memuat daftar/error/empty/kartu + detail; laporan akun lain difilter (`:964-978`). |
| 2 | Logout membersihkan `conversation_id` | **PASS (tes)** | `lib/services/travel_api.dart:377-387`: `client.token=null`, `currentUser=null`, `AssistantConversationMemory.shared.clearAll()`; `test/s4_b6_b7_test.dart:535` "logout membersihkan conversation_id tersimpan" lulus. Catatan: memori chat in-memory per user (`assistant_memory.dart`), tidak ada transkrip lokal. |
| 3 | `cancelActiveSos` | **FAIL (UI belum tersambung)** | Method `TravelApi.cancelActiveSos()` + `SosCancelStatus/SosCancelOutcome` ada (`travel_api.dart:1040-1105`) dan 5 tes service lulus (`s4_b6_b7_test.dart:844-892`). **Tapi tidak ada satu pun pemanggil di `lib/`** (grep hanya definisi). `lib/ui/maps_page.dart:636-669` `_cancelSos` tetap hanya mematikan timer dan menampilkan "SOS sudah terkirim ke petugas dan tidak dapat dibatalkan dari aplikasi." Tes `test/sos_confirm_test.dart:191` justru mengunci perilaku lama itu. Melanggar PRD §12 ("Tombol batal pada SOS aktif harus memanggil POST /me/sos/cancel dan menunggu konfirmasi server"). → **Defect W5-P1-01**. |
| 4 | Chat AI (launcher + full-screen) | **PASS (tes), PARTIAL (visual/perangkat)** | `homepage_jemaah.dart:158-163` maskot launcher → `showAssistantPanel` full-screen (`assistant_panel.dart:24-45`); `test/assistant_ui_spec_test.dart` 9 tes (S1 header/Hari ini/5 saran/launcher/keyboard/S2–S7), `test/assistant_panel_test.dart` 18 tes, `test/assistant_service_test.dart` 33 tes, `s4_b6_b7_test.dart` 28 tes AI/SOS — semua lulus. Temuan: tombol hanya "Tutup" (`assistant_panel.dart:520-526`), **tidak ada kontrol ciutkan** (A02); screenshot perangkat `docs/sprint4/device/S1..S7.png` berasal dari kandidat lama dan skor SSIM <90 (`docs/sprint4/VISUAL_SCORE.md`), belum diambil ulang di commit ini (perangkat BLOCKED). |
| 5 | Login Google | **PASS (tes), BLOCKED (perangkat)** | Tidak ada perubahan pada `lib/services/google_auth_service.dart`, `lib/ui/login_page.dart`, `android/` antara `4732f1b` dan `6aa7e0a` (`git diff --stat` kosong) — OAuth/signing tidak tersentuh. Tes lulus: `google_auth_service_test.dart` 7 (cancel→null, pesan error aman, single-flight, initialize 1×), `google_auth_pages_test.dart` 7 (cancel/error melepas loading tanpa request palsu), `google_token_exchange_test.dart` 5 (token kosong/malformed/network/409). `serverClientId` tetap default `782459815456-…` (sesuai `docs/google-login-rca-signing.md:71`); runtime login akun uji belum bisa diuji (perangkat mati, tanpa APK). |
| 6 | OTP reset password | **PASS (tes), PARTIAL (error paths)** | `test/forgot_password_flow_test.dart` 4 lulus (forgot→verify-otp→`reset_token`→reset + alur UI 5 langkah). `travel_api.dart:418-430` melempar bila `reset_token` kosong; tidak ada `mock_reset_token_*` di `lib/`/`test/`. Belum ada tes OTP salah/offline/5xx (FE-10). |
| 7 | SOS (kirim/konfirmasi/status/handling) | **PASS (tes), BLOCKED (perangkat)** | `test/sos_confirm_test.dart` 5, `test/sos_intent_test.dart` 15, `test/maps_page_test.dart` 9, `test/sos_handling_test.dart` 13, `test/jemaah_sos_status_test.dart` 6, `s4_b6_b7_test.dart` 28 — semua lulus. Yang terbukti: konfirmasi eksplisit sebelum kirim, Batal tidak POST, gagal jujur "BELUM TERKIRIM"+COBA LAGI dengan key sama, "Terkirim" hanya setelah 2xx, UUID v4 beda per intent & retry identik, intent basi tidak auto-kirim (minta konfirmasi), status jemaah received/ack/resolved, 409 bukan sukses, label "dibatalkan jemaah" vs "resolved petugas". Satu regresi tersisa: tombol Batalkan tidak memanggil server (W5-P1-01). |

## 3. Defect P0/P1 (untuk didistribusikan master)

### P0

**W5-P0-01 — Checkout 4 tahap tidak ada; langkah Konfirmasi hilang dan booking langsung disubmit dari langkah "Pembayaran"**
- Lokasi: `lib/ui/booking_form_page.dart:30,558-566` (hanya 3 body: step1 Data Diri, step2 Detail Pesanan, step3 `_buildStep3Pembayaran`); `:258-302` `_submitBooking` → dialog sukses → `MainScreen(initialIndex:1)`.
- Perilaku: stepper menggambar label 1–4 (`:457-500`) tetapi tidak ada layar Konfirmasi (langkah 3) dan tidak ada langkah Pembayaran nyata; tombol di langkah 3 langsung `POST /bookings` lalu pindah ke Tiket. `bookingId` server tidak pernah diteruskan ke alur pembayaran.
- Dampak: P01/P02/P03 gagal; pengguna tidak dapat memilih metode/bayar dari checkout; syarat & ringkasan tidak dikonfirmasi.
- Reproduksi: buka Detail Paket → tap "Pesan Sekarang" → isi Step 1 → lanjut ke Step 2 → lanjut ke langkah 3: layar adalah form pilihan DP/Lunas + "Konfirmasi & Bayar"; tekan tombol → dialog "Pemesanan Berhasil!" lalu Tiket. Tidak ada langkah Konfirmasi terpisah, tidak ada layar pembayaran dengan tagihan/QRIS/Snap.
- Bukti: kode di atas; `test/booking_flow_test.dart` hanya menguji Step 1 dan detail paket (tidak ada tes 4 langkah).

**W5-P0-02 — Data booking dibuat/dikirim tidak sesuai kontrak (Jakarta otomatis, DP 30%/Rp10 jt, PII di `special_requests`, `terms_accepted` selalu true)**
- Lokasi: `booking_form_page.dart:38` (`TextEditingController(text: 'Jakarta')`), `:242` (fallback `'Jakarta'`), `:229-245` (NIK/paspor/tgl lahir disisipkan ke `special_requests`), `:147-150` (`_dpPerPerson` = 30% atau `10.000.000`), `lib/models/models.dart:393-441` (`BookingRequest` tanpa field `nik`/`passport_number`/`birth_date`; `toJson()` baris 439 `terms_accepted: true` selalu, tidak ada checkbox di UI).
- Dampak: P02/P04/FE-08/FE-09 gagal; harga DP yang ditampilkan/dikirim bisa berbeda dari `/payment-info` server; data identitas pribadi masuk catatan bebas; persetujuan syarat palsu.
- Reproduksi: (a) kosongkan field "Kota Domisili" → lanjut → payload tetap `customer_city: "Jakarta"`; (b) di Step 1 kosongkan semua kecuali field wajib → payload `special_requests` memuat `NIK: … Paspor: … Tgl Lahir: …`; (c) Step 3 menampilkan DP yang dihitung dari `startingPrice * 0.3` / `10.000.000` tanpa membaca `/payment-info`; (d) tidak ada checkbox syarat namun payload `terms_accepted: true`.
- Bukti: kode di atas.

**W5-P0-03 — Alur pembayaran tidak memenuhi kontrak manual/online (validasi URL, status sync, DP, VA, bukti, order aktif)**
- Lokasi: `lib/ui/widgets/order_payment_dialog.dart:101-141` (`startOnlinePayment` purpose hanya `remaining`/`full`, buka URL via `url_launcher` `externalApplication` dengan cek `url == null || !url.hasScheme`), `:184-192` (`transferred_at: DateTime.now()`), `:225-350` (flag online/manual, QRIS `Image.network`, form bukti tanpa tanggal); `lib/services/travel_api.dart:686-735` (hanya `POST online-payments`, `POST payments`); `lib/services/travel_api.dart:682-684` (`GET /payment-info`); tidak ada `GET /me/online-payments/{order_id}` di `lib/` (hanya model `payment_models.dart:394-420`); tidak ada UI VA (`va_numbers`/`permata_va_number`/`bill_key`/`payment_code`) di `lib/ui/`.
- Perilaku: Snap dibuka di browser eksternal tanpa validasi host HTTPS resmi; tidak ada "Lanjutkan pembayaran"/order aktif/`Cek Status`; respons 200 reuse/201 tidak dibedakan; `synced=false`, 422, 503 tidak ditangani; bukti manual selalu bertanggal hari ini, tanpa blokir bukti kedua saat pending, tanpa state rejected/verified/timeout.
- Dampak: P03–P09, MT-02–MT-09 gagal; risiko tagihan ganda/URL tidak aman/sukses palsu.
- Reproduksi: buka Tiket → Detail Order (dengan `api` dan data server) → "Bayar": dialog hanya menampilkan tombol "Bayar melalui Midtrans" + form manual; tidak ada pilihan DP, tidak ada status order aktif/VA, tidak ada tombol Cek Status; pilih berkas bukti → `transferred_at` terkirim tanggal hari ini tanpa pilihan tanggal.
- Bukti: kode di atas; tidak ada tes untuk `OrderPaymentDialog`/`startOnlinePayment` (grep test payment hanya `booking_flow_test`, `ticket_page_test`, `profile_page_test`).

### P1

**W5-P1-01 — `cancelActiveSos` sudah di-port tapi tombol Batalkan SOS aktif tidak memanggil server**
- Lokasi: `lib/ui/maps_page.dart:636-669` (tidak ada panggilan `cancelActiveSos`; snackbar "tidak dapat dibatalkan dari aplikasi"); `lib/services/travel_api.dart:1040-1105` (method ada, tidak dipakai); `test/sos_confirm_test.dart:191-236` mengunci perilaku lama.
- Reproduksi: di Peta/Tracker dengan SOS berstatus aktif (`_isSosActive=true`/`sent`), tekan "Batalkan" → hanya timer berhenti, muncul snackbar "SOS sudah terkirim ke petugas dan tidak dapat dibatalkan dari aplikasi."; tidak ada request `POST /me/sos/cancel` dan laporan tetap aktif di server.
- Dampak: melanggar PRD §12 & AC A06/A07 tentang pembatalan SOS yang menunggu konfirmasi server; petugas tetap menerima laporan yang dianggap jemaah sudah dibatalkan.
- Saran: sambungkan tombol ke `api.cancelActiveSos()`, tampilkan konfirmasi/loading, tangani `cancelled/none/rejected/failed` dengan pesan jujur, perbarui tes `sos_confirm_test.dart`/`maps_page_test.dart` yang masih mengharapkan copy lama.

**W5-P1-02 — Halaman pembayaran tiruan Kartu/PayPal/Dompet Digital masih ada dan bisa dibuka dari Profil**
- Lokasi: `lib/ui/profile_card_payment_page.dart` (kartu contoh Visa/Mastercard `4000 1234 5678 9012`, form tambah kartu + CVV), `lib/ui/profile_paypal_page.dart` ("Hubungkan Akun PayPal"), `lib/ui/profile_digital_payment_page.dart`; dipanggil dari `profile_page.dart`/`profile_digital_payment_page.dart:242`; `test/profile_page_test.dart:124,395,422` memverifikasi navigasi ke sana.
- Dampak: FE-02 & MT-02 gagal; metode online palsu di luar checkout resmi.
- Reproduksi: Profil → "Digital Payment" → pilih "Kartu Kredit/Debit" atau "PayPal" → halaman mock terbuka (kartu contoh / tombol hubungkan PayPal) tanpa API.

**W5-P1-03 — `name_change.allowed` tidak diimplementasikan; nama bisa diubah bebas**
- Lokasi: `lib/ui/profile_account_info_page.dart:555-565` (`backendKey: 'name'` selalu editable → `updateProfile`), tidak ada referensi `name_change`/`available_at` di `lib/` maupun `test/` (grep kosong).
- Dampak: FE-14 gagal; klien tidak menghormati kebijakan `name_change.allowed` (server mungkin menolak 422, tetapi UI tetap membuka edit).
- Reproduksi: Profil → Informasi Akun → field "Nama Lengkap" selalu dapat diedit dan disimpan tanpa cek `name_change`.

**W5-P1-04 — Kalender tidak berfungsi, kamera tidak ada, pesan error mentah**
- Lokasi: `lib/ui/booking_form_page.dart:797-803` tombol "Lihat Kalender" `onTap: () {}` (kosong) → FE-16 bagian kalender gagal; `lib/ui/jemaah_services_pages.dart:536` hanya `FilePicker` (tidak ada `image_picker`/kamera di `lib/`) dan `:561` menampilkan `'Gagal mengunggah: $e'` → FE-17 gagal; `lib/ui/profile_bank_transfer_qris_page.dart:51` menampilkan `error.toString()`.
- Reproduksi: Booking langkah 2 → "Lihat Kalender" tidak melakukan apa pun; Dokumen Saya → hanya pemilih berkas, tidak ada ambil foto kamera; gagal unggah menampilkan teks exception mentah.

**W5-P1-05 — Bagikan/Unduh e-tiket bukan share sheet resmi**
- Lokasi: `lib/ui/eticket_view_page.dart:137-168` tombol "Bagikan" hanya `Clipboard.setData` + snackbar "Tautan E-Tiket berhasil disalin!"; tidak ada `share_url`/`share_text` di `lib/` (grep kosong); tombol "Unduh E-Tiket" (`:197-234`) tidak terbukti mengunduh (tidak ada paket share/unduh di pemeriksaan ini).
- Dampak: FE-07 gagal untuk bagian berbagi; paket favorit sudah ada via `/me/favorites` tetapi tanpa tes.
- Reproduksi: Tiket → buka E-Tiket → tekan "Bagikan": hanya clipboard + snackbar, tidak ada lembar berbagi; isi teks bukan `share_url`/`share_text` server.

**W5-P1-06 — Panel AI tidak punya kontrol ciutkan (A02)**
- Lokasi: `lib/ui/assistant/assistant_panel.dart:520-526` hanya tombol kembali/Tutup; tidak ada minimize/collapse; `assistant_ui_spec_test.dart` tidak mengujinya.
- Dampak: A02 PARTIAL (syarat eksplisit "Kontrol ciutkan dan tutup berfungsi").

**W5-P1-07 — Risiko build/konfigurasi (BUILD-01)**
- Lokasi: `lib/core/api_config.dart:21-30` default ke `https://doaibu.sangcakapuniverse.my.id/api/v1` bila `API_BASE_URL` tidak di-set; `android/app/src/main/AndroidManifest.xml:16` `usesCleartextTraffic="true"`; `android/app/doaibu-demo.jks` ter-track + `android/app/build.gradle.kts:25-33` menyimpan password keystore/alias plaintext dan dipakai untuk debug & release (`:49-58`).
- Dampak: BUILD-01 FAIL; APK debug/release memakai signing demo yang kredensialnya ada di repo; tanpa `--dart-define=API_BASE_URL` build menunjuk produksi. Jangan mengganti signing/rotasi sebelum keputusan master/PM (instruksi PRD melarang mengubah OAuth/signing saat demo).

## 4. Status perangkat (smoke test)

- **BLOCKED** — perangkat tidak ditemukan.
- Percobaan di LUCIFER (`C:\Users\syahr\AppData\Local\Android\Sdk\platform-tools\adb.exe`):
  - 05:31 WIB `adb connect 192.168.110.143:5555` → `cannot connect ... failed to respond ... (10060)`; `adb devices` kosong.
  - 05:55, 06:00, 06:05, 06:10 WIB diulang → hasil sama; `Test-Connection 192.168.110.143` → `False`.
  - Dari Pi: `ping -c 1 192.168.110.143` → 100% packet loss.
- APK master R7: **tidak tersedia** di `C:\Users\syahr` (APK terbaru hanya `protein-candidate.apk`, `protein-mapfix*.apk`, `evidence/protein-muthawwif-fix-debug.apk` bertanggal 10 Des 2026; bukan kandidat R7).
- `wm size`/`wm density`: **tidak diubah** pada sesi ini, tidak ada yang perlu dipulihkan. Bila perangkat kembali: `adb -s 192.168.110.143:5555 shell wm size reset`, `wm density reset`; catat nilai awal dengan `wm size`/`wm density` sebelum override 804x1748/320.
- Screenshot: tidak ada yang dapat diambil; lihat `docs/r7/device/README.md` untuk log percobaan.

## 5. Verifikasi LUCIFER

- Host: `ssh syahr@192.168.0.103` (OK).
- Direktori kerja: `C:\Users\syahr\protein-r7-w5` (arsip `C:\Users\syahr\wt-r7-w5.tgz`, 7.5 MB, diekstrak dari worktree `6aa7e0a`; 23 entri level atas).
- Skrip: `r7w5_setup.ps1`, `r7w5_test.ps1`; log: `pubget_r7w5.log` (RC 0), `analyze_r7w5.log` (`No issues found! (ran in 71.0s)`), `test_full_r7w5.log` (`01:24 +567: All tests passed!`).
- Perubahan W5: hanya `docs/r7/` (dokumen QA); **tidak ada perubahan `lib/`**. Commit di branch `feat/r7-qa`, tidak di-push.
