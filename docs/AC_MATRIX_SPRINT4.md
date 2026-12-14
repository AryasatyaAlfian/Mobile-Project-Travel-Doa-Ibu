# AC MATRIX — PROTEIN Sprint 4 Mobile (QA Independen)

Kandidat yang diaudit: `7db1723fab884ce90330f3c6f99f2d1fcc93f944`
(`feat/ui: phone-only layout + AI assistant full-screen + QA fixture`, branch QA `feat/s4-qa`).
Tree kandidat = tree `c80ae7f` (merge ke main tidak mengubah file).

Lingkungan uji:

| Item | Nilai |
|---|---|
| Runner | LUCIFER (Windows), `C:/Users/syahr/protein-s4-qa` (git archive bersih dari 7db1723) |
| Flutter (lokal) | 3.41.2 stable, Dart 3.11.0 |
| Flutter (CI) | 3.47.9 stable — **beda versi dari runner lokal** |
| Analyze | `No issues found! (ran in 37.6s)` — exit 0 |
| Test | `01:15 +481: All tests passed!` — exit 0, 0 skip, 0 gagal |
| Perangkat | 2509ARPBDG (Android 16/API 36), `wm size 804x1748` @density 320 = **402x874 dp** |
| APK runtime | `app-debug.apk` 162.535.342 byte, entrypoint QA `tool/qa_preview.dart`, `AI_QA_FIXTURE=true` |
| Tanggal | 14 Des 2026, WIB |

> Catatan kejujuran: APK runtime di atas adalah **APK harness QA** (merender `AssistantPanel`
> langsung, tanpa login) — bukan APK kandidat integrasi. Screenshot karena itu sah untuk
> membuktikan tampilan widget nyata, tetapi **bukan** bukti alur login/API live.
> Angka kesesuaian visual tidak diklaim sebagai skor piksel.

Verdict yang dipakai: PASS / PARTIAL / FAIL / BLOCKED / NOT TESTED.

---

## A. Tiket mobile Sprint 4 (Lampiran A PRD)

| Ticket | AC (ringkas, dari PRD Lampiran A) | Implementation evidence | Test evidence | Runtime evidence | Verdict | Notes |
|---|---|---|---|---|---|---|
| A01 MFE-016 Chat AI Assistant (FE) | Jawaban dalam cakupan; dokumen sensitif tidak dikirim ke AI; akses profil pribadi menunggu kebijakan | `lib/services/assistant_api.dart:60-84` payload hanya `{'message': text}`; `lib/ui/assistant/assistant_api` → `AssistantReply.fromJson`; nama user hanya dirender lokal (`assistant_panel.dart:279-283`) | `test/assistant_service_test.dart` (answered/unknown/out_of_scope/503/422/input kosong/>1000/double send/respons basi) | Screenshot S1-S3 (fixture) | PARTIAL | Kontrak & privasi payload benar. Tidak ada kontrol "coba lagi" di UI; 429/`Retry-After` tidak dipakai; error jaringan jatuh ke pesan generik. |
| A02 Panel awal & 5 saran (FE) | Launcher membuka panel; **ciutkan dan tutup** berfungsi; sapaan pakai nama; 5 saran sesuai frame & bisa dipilih; input+kirim terlihat saat keyboard; lampirkan screenshot | `assistant_panel.dart:23-38` (Navigator.push full-screen); header `:236-274` **hanya 1 tombol Tutup — tidak ada minimize**; saran `:15-21` + `:289-309`; composer `:477-520` | `test/assistant_panel_test.dart:23` (nama + 5 teks saran) | `evidence/qa/S1_current_impl_402x874.png` | FAIL | **Kontrol ciutkan tidak ada** (AC eksplisit). Visual jauh dari frame: background putih, avatar ikon Material, chip border gelap/teks teal, tanpa pill "Hari ini", tanpa label "Pertanyaan yang sering ditanyakan", tanpa maskot. Keyboard-open tidak terverifikasi di perangkat (lihat UI-06). |
| A03 Percakapan & CTA Lihat Paket Umrah (FE) | Setelah kirim: bubble jemaah + indikator mengetik; respons menggantikan indikator; **saran lanjutan dapat digulir**; daftar paket terbaca; CTA membuka layar paket; jawaban panjang tidak menutupi input | `assistant_panel.dart:94-149` (`_send`), `:411-437` (`_typing` spinner + teks), `:439-472` (`_packageBar` CTA terpisah), `:347-409` (`_packageCard` dari katalog) | `test/assistant_panel_test.dart:38,98,124,138,175` (bubble, CTA bersumber package, kartu dari katalog, id malformed) | `evidence/qa/S2_current_impl_402x874.png` | PARTIAL | Typing & CTA berfungsi. **Saran lanjutan tidak ada sama sekali** (setelah pesan pertama `_emptyState` hilang, tidak ada baris chip). CTA adalah bar full-width di luar bubble, bukan CTA emas di dalam bubble. Bubble jemaah biru `#0E75BB`, referensi emas `#ECC485`. |
| A04 MFE-017 WhatsApp Muthawwif (FE) | Membuka kontak yang benar tanpa kirim otomatis; tidak mengarang nomor bila kontak kosong | `lib/models/muthawwif_contact_info.dart:19-31` (regex `wa.me`, https, host check); `whatsapp_contact_service.dart:19-38`; UI `assistant_panel.dart:170-204` (label jujur per `reason`) | `test/assistant_service_test.dart` (URL valid/ditolak, grup dipisah, opener gagal=false) + `test/assistant_panel_test.dart:77` (kontak kosong) | Tidak diambil di perangkat | PASS | Logika FE memenuhi AC: tidak ada nomor fallback, tidak auto-send, grup dipisah dari kontak individu. Runtime live (kontak nyata per akun) belum diuji. |
| A05 MFE-022 Tracker + tombol SOS (FE) | Data akun sendiri & waktu benar; SOS jelas; **membuka tracker tidak mengirim SOS** | `lib/services/travel_api.dart:523-...` (`getTracker` terklasifikasi); `lib/ui/maps_page.dart:895` tombol SOS; `:171-186` `_resumePendingSos()` di `initState` | `test/tracker_fetch_status_test.dart`, `test/tracker_result_test.dart`, `test/maps_tracker_states_test.dart` | Tidak diambil | PARTIAL | **Membuka tracker bisa memicu POST /sos otomatis** bila ada intent tertunda (`_resumePendingSos`), melanggar "membuka tracker tidak mengirim SOS". Lokasi lama/umur ditangani (`tracker_freshness`). |
| A06 MFE-023 Konfirmasi & kirim SOS (FE) | Konfirmasi mengirim **satu** permintaan yang dapat ditelusuri; gagal jaringan tidak tampil berhasil; bisa coba lagi | `maps_page.dart:451-524` (`_triggerSos` langsung POST, tanpa dialog); `:455` `_isSosActive=true` sebelum hasil; `:895` single tap; `sos_intent.dart:104-179` (idempotency, retry key sama) | `test/sos_intent_test.dart` (timeout→intent, restart→key sama, 422 hapus, isolasi akun) | Tidak diambil | FAIL | **Tidak ada langkah konfirmasi**: satu tap tombol langsung `POST /sos`. Saat gagal, `_isSosActive` tetap true sehingga tombol menampilkan **"✓ Terkirim"** dan kartu "SOS aktif · Menunggu respon mutawwif" — klaim sukses palsu. "Batalkan" hanya mematikan timer lalu menampilkan "Panggilan Darurat Dibatalkan" padahal laporan sudah terkirim. |
| A07 MFE-024 Status kirim/penanganan SOS jemaah (FE) | Tidak menyatakan petugas menerima/menangani sebelum ada pembaruan sah; pengguna hanya melihat SOS miliknya | Tidak ada layar status SOS untuk jemaah. `SosListPage` hanya dipakai dari `admin_sos_alert_dialog.dart:231` (petugas) | `test/sos_handling_test.dart` menguji label status, tetapi untuk konteks petugas | Tidak ada | FAIL | **Tidak ada UI jemaah** untuk daftar/detail/status laporan sendiri (MFE-024 tidak terimplementasi). |
| A08 MFE-027 Daftar & detail SOS petugas (FE) | Petugas membuka laporan benar; mengenali ketiadaan/usia lokasi; data di luar izin tidak tampil | `lib/ui/sos/sos_pages.dart:35-199` (list, pagination, error tidak jadi empty state); lokasi "tidak tersedia" `:294`; server yang menyaring | `test/sos_handling_test.dart` (gagal muat → retry, bukan daftar kosong), `test/travel_api_pagination_test.dart` | Tidak diambil | PARTIAL | Struktur & error handling baik. Belum diuji dengan dua role/dua grup nyata; pembatasan izin murni server (tidak bisa dibuktikan dari repo FE). |
| A09 MFE-028 Penanganan SOS petugas (FE) | Tindakan memperbarui laporan terpilih & muncul di akun pelapor; gagal simpan tidak tampil selesai | `sos_pages.dart:225-283` (expected_status, 409 → reload, sukses hanya setelah server); `travel_api.dart:752-769` (PATCH `/sos/{id}/handling`) | `test/sos_handling_test.dart` (action+expected_status benar, 409 bukan sukses, resolve hanya dari acknowledged, resolved tanpa aksi) | Tidak diambil | PARTIAL | Sisi petugas sesuai AC. "Muncul pada akun pelapor" belum diuji end-to-end (butuh backend + 2 akun). |
| A10 MBE-016 Chat AI (BE) | Sama dengan A01 di sisi backend | Backend tidak ada di repo ini | — | — | BLOCKED | Repo mobile-only. Tidak ada bukti verifikasi RS256/audience/cakupan jawaban. |
| A11 MBE-021 Daftar/detail SOS penerima (BE) | Tidak bisa ambil laporan grup lain dengan mengganti referensi; daftar & detail menunjuk laporan sama | Backend tidak ada di repo | — | — | BLOCKED | — |
| A12 Desain alur penanganan SOS petugas (UI/UX) | Desain memproses/berhasil/gagal | Deliverable desain, bukan kode | — | Referensi PNG Sprint 4 hanya untuk chat | NOT TESTED | Bukan deliverable kode; jangan dinilai PASS dari implementasi. |
| A13 Desain Chat AI (UI/UX) | Jemaah kirim, baca hasil, lihat cara coba lagi saat gagal | Deliverable desain | — | — | NOT TESTED | Implementasi tidak menyediakan "cara mencoba lagi" (lihat A01/A03), tetapi tiket desain tetap tidak dinilai. |
| A14 Desain daftar/detail SOS petugas (UI/UX) | Petugas buka laporan & tracker, kenali usia/ketiadaan lokasi | Deliverable desain | — | — | NOT TESTED | — |
| A15 Desain eskalasi WhatsApp (UI/UX) | Jemaah buka kontak; paham pilihan bila kosong | Deliverable desain | — | — | NOT TESTED | — |
| A16 Desain konfirmasi & status SOS (UI/UX) | Membedakan tersimpan / ditanggapi / selesai | Deliverable desain | — | — | NOT TESTED | Implementasi jemaah justru tidak membedakan (A06/A07). |
| A17 Desain tracker + tombol SOS (UI/UX) | Baca lokasi sendiri; SOS membuka konfirmasi | Deliverable desain | — | — | NOT TESTED | Konfirmasi tidak ada di implementasi. |
| A18 MBE-017 WhatsApp Muthawwif (BE) | Kontak benar, tanpa auto-send, tanpa nomor rekaan | Backend tidak ada di repo | — | — | BLOCKED | Kontrak `GET /me/muthawwif/contact` diasumsikan, tidak diverifikasi. |
| A19 MBE-022 Pembaruan penanganan SOS (BE) | Hanya petugas berhak; perubahan terbaca pelapor | Backend tidak ada di repo | — | — | BLOCKED | — |
| A20 MBE-020 Penerimaan & penyimpanan SOS (BE) | Satu permintaan tersimpan sekali; GPS gagal tidak menghalangi & tidak bikin koordinat palsu | FE: `sos_intent.dart:110-140` (hasFix menolak 0,0; `location_unavailable_reason`); `travel_api.dart:506-516` | `test/sos_intent_test.dart`, `test/coordinate_format_test.dart` | — | BLOCKED | Sisi server tidak dapat diuji; sisi FE memenuhi pola kontrak. |
| A21 Reset/ubah password dalam aplikasi (Mobile BE) | User dapat melakukan reset password ketika sudah di dalam aplikasi | `lib/ui/profile_change_password_page.dart:52-105`; `travel_api.dart:586-604` | `test/profile_page_test.dart` ("validasi form dan berhasil memanggil PUT /me/password backend") | Probe: `evidence/qa/qa_probe_change_password_false_success.log` | FAIL | **False success**: `changePassword` menelan 5xx/timeout dan mengembalikan `'Password berhasil diubah.'` → layar sukses padahal sandi tidak berubah (dibuktikan probe). Akun Google-only tidak punya state khusus. |
| A22 MBE-023 Status SOS milik jemaah (BE) | Pelapor melihat status laporan yang benar; simpan ≠ ditanggapi | Backend tidak ada di repo | — | — | BLOCKED | — |

---

## B. Login Google (PRD §11.4)

| Ticket | AC | Implementation evidence | Test evidence | Runtime evidence | Verdict | Notes |
|---|---|---|---|---|---|---|
| GOOGLE-01 | Akun uji berhasil login di APK kandidat nyata sampai profil/role | `lib/ui/login_page.dart:139-183`; `google_auth_service.dart:49-111` | — | Tidak ada (perangkat tidak punya sesi/akun uji) | BLOCKED | Belum pernah dibuktikan berhasil. Lihat risiko `serverClientId` di bawah. |
| GOOGLE-02 | Cancel kembali ke login yang bisa dipakai, tanpa sesi palsu/spinner | `login_page.dart:146-153` (null → return), `finally` reset loading; service `google_auth_service.dart:104-105` | `test/google_auth_service_test.dart` (cancel → null), `test/google_auth_pages_test.dart` | — | PASS | Spinner berhenti, tidak ada sesi dibuat. |
| GOOGLE-03 | Offline/server/token invalid → state jelas & bisa dicoba lagi | Exception dipetakan ke pesan aman (`google_auth_service.dart:41-47,88-110`); `login_page.dart:172-181` | `test/google_token_exchange_test.dart` (network propagated, empty token tidak ke server) | — | PARTIAL | Pesan & re-enable tombol ada; tidak ada uji UI untuk 401/500 nyata. |
| GOOGLE-04 | Tap berulang tidak membuat proses/sesi ganda | `login_page.dart:140` guard `_isGoogleLoading`; `google_auth_service.dart:56` `_pending ??=` | Tidak ada test khusus double-tap | — | PASS | Terbukti dari kode (single-flight future). |
| GOOGLE-05 | Restart mengikuti kebijakan sesi; logout bersihkan sesi | Token disimpan via `AppStorage` (`api_client.dart:62-70`) | `test/rbac_auth_test.dart` (sebagian) | — | NOT TESTED | Belum diuji restart/logout pada perangkat. |
| GOOGLE-06 | Pindah akun tidak menampilkan chat/tracker/SOS akun lama | `AssistantPanel` state dibuat per route; `SosIntentStore` per `userId` (`sos_intent.dart:56-75`) | `test/sos_intent_test.dart` (intent akun A tidak dipakai akun B) | — | NOT TESTED | Isolasi intent SOS teruji; isolasi chat/tracker antar akun belum diuji end-to-end. |
| GOOGLE-07 | Verifikasi token tidak dilonggarkan (audience/expired/invalid ditolak) | Backend tidak ada di repo | — | — | BLOCKED | — |
| GOOGLE-08 | Build & sertifikat yang diuji dicatat | `android/app/build.gradle.kts:25-34` (keystore demo), `:49` release pakai keystore demo | — | `apksigner` tidak dijalankan di sesi ini | PARTIAL | Sertifikat kandidat belum dicatat di laporan ini; keystore + password ada di repo (risiko). |

### Risiko akar masalah Google yang konkret
`lib/services/google_auth_service.dart:35-37` memakai default
`782459815456-lh9l70kc3eqoblskg4gc67c6t6kg27dt.apps.googleusercontent.com`,
sedangkan dokumen proyek `docs/google-sign-in-android-local.md:29` menyatakan Web client
`405719934940-bel9ujgn18jgaiuhpivk17e9und4872a.apps.googleusercontent.com`.
Dua project number berbeda. CI (`.github/workflows/build-apk.yml`) **tidak** mengirim
`--dart-define=GOOGLE_SERVER_CLIENT_ID`, jadi setiap APK CI memakai default 782459815456.
Bila backend memverifikasi audience 405719934940, semua ID token APK CI akan ditolak
(401/422) meski pemilih akun Google berhasil tampil.

---

## C. Ubah sandi

| Ticket | AC | Implementation | Test | Runtime | Verdict | Notes |
|---|---|---|---|---|---|---|
| PWD-01 | Ubah sandi akun lokal berhasil & gagal sesuai kebijakan | `profile_change_password_page.dart:52-105` (validasi 8 char, konfirmasi); `travel_api.dart:586-604` | `test/profile_page_test.dart` (happy path + validasi) | Probe log: `changePassword` 500 → `'Password berhasil diubah.'` | FAIL | Kegagalan server 5xx/timeout dilaporkan sebagai sukses. Test hijau tidak menutup jalur ini. `verifyPasswordResetOtp` juga menerima OTP 6 digit apa pun saat server mati (`travel_api.dart:362-376`). |
| PWD-02 | Tidak bisa ubah akun lain; akun Google-only ditangani jujur | Endpoint `/me/password` memakai token aktif, tanpa parameter user id (`travel_api.dart:592-596`) | Tidak ada test lintas akun | — | PARTIAL | Tidak ada celah ganti akun dari klien. Akun Google-only tidak punya state/label khusus; permintaan `current_password` akan gagal generik. |

---

## D. Build & konfigurasi

| Ticket | AC | Evidence | Verdict | Notes |
|---|---|---|---|---|
| BUILD-01 | Build fixture terpisah dari integrasi; base URL benar; tanpa secret server | `assistant_api.dart:15` (`bool.fromEnvironment('AI_QA_FIXTURE')` default false) ✅; `.github/workflows/build-apk.yml:32-34` build release dengan `API_BASE_URL` **produksi**; `android/app/build.gradle.kts:25-34` keystore demo + password plaintext di repo; `AndroidManifest.xml:16` `usesCleartextTraffic="true"` | FAIL | Kompilasi sendiri **berhasil**: `flutter build apk --debug` (entrypoint default) → `√ Built ... app-debug.apk`, exit 0, 33,6 s. Masalahnya konfigurasi artefak: CI menunjuk produksi (PRD melarang fallback diam-diam ke produksi), signing memakai keystore demo yang kredensialnya di-commit, dan cleartext diizinkan. Fixture AI sendiri aman (default mati). |

---

## E. Matriks verifikasi minimum (PRD §15)

| ID | Skenario | Hasil | Bukti |
|---|---|---|---|
| UI-01 | Launcher maskot → satu route full-screen → close/minimize/reopen | **FAIL** — route full-screen & close OK; **minimize tidak ada**; launcher memakai `Icons.support_agent`, bukan maskot | `homepage_jemaah.dart:126`, `assistant_panel.dart:236-274` |
| UI-02 | S1: lima saran utuh & sesuai referensi | **PARTIAL** — teks & urutan 5 saran persis; gaya/komponen tidak sesuai (tanpa sparkle, border gelap, tanpa label, tanpa pill tanggal) | `evidence/qa/S1_current_impl_402x874.png` |
| UI-03 | S2 typing → S3 jawaban tanpa duplikasi | **PARTIAL** — alur benar & tidak duplikat; indikator spinner+teks, referensi 3 titik; bubble warna salah | `S2_current_impl_402x874.png`, `test/assistant_panel_test.dart:38` |
| UI-04 | S4/S5 paket/durasi + CTA | **FAIL** — CTA membuka katalog (benar), tetapi state S4 (9 checklist + CTA dalam bubble) dan S5 (penekanan durasi) tidak dirender sesuai frame; tidak ada follow-up chips | `assistant_panel.dart:347-472` |
| UI-05 | S6 pemandu & S7 manasik | **FAIL** — hanya teks bebas dari backend/fixture; tidak ada bagian awal tebal, sumber, atau follow-up sesuai frame | `assistant_api.dart:17-64` |
| UI-06 | Keyboard, teks panjang, scroll, safe area, font scale, layar kecil | **PARTIAL** — `resizeToAvoidBottomInset` + SafeArea + ListView (kode); composer-keyboard tidak terverifikasi di perangkat; `responsive_layout_test` menutup sebagian | `test/responsive_layout_test.dart` |
| UI-07 | Animasi maskot, reduce motion, lifecycle, alpha/rasio | **FAIL** — tidak ada maskot maupun animasi di kandidat; tidak ada ticker/lifecycle | `homepage_jemaah.dart:126` |
| AI-01 | answered/unknown/out_of_scope/unavailable | **PASS** | `test/assistant_service_test.dart` |
| AI-02 | 401/403/422/429/503/timeout/offline/invalid payload | **PARTIAL** — 422/503/timeout dipetakan; 429/Retry-After diabaikan; 401/403 jadi pesan generik | `assistant_api.dart:67-83`, `api_client.dart:171-198` |
| AI-03 | double send/retry/late response/logout | **PARTIAL** — double send & late response dijaga; **tidak ada kontrol retry**; reset saat logout tidak terpasang ke logout | `assistant_controller.dart:38-96` |
| AI-04 | Request/provider/log tanpa data terlarang | **PASS** — payload hanya `message`; tidak ada NIK/paspor/GPS/token | `assistant_api.dart:60-71` |
| WA-01 | kontak benar / kosong / belum ditugaskan / URL invalid | **PASS** (logika) | `test/assistant_service_test.dart`, `test/assistant_panel_test.dart:77` |
| WA-02 | WhatsApp terpasang/tidak, tanpa auto-send | **PARTIAL** — `opener` false → pesan "tidak bisa dibuka"; tidak ada fallback WhatsApp Web | `assistant_panel.dart:170-204` |
| SOS-01 | buka tracker/konfirmasi/cancel → nol POST | **FAIL** — tidak ada konfirmasi; buka tracker dapat auto-POST intent tertunda | `maps_page.dart:171-186, 895` |
| SOS-02 | satu konfirmasi, double tap, timeout→retry, satu intent | **PARTIAL** — idempotency & double-tap guard ada; tidak ada konfirmasi | `sos_intent.dart`, `maps_page.dart:451-460` |
| SOS-03 | GPS denied/disabled/timeout → laporan tanpa lokasi tetap terkirim | **PASS** (kode) — `hasFix` menolak 0,0, kirim `location_unavailable_reason` | `sos_intent.dart:113-140`, `test/sos_intent_test.dart` |
| SOS-04 | offline/gagal server tidak diklaim tersimpan | **FAIL** — UI tetap "✓ Terkirim"/"SOS aktif" setelah gagal | `maps_page.dart:455, 912-930` |
| SOS-05 | received/acknowledged/resolved dibedakan | **PASS** — label & penjelasan terpisah | `sos_pages.dart:7-31`, `test/sos_handling_test.dart` |
| SOS-06 | jemaah A tidak lihat/ubah laporan B | **BLOCKED** — ditegakkan server; tidak ada uji 2 akun | — |
| SOS-07 | petugas hanya grup berhak; detail/tracker ID benar; lokasi tua ditandai | **PARTIAL** — UI memakai ID laporan yang sama; pembatasan grup server-side belum diuji | `sos_pages.dart:35-199` |
| SOS-08 | acknowledge→resolve, konflik, gagal save, terbaca pelapor | **PARTIAL** — 3 dari 4 teruji; "terbaca pelapor" belum | `test/sos_handling_test.dart` |
| AUTH-01 | GOOGLE-01..08 | **BLOCKED** (GOOGLE-01, 05, 06, 07 belum) | lihat tabel B |
| AUTH-02 | Login alternatif tetap berfungsi | **NOT TESTED** — tidak dijalankan di perangkat | — |
| PWD-01/02 | lihat tabel C | **FAIL / PARTIAL** | probe log |
| BUILD-01 | lihat tabel D | **FAIL** | CI + gradle |

---

## Ringkasan verdict

| Verdict | Jumlah | Tiket |
|---|---|---|
| PASS | 3 | A04, GOOGLE-02, GOOGLE-04 |
| PARTIAL | 8 | A01, A03, A05, A08, A09, GOOGLE-03, GOOGLE-08, PWD-02 |
| FAIL | 6 tiket + 1 skenario | A02, A06, A07, A21, PWD-01, BUILD-01; ditambah UI-07 |
| BLOCKED | 8 | A10, A11, A18, A19, A20, A22, GOOGLE-01, GOOGLE-07 |
| NOT TESTED | 9 | A12–A17, GOOGLE-05, GOOGLE-06, AUTH-02 |

Kesimpulan: kandidat **belum memenuhi Definition of Done Sprint 4**. Fungsi inti AI/CTA/WhatsApp
dan sebagian SOS idempotency benar, tetapi AC visual S1–S7, kontrol ciutkan, konfirmasi SOS,
status SOS jemaah, perubahan sandi, dan build/CI belum lolos.
