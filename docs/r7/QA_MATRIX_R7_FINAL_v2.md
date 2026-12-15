# QA MATRIX R7 FINAL v2 — W-MATRIX2

Kandidat yang dinilai: **FE `bfc8e8a`** (`s4-r7`, merge W1–W4 + W-WIRE `fa5eb49` + W-FE2 `6e727bd`; worktree `feat/r7-matrix2`).
Pembanding: `docs/r7/QA_MATRIX_R7_FINAL.md` pada `0309cd8` (664 tes); baseline awal `docs/r7/QA_MATRIX_R7.md` pada `6aa7e0a` (567 tes). Detail regresi baseline: `docs/r7/REGRESSION_AUDIT_R7.md`. Hasil tes terbaru: `docs/r7/HASIL_TEST_R7.md`.

| Item | Nilai |
|---|---|
| Tanggal/jam audit | **15 Des 2026, 07:32–07:45 WIB** |
| Runner | Pi (audit kode, grep, Laravel) + hasil Flutter dari LUCIFER (Windows) pada `bfc8e8a`; `flutter` tidak terpasang di Pi |
| Flutter | 3.41.2 stable |
| `flutter analyze` | **exit 0** — `No issues found!` (run LUCIFER pada `bfc8e8a`) |
| `flutter test` penuh | **exit 0** — **687 lulus / 0 gagal / 0 skip** (run LUCIFER pada `bfc8e8a`; 664 → 687 karena +7 `r7_wire_test`, +9 `r7_fe14…`, +9 `r7_fe17…`, −2 `profile_page_test`) |
| Perangkat | **BLOCKED** — `adb devices` kosong di LUCIFER (06:54 WIB); tablet `192.168.110.143:5555` / `192.168.0.143:5555` timeout (beda subnet); tidak ada uji perangkat/APK pada audit ini |
| Backend QA | Pi `~/doa-ibuu` (`c833373`), PHP 8.4.21, PHPUnit 12.5.30, sqlite `:memory:`: `MidtransPaymentTest\|MobilePaymentFavoriteTest` → **11 tes, 10 PASS, 1 ERROR** (`GD extension is not installed` pada `MobilePaymentFavoriteTest::test_payment_proof_flow_with_admin_verification` — lingkungan Pi, bukan kode). Endpoint AI/SOS/webhook live tidak diuji → baris BE terkait tetap **BLOCKED** |
| Log/artefak | `docs/r7/HASIL_TEST_R7.md` |

Status: **PASS** (bukti otomatis/kode memenuhi kriteria pada tingkat yang diuji) · **PARTIAL** (sebagian terbukti) · **FAIL** (kode/tes menyimpang) · **BLOCKED** (butuh perangkat/backend/lingkungan yang tidak tersedia) · **NOT TESTED** (belum ada bukti).
Semua PASS di bawah adalah **bukti unit/widget test atau audit kode** pada `bfc8e8a`, bukan uji perangkat/live. Uji perangkat tetap **BLOCKED** (adb tablet timeout / beda subnet).

---

## A. Skenario Pembayaran & Checkout (P01–P10)

| ID | Kriteria (ringkas) | Status | Bukti (tes/file/commit) | Catatan |
|---|---|---|---|---|
| P01 | Data paket/jadwal/kamar/peserta bertahan; 4 langkah nyata; bebas overflow | **PARTIAL** | `lib/ui/booking_form_page.dart:43,1028-1038` (4 body: Data Diri/Detail/Konfirmasi/Pembayaran); `test/booking_checkout_r7_test.dart` (16): "empat langkah nyata dan Ubah mempertahankan input", "Step 4 mendelegasikan pembayaran ke OrderPaymentDialog"; `test/booking_flow_test.dart` (6) Step 1–2 | Overflow langkah 1 diuji 5 ukuran (`test/responsive_layout_test.dart`, 7 tes); langkah 2–4 hanya diuji pada viewport 1080×2400 (`booking_checkout_r7_test.dart:190-196`) → bebas overflow 360 dp langkah 2–4 belum terbukti |
| P02 | Validasi kota/NIK/WA +62/syarat/kuota; dua ketukan = satu booking; ID server sama di Tiket | **PASS** | `test/booking_flow_test.dart`: "Step 1 validasi data diri, kota wajib, dan WhatsApp dinormalisasi" (+62→08, NIK 16 digit); `test/booking_checkout_r7_test.dart`: "kota wajib dari input; tidak ada default Jakarta", "kuota jadwal penuh/kurang memblokir Step 2", "dua ketukan cepat hanya mengirim satu POST dan memakai data.id", "422 tampil per field…"; `lib/ui/booking_form_page.dart:345-475,576-596`; `test/booking_flow_test.dart` syarat belum dicentang → 0 POST | Handoff ID server→Tiket via `initialTicketId` (`booking_form_page.dart:316`, `ticket_page.dart:65,176`; `ticket_page_test.dart` memakai `initialTicketId`) |
| P03 | Kombinasi flag manual/online 00/01/10/11, QRIS saja/bank saja, konfigurasi gagal | **PARTIAL** | `test/payment_models_rules_test.dart` (13): "membaca flag online dan manual secara independen" (online-only, manual-only, none); `test/payment_manual_test.dart` (40 deklarasi): dialog online+manual, bank-only, tanpa metode; `test/booking_checkout_r7_test.dart` Step 3 memanggil `/payment-info` (`paymentInfoCalls == 1`) | Tidak ada satu tes UI untuk keempat kombinasi flag sekaligus; "perubahan config" tidak diuji |
| P04 | DP kosong/2 peserta/melebihi sisa/lunas/pelunasan; contoh Rp70 jt; batas QRIS | **PASS** | `test/booking_checkout_r7_test.dart`: "DP hanya muncul bila down_payment.amount_per_person > 0", "DP mengikuti nominal server, bukan 30% / Rp10 juta tetap", "DP 2 peserta memakai Rp20 juta dan DP >= total tidak ditawarkan"; `test/payment_models_rules_test.dart`: "contoh PRD: tagihan 70 juta, DP 5 juta x 2 = 10 juta", "batas QRIS…"; `test/payment_manual_test.dart`: "QRIS di atas Rp10.000.000 dinonaktifkan…"; `test/ticket_page_test.dart`: "Lunasi Sisa"/"Lunas" | Pelunasan memakai `purpose=remaining` di `order_payment_dialog.dart:143-148`; tidak ada tes HTTP khusus `purpose=remaining` (API hanya tes `dp`/`full`) |
| P05 | QRIS asli dari unggahan sah, terbuka URL, dapat dipindai, gambar rusak/host mati/salah merchant; QRIS manual tidak panggil Snap | **PARTIAL** | `test/payment_manual_test.dart`: "URL QRIS relatif/kosong ditolak, merchant hanya dari data server", "menampilkan kode, nominal, salin nominal, merchant, QR contain tanpa crop, perbesar, petunjuk", "gambar gagal dimuat: Coba Lagi…", "memilih QRIS lalu Bayar Sekarang membuka Pembayaran QRIS tanpa memanggil Snap"; `lib/ui/payment_manual/qris_payment_page.dart` | Tidak ada bukti aset unggahan sah/hash, pindai QR nyata, atau host mati di perangkat (BLOCKED) |
| P06 | Bukti QRIS & transfer, validasi berkas, batal, timeout, pending, rejected, verified sebagian/lunas; bukti kedua diblokir saat pending | **PARTIAL** | `test/payment_manual_test.dart`: "berkas >10.240 KB / tipe salah ditolak, batal pilih mempertahankan berkas", "tanggal terisi hari ini, bisa diedit…", "pratinjau, ganti, hapus, lalu kirim multipart QRIS tanpa bank_name", "201 pending bukan lunas…", "riwayat rejected… kirim ulang", "riwayat verified…", "bukti pending di riwayat menahan pembayaran baru", "422…", "503…", "submit ganda dicegah…"; `lib/ui/payment_manual/manual_payment_form.dart:439-449` | Timeout manual tidak punya tes widget khusus (hanya mapping error); uji unggah di perangkat BLOCKED |
| P07 | Snap Sandbox: order baru/aktif, tutup browser, resume, restart, Cek Status; VA nol awal; satu order aktif | **PARTIAL** | `test/online_payment_contract_test.dart` (19): "201 baru vs 200 dipakai ulang; body hanya purpose", "POST timeout direkonsiliasi sebelum percobaan berikutnya", "permintaan bersamaan… digabung"; `test/midtrans_redirect_test.dart` (6); `test/r7_wire_test.dart` (7): "layar Tiket memanggil syncOnlinePayment; synced=false mempertahankan status + Cek Lagi", "kartu pembayaran merender VA/kode bayar apa adanya dan tombol Salin", "Lanjutkan pembayaran memakai redirect_url billing yang tervalidasi tanpa POST"; `lib/ui/ticket_page.dart:136-330,640-657,713-750,2230-2380` | "Cek Status" kini memanggil `syncOnlinePayment` (GET `/me/online-payments/{order_id}`) lalu memuat ulang; VA/kode dirender + Salin; "Lanjutkan pembayaran" memakai `redirect_url` tanpa POST; Sandbox perangkat/restart belum diuji |
| P08 | Order paid DP `partially_paid`, pelunasan `remaining`, expired/failed/cancelled/refunded, `synced=false`, 422, 503; uji terkontrol | **PARTIAL** | `test/payment_models_rules_test.dart`: "status label dari server dipakai dan status tak dikenal ditangani", "membedakan harga belum ditetapkan dari sisa nol/lunas", "membaca `open_online_payment`…"; `test/online_payment_contract_test.dart`: 422 (lunas/DP tak tersedia/bukti pending), 503, 401/403/404/429, timeout, `synced=false`, rekonsiliasi; `test/r7_wire_test.dart`: `synced=false` mempertahankan status + "Cek Lagi", status final menyembunyikan VA | UI kini menangani `synced=false` dan status final; belum ada tes terkontrol ujung-ke-ujung untuk semua transisi status; BE hanya unit test Laravel terbatas (lihat HASIL_TEST_R7) |
| P09 | Keluar pembayaran mempertahankan booking; cancel sah panggil server setelah konfirmasi; akun lain ditolak; e-tiket data resmi | **PARTIAL** | `test/booking_checkout_r7_test.dart`: "Step 4 mendelegasikan pembayaran ke OrderPaymentDialog" (tutup dialog → tetap di Bayar Sekarang, 1 POST); `test/ticket_page_test.dart` (14): "konfirmasi mengirim satu POST lalu memuat ulang daftar", "422…", "timeout…", "ganti akun membersihkan tiket akun lama…", "QR hanya dari qr_token server…", "riwayat order…"; `lib/ui/booking_form_page.dart:920-950` dialog "Batalkan Pembayaran? / Bayar Nanti" | Jalur "Bayar Nanti" (keluar checkout) hanya audit kode, belum ada tes widget; penolakan 422 akun lain di server tidak diuji (BE BLOCKED) |
| P10 | Bandingkan perangkat vs PNG 402×874; 360 dp & layar besar/teks besar; keyboard, nominal panjang, safe area, QR; screenshot berdampingan | **BLOCKED** | `test/responsive_layout_test.dart` 7 tes, `test/ui_polish_test.dart` 16 tes lulus; `adb devices` kosong (LUCIFER, 06:54 WIB) | Tidak ada screenshot perangkat kandidat `bfc8e8a`; tablet timeout |

---

## B. Midtrans (MT-01–MT-10)

| ID | Kriteria (ringkas) | Status | Bukti (tes/file/commit) | Catatan |
|---|---|---|---|---|
| MT-01 | FE/BE sinkron + SHA; Sandbox terverifikasi tanpa kredensial di app/laporan; 4 kombinasi flag | **PARTIAL** | `test/payment_models_rules_test.dart`: flag online/manual independen; `lib/services/midtrans_redirect.dart:21-49`; `test/midtrans_redirect_test.dart` 6 tes; tidak ada `serverKey`/`clientKey` nyata di `lib/` (hanya field model `payment_models.dart`); Laravel `MidtransPaymentTest` 5/5 lulus di Pi (client key only, signature SHA512 via notification, DP→remaining, access rules, cancel blocked) | BE SHA diuji unit test Laravel, bukan live/Sandbox; 4 kombinasi UI belum lengkap; kredensial tidak ditulis di laporan ini |
| MT-02 | "Bayar Online" sesuai akses/flag; halaman tiruan dihapus; redirect resmi WebView/Custom Tab; URL invalid ditolak | **PARTIAL** | Halaman tiruan `profile_card_payment_page.dart`, `profile_paypal_page.dart`, `profile_digital_payment_page.dart` sudah dihapus (tidak ada di `lib/ui/`, grep kosong); menu Pembayaran `profile_page.dart:447-467` → `ProfileBankTransferQrisPage`; `test/profile_page_test.dart` (14): "…tanpa halaman pembayaran tiruan", "menu Pembayaran hanya membuka informasi transfer bank/QRIS resmi"; opsi online hanya bila `online_payment_available` (`payment_manual_test.dart:613-632`, `r7_wire_test.dart:303-322`); URL invalid ditolak: `test/midtrans_redirect_test.dart` + `travel_api.dart:901-906`; redirect masih `launchUrl(..., LaunchMode.externalApplication)` (`order_payment_dialog.dart:201`, `ticket_page.dart:741`) | Halaman tiruan sudah terhapus; sisa gap: redirect resmi Snap dibuka via browser eksternal, bukan WebView/Custom Tab; verifikasi perangkat BLOCKED |
| MT-03 | Body `full`/`dp`/`remaining` benar, nominal dari server; DP null → tanpa opsi DP | **PASS** | `test/online_payment_contract_test.dart`: "201 baru vs 200 dipakai ulang; body hanya purpose" (`{'purpose':'dp'}`, tanpa amount), "menolak purpose tak dikenal tanpa memanggil HTTP" (`full, dp, atau remaining`), "422 … DP tak tersedia"; `test/r7_wire_test.dart`: "dialog pembayaran mengirim purpose dp dengan nominal DP server" (`{'purpose':'dp'}`), "nominal DP dibatasi sisa tagihan bila DP x peserta melebihi sisa", "tanpa down_payment.amount_per_person dialog tidak menawarkan DP" → `{'purpose':'full'}`; `order_payment_dialog.dart:139-180`; `lib/services/travel_api.dart:734-853`; `test/booking_checkout_r7_test.dart`: DP null → hanya `full` | `purpose=remaining` dipilih untuk `partially_paid` (`order_payment_dialog.dart:173`) — bukti audit kode, belum ada tes HTTP/UI khusus `remaining`; DP kini terkirim dari UI |
| MT-04 | Klik berulang, 201, 200 reuse, timeout, restart tanpa transaksi ganda; "Lanjutkan pembayaran" pakai order aktif | **PARTIAL** | `test/online_payment_contract_test.dart`: 201 vs 200 reuse, timeout reconcile, permintaan bersamaan digabung, akun lama diabaikan; `lib/ui/widgets/order_payment_dialog.dart:128-179` (`_busy`); `lib/ui/ticket_page.dart:581-607,713-750` "Lanjutkan pembayaran" dari `open_online_payment` memakai `redirect_url` tanpa POST; `test/r7_wire_test.dart`: "Lanjutkan pembayaran memakai redirect_url billing yang tervalidasi tanpa POST" (0 POST); `test/midtrans_redirect_test.dart` | Restart aplikasi & Cek Status live belum diuji; UI belum membedakan hasil 200 reuse vs 201 |
| MT-05 | Kembali dari checkout / buka Tiket → GET status + refresh billing; respons bersamaan; logout memisahkan order | **PASS** | `lib/ui/ticket_page.dart:79-83` (resume), `136-330` (`_loadTickets` → `_syncOpenOnlinePayments`), `640-657` (Cek Status); `test/r7_wire_test.dart`: buka Tiket → sync 1x, Cek Status → 2x, resume → 3x, Cek Lagi → 4x, `synced=false` mempertahankan status + pesan, 0 POST; `test/online_payment_contract_test.dart`: "permintaan bersamaan untuk order yang sama digabung", "hasil dari akun lama diabaikan saat token berubah", "GET /me/bookings/{id}/online-payments…"; refresh billing via `_loadTickets(syncOnlinePayments: false)` saat status berubah/final (`ticket_page.dart:310-325`) | Level widget/unit; live Sandbox/restart perangkat BLOCKED; refresh billing setelah status berubah = audit kode |
| MT-06 | Label & tindakan enam status order; DP sukses bukan lunas; pelunasan/expired/batal/gagal/refund dibedakan | **PARTIAL** | `test/payment_models_rules_test.dart`: "status label dari server dipakai…" (enam status + unknown), billing partially_paid/lunas; `test/payment_manual_test.dart`: "201 pending bukan lunas…"; `test/ticket_page_test.dart`: "menampilkan status, tiket, dan billing dari server", "waktu bayar hanya tampil bila server mengirim paid_at"; `lib/ui/ticket_page.dart:2260-2300` merender `displayStatusLabel` server + catatan final; `test/r7_wire_test.dart` (expired): "status final menghentikan instruksi dan menyembunyikan VA" | UI kini merender label server dan memperlakukan status final (expired diuji widget); status paid/failed/cancelled/refunded individual hanya model/audit; belum ada uji terkontrol ujung-ke-ujung |
| MT-07 | VA, bank, kode alternatif, salin, nol awal, rincian kosong; tanpa VA rekaan/bocor | **PASS** | `test/payment_models_rules_test.dart`: "nomor VA dan kode bayar dibaca sebagai string dengan nol di depan utuh", "payment_details berbentuk string JSON tetap diurai", "payment_details kosong/null menghasilkan daftar kosong"; `test/r7_wire_test.dart`: "kartu pembayaran merender VA/kode bayar apa adanya dan tombol Salin" (VA BCA/MANDIRI/Permata, Kode Biller, Bill Key, Kode Pembayaran, Store; Salin = nilai persis via clipboard mock; 0 POST), "status final menghentikan instruksi dan menyembunyikan VA"; `lib/models/payment_models.dart:413-480`; `lib/ui/ticket_page.dart:2230-2440` | Level widget/unit; pindai/tampilan perangkat BLOCKED; hanya `detailRows` dari server (tanpa VA rekaan) |
| MT-08 | 422, 503, `synced=false`, jaringan, akses → pesan aman & pemulihan; tanpa sukses palsu | **PASS** | `test/online_payment_contract_test.dart`: "422 sudah lunas, harga belum ada, DP tak tersedia, bukti pending", "503 memakai pesan baku layanan pembayaran", "401/403/404/429 ditangani terpisah…", "timeout dan koneksi putus tidak menghasilkan sukses palsu", "5xx lain tidak dianggap sukses", "synced=false di envelope terluar dipertahankan…", "sync 403 juga dipetakan ke forbidden"; `test/payment_manual_test.dart`: "422…", "503…"; `test/r7_wire_test.dart`: `synced=false` → status dipertahankan + "Status terbaru belum dapat diperiksa" + tombol "Cek Lagi" (sync ulang, 0 POST); `lib/ui/payment_manual/payment_manual_core.dart:398-427` `manualPaymentErrorMessage`; `order_payment_dialog.dart:205-222` menangkap error aman | Level unit/widget; live perangkat/backend BLOCKED |
| MT-09 | Bukti manual pending, transaksi online terbuka, pembatalan booking, pembayaran sebagian konsisten; alur manual saat diizinkan server | **PARTIAL** | `test/payment_manual_test.dart`: "bukti pending di riwayat menahan pembayaran baru", "riwayat pending memblokir form…"; `test/ticket_page_test.dart`: "tombol batal disembunyikan saat masih ada pembayaran online", "can_cancel=false…", billing `partially_paid`; `lib/ui/ticket_page.dart:2119-2134,615-635` | Tidak ada tes terkontrol yang menghubungkan pending manual + order online terbuka + pembatalan + pelunasan sekaligus; koordinasi penuh belum terbukti |
| MT-10 | Tes Flutter & Laravel, checkout Sandbox perangkat, sinkron status, notifikasi backend dicatat terpisah; ulang pasca-integrasi | **PARTIAL** | Flutter: `flutter test` **687/687 lulus** pada `bfc8e8a` (LUCIFER), `flutter analyze` bersih; Laravel Pi: `MidtransPaymentTest\|MobilePaymentFavoriteTest` **11 tes: 10 PASS, 1 ERROR** (GD tidak terpasang); Sandbox perangkat: BLOCKED (`adb devices` kosong, tablet timeout/beda subnet); webhook eksternal & transaksi nyata tidak diuji | Detail di `docs/r7/HASIL_TEST_R7.md`; 1 ERROR = lingkungan Pi (GD), bukan kegagalan kode; uji ulang setelah `php-gd` dipasang belum dilakukan |

---

## C. Pekerjaan Mobile (FE-01–FE-18)

| ID | Kriteria (ringkas) | Status | Bukti (tes/file/commit) | Catatan |
|---|---|---|---|---|
| FE-01 | Transfer/QRIS dari `/payment-info`; flag false, bank saja, QRIS saja, keduanya, gagal, perubahan config | **PARTIAL** | `test/payment_manual_test.dart`: "rekening lengkap + salin nol depan, QRIS terpisah dari flag manual", "manual false meski objek qris ada: QRIS tidak ditampilkan", "QRIS tampil BoxFit.contain dan gambar gagal punya Coba Lagi", "opsi dimuat dari API: manual true karena bank saja → kanal pindah ke bank"; `lib/ui/profile_bank_transfer_qris_page.dart:34-58,96-140` | "Perubahan config" saat halaman terbuka (selain tarik-refresh manual) tidak diuji; failure state halaman profil hanya audit kode |
| FE-02 | Halaman tiruan Kartu, PayPal, Dompet Digital dihapus; metode online hanya checkout resmi | **PASS** | `lib/ui/profile_card_payment_page.dart`, `lib/ui/profile_paypal_page.dart`, `lib/ui/profile_digital_payment_page.dart` dihapus total pada `6e727bd` (tidak ada di `lib/ui/`, grep referensi kosong); `lib/ui/profile_page.dart:6,447-467` hanya impor `profile_bank_transfer_qris_page.dart`; menu Pembayaran → `ProfileBankTransferQrisPage`; `test/profile_page_test.dart` (14): "menampilkan … tanpa halaman pembayaran tiruan" (tidak ada Digital Payment/PayPal/Kartu Kredit/Debit), "menu Pembayaran hanya membuka informasi transfer bank/QRIS resmi" | Level widget/audit; smoke perangkat BLOCKED |
| FE-03 | Bukti transfer valid → pending; berkas rusak/oversize ditolak; status hanya dari server | **PASS** | `test/payment_manual_test.dart`: "berkas >10.240 KB / tipe salah ditolak…", "201 pending bukan lunas, menampilkan status menunggu & riwayat pending", "422…", "503…", "riwayat rejected…", "riwayat verified…", "pratinjau, ganti, hapus, lalu kirim multipart QRIS tanpa bank_name"; `lib/services/travel_api.dart:979-1007`; `test/ticket_page_test.dart` reload server | Level widget/unit; unggah nyata perangkat BLOCKED |
| FE-04 | Status/rincian tiket = booking server setelah refresh, restart, pindah akun; tanpa tiket lokal confirmed | **PARTIAL** | `test/ticket_page_test.dart`: "menampilkan status, tiket, dan billing dari server", "tanpa sesi tidak menampilkan seed tiket lokal", "ganti akun membersihkan tiket akun lama lalu memuat akun baru", reload setelah batal/422/timeout; `lib/ui/ticket_page.dart:65-130` | Restart aplikasi di perangkat belum diuji; lifecycle resume hanya audit kode |
| FE-05 | Batalkan hanya `can_cancel=true` tanpa transaksi online terbuka; dialog, 422, sinkron ulang | **PASS** | `test/ticket_page_test.dart`: "tombol batal disembunyikan saat masih ada pembayaran online", "can_cancel=false menyembunyikan tombol batal", "konfirmasi mengirim satu POST lalu memuat ulang daftar", "422 menampilkan pesan aman dan menyinkronkan ulang", "timeout tidak mengklaim sukses dan memuat ulang data"; `lib/ui/ticket_page.dart:391-515` | — |
| FE-06 | QR resmi didekode sesuai token sintetis server uji; tanpa token QR tidak muncul | **PARTIAL** | `test/ticket_page_test.dart`: "QR hanya dari qr_token server untuk status booked" (cek `qrToken` & key QR), "QR disembunyikan bila belum booked atau token null"; `lib/ui/eticket_view_page.dart` `QrImageView(data: qrToken)` | Tidak ada tes decode/pindai QR nyata; perangkat BLOCKED |
| FE-07 | Favorit tersimpan antarhalaman per akun; bagikan buka share sheet dengan `share_url`/`share_text` resmi tanpa duplikasi | **PASS** | `test/package_share_favorite_test.dart` (3): "bagikan memakai share_url dan share_text dari backend" (teks persis `share_text`, tanpa snackbar clipboard), "bagikan tanpa share_url/share_text menampilkan pesan aman", "favorit memakai /me/favorites dan mengikuti akun aktif" (PUT/DELETE, ganti akun → status favorit hilang); `lib/services/share_service.dart` (`share_plus`), `lib/ui/package_detail_page.dart:150-184` | E-tiket kini tidak menampilkan tombol Bagikan/Unduh palsu (dites); favorit UI hanya di PackageDetailPage, tersimpan via server `/me/favorites` |
| FE-08 | DP hanya tampil bila `down_payment` valid; nominal/label cicilan dari config; bukan 30%/Rp10 jt | **PARTIAL** | `test/booking_checkout_r7_test.dart`: DP null → tidak ada opsi, DP dari server (5jt×2, 10jt×2, >=total tidak ditawarkan), payload `payment_type` sesuai; `lib/ui/booking_form_page.dart:253-280` | `installment` hanya di-parse `payment_models.dart`; tidak ada rendering label cicilan di `lib/ui/` (grep `installment` UI kosong) |
| FE-09 | Empat field booking terkirim terpisah; kota wajib dari input sah tanpa Jakarta otomatis | **PASS** | `test/booking_checkout_r7_test.dart`: "mengirim identitas sebagai field terpisah tanpa special_requests" (`nik`, `passport_number`, `birth_date`, tanpa `special_requests`/`preferred_date`), "terms_accepted default false…", "kota wajib dari input; tidak ada default Jakarta", "kota dapat diisi dari profil sah…"; `lib/ui/booking_form_page.dart:576-596`; `lib/models/models.dart` BookingRequest | — |
| FE-10 | OTP salah, offline, 5xx tidak menghasilkan token/sukses; verifikasi sah aktifkan reset | **PARTIAL** | `test/forgot_password_flow_test.dart` (4): request/verify-otp/reset + alur 5 langkah; `lib/services/travel_api.dart:412-430` melempar bila `reset_token` kosong | Tidak ada tes OTP salah/offline/5xx; tidak ada perubahan pada `bfc8e8a` |
| FE-11 | Enam status AI terbaca; `redacted` List kategori; penolakan/eskalasi/sesi gagal tanpa bubble palsu | **PASS** | `test/assistant_service_test.dart` (33), `test/assistant_panel_test.dart` (18), `test/s4_b6_b7_test.dart` (28); kode `lib/services/assistant_api.dart`, `lib/ui/assistant/` tidak berubah | Level unit/widget; AI live tidak diuji |
| FE-12 | UUID acak beda per intent baru; retry key+payload sama; `sos_intent_test.dart` hijau | **PASS** | `test/sos_intent_test.dart` (15), `test/s4_b6_b7_test.dart` (28); `lib/services/sos_intent.dart` | — |
| FE-13 | Kegagalan request terlihat, bisa dicoba lagi, dibedakan dari data kosong | **PARTIAL** | `test/homepage_jemaah_test.dart`, `test/jemaah_sos_status_test.dart` (6), `test/sos_handling_test.dart` (13); `test/maps_page_test.dart` (9) | `lib/services/travel_api.dart:443-471` `me()` menelan error → `currentUser`; `myMuthawwif()` catch → null (bukan 404); tidak berubah sejak baseline |
| FE-14 | Edit nama tunduk `name_change.allowed`; pesan aman bebas exception mentah | **PASS** | `lib/core/name_change_policy.dart` (`allowed` hanya bool `true`; `available_at`; pesan tanggal aman); `lib/ui/profile_account_info_page.dart:596-650` (hanya field nama dinonaktifkan, field lain aktif); `test/r7_fe14_name_change_session_test.dart` (9): `allowed=true/false`, `allowed=false` menonaktifkan hanya nama + tanggal 14 Januari 2027, field hilang/string dianggap terkunci, `allowed=true` → PATCH `/me/profile` lalu mengunci lagi dari respons, gagal simpan 5xx tanpa SQLSTATE/trace, gagal muat profil tetap mengunci; 403 `account_inactive` terpusat: `lib/core/api_client.dart:292-306`, `lib/core/auth_session.dart` (hapus token/data, `RootNavigation` → LoginPage dengan pesan server) dites di file yang sama; `_safeSaveError` (`profile_account_info_page.dart:146-162`) & `_safeUploadError` (`jemaah_services_pages.dart:686-711`) | Dua layar lain (`JemaahProfileDetailPage`, `VisaDeparturePage` — `jemaah_services_pages.dart:248,420`) masih menampilkan `e.toString()` saat gagal muat (di luar jalur edit nama/unggah yang diuji); perangkat BLOCKED |
| FE-15 | Beranda muthawwif menampilkan seluruh grup yang diizinkan; detail grup kedua data benar | **PARTIAL** | `test/muthawwif_group_selection_test.dart` (4), `test/muthawwif_flow_test.dart` (11) | Tidak ada uji akun muthawwif live dengan >1 grup (perangkat/BE BLOCKED) |
| FE-16 | Kalender memakai `departure_groups`; tombol layer mengubah peta atau disembunyikan | **PASS** | `lib/ui/booking_form_page.dart:1496-1500` tombol `Lihat Kalender` → `_showDepartureCalendarSheet` (`:2243-2349`), sheet memakai `widget.package.departureGroups`, pilih grup menutup sheet; layer: `test/map_controls_visibility_test.dart` (5) lulus | Bukti kalender = audit kode; belum ada tes widget khusus kalender |
| FE-17 | Kamera & file picker berjalan; izin ditolak, batal, ambil ulang, gagal unggah teruji | **PASS** | `pubspec.yaml:47` `image_picker: ^1.2.1`; `android/app/src/main/AndroidManifest.xml:4` izin CAMERA; `ios/Runner/Info.plist:29` `NSCameraUsageDescription`; `lib/services/document_capture_service.dart` (izin diminta saat Ambil Foto, kamera via `image_picker`, file picker tetap ada); `lib/ui/widgets/document_photo_preview_page.dart`; `lib/ui/jemaah_services_pages.dart:541-716` (sheet Ambil Foto/Pilih dari Berkas, izin ditolak/permanen → Buka Pengaturan, batal, pratinjau, ambil ulang, unggah hanya setelah konfirmasi, batas 10 MB, pesan aman); `test/r7_fe17_document_camera_test.dart` (9): izin tidak diminta saat halaman dibuka, alur kamera → pratinjau → unggah, Ambil Ulang hanya unggah foto terakhir, izin ditolak, izin permanen + Buka Pengaturan, kamera batal, batal pratinjau, Pilih dari Berkas tanpa izin kamera, >10 MB, gagal unggah 5xx pesan aman | Widget test memakai `DocumentCaptureService` yang di-inject; plugin native (`image_picker`/`permission_handler`) dan kamera nyata belum diuji di perangkat — BLOCKED |
| FE-18 | Dua file login lama dihapus; admin/muthawwif tetap lewat autentikasi & cek role | **PASS** | `lib/ui/` hanya `login_page.dart` & `register_page.dart`; `test/rbac_auth_test.dart` (10) lulus; `test/admin_profile_flow_test.dart` (6) | Level widget; login perangkat BLOCKED |

---

## D. 33 AC Sprint 4 (A01–A22)

| ID | Kriteria (ringkas) | Status | Bukti (tes/file/commit) | Catatan |
|---|---|---|---|---|
| A01 | Chat AI (FE): jawaban dalam cakupan; dokumen sensitif tidak dikirim; akses profil tunggu kebijakan | **PARTIAL** | `test/assistant_service_test.dart` (33): payload hanya `message`; status answered/unknown/out_of_scope/refused; `lib/ui/assistant/` | Cakupan live/penolakan provider tidak diuji; tidak berubah |
| A02 | Panel awal & saran AI: launcher, ciutkan & tutup, sapaan, 5 saran, keyboard, screenshot | **PARTIAL** | `test/assistant_ui_spec_test.dart` (9), `test/assistant_panel_test.dart` (18); `test/qa_render_test.dart` (7) | Tidak ada kontrol ciutkan — `lib/ui/assistant/assistant_panel.dart:512-529` hanya tooltip Kembali/Tutup; screenshot perangkat commit ini tidak ada |
| A03 | Percakapan & CTA Lihat Paket: bubble/typing/CTA/kartu paket/scroll; screenshot | **PARTIAL** | `test/assistant_ui_spec_test.dart` (9), `test/assistant_panel_test.dart` (18) | Screenshot perangkat `bfc8e8a` tidak tersedia (BLOCKED) |
| A04 | Eskalasi WhatsApp (FE): kontak benar tanpa auto-send; tanpa nomor karangan | **PASS** | `test/assistant_service_test.dart` (33), `test/assistant_panel_test.dart` (18), `test/s4_b6_b7_test.dart` (28); `lib/models/muthawwif_contact_info.dart` | Level unit/widget; kontak live per akun tidak diuji |
| A05 | Tracker + tombol SOS: data akun sendiri & waktu benar; SOS terlihat; tidak auto-kirim | **PASS** | `test/tracker_result_test.dart` (15), `test/tracker_fetch_status_test.dart` (5), `test/maps_tracker_states_test.dart` (7), `test/f3_location_state_test.dart` (8), `test/maps_page_test.dart` (9) | Perangkat BLOCKED |
| A06 | Konfirmasi & kirim SOS: satu permintaan tertelusur; gagal jaringan bukan sukses; bisa coba lagi | **PASS** | `test/sos_confirm_test.dart` (5), `test/sos_intent_test.dart` (15), `test/maps_page_test.dart` (9) | Perangkat BLOCKED |
| A07 | Status kirim/tangani SOS jemaah: tidak klaim sebelum update sah; hanya SOS sendiri | **PASS** | `test/jemaah_sos_status_test.dart` (6), `test/s4_b6_b7_test.dart` (28); `lib/ui/sos/sos_pages.dart` | Perangkat BLOCKED; tidak berubah |
| A08 | Daftar & detail SOS petugas: laporan benar; lokasi kosong/usia; data luar izin tidak tampil | **PARTIAL** | `test/sos_handling_test.dart` (13), `test/sos_list_pagination_test.dart` (5), `test/travel_api_pagination_test.dart` (7) | Pembatasan izin sesungguhnya di server; tidak ada uji dua role/grup live |
| A09 | Penanganan SOS petugas: aksi perbarui laporan & muncul di pelapor; gagal simpan bukan selesai | **PARTIAL** | `test/sos_handling_test.dart` (13), `test/s4_b6_b7_test.dart` (28) | "Muncul di akun pelapor" end-to-end belum diuji (BE/device BLOCKED) |
| A10 | Chat AI (BE) | **BLOCKED** | — | Tidak ada eksekusi tes/endpoint BE berizin pada R7 |
| A11 | Daftar/detail SOS penerima (BE): isolasi grup; konsisten | **BLOCKED** | — | Sama; `/up` 200 tetapi tidak ada uji perilaku |
| A12 | Desain alur penanganan SOS (UI/UX) | **NOT TESTED** | — | Deliverable desain tidak ada di repo |
| A13 | Desain Chat AI (UI/UX) | **NOT TESTED** | — | Deliverable desain tidak ada di repo |
| A14 | Desain daftar/detail SOS petugas (UI/UX) | **NOT TESTED** | — | Deliverable desain tidak ada di repo |
| A15 | Desain eskalasi WhatsApp (UI/UX) | **NOT TESTED** | — | Deliverable desain tidak ada di repo |
| A16 | Desain konfirmasi & status SOS (UI/UX) | **NOT TESTED** | — | Deliverable desain tidak ada di repo |
| A17 | Desain tracker + tombol SOS (UI/UX) | **NOT TESTED** | — | Deliverable desain tidak ada di repo |
| A18 | Eskalasi WhatsApp (BE): kontak benar tanpa auto-send; tanpa nomor karangan | **BLOCKED** | — | Endpoint kontak BE tidak diuji live |
| A19 | Pembaruan penanganan SOS (BE): hak petugas; tercatat & terbaca pelapor | **BLOCKED** | — | Tidak ada tes BE dijalankan |
| A20 | Penerimaan & penyimpanan SOS (BE): satu permintaan tersimpan sekali; GPS gagal tidak halangi | **BLOCKED** | Sisi klien: `test/sos_intent_test.dart` (15) lulus | Sisi server tidak diuji |
| A21 | Reset/ubah sandi dalam aplikasi (BE): pengguna masuk bisa ubah sandi | **PARTIAL** | `test/change_password_test.dart` (5): 2xx, 422, 5xx bukan sukses, koneksi putus bukan sukses, payload PUT; `test/profile_page_test.dart` (16) | Endpoint BE tidak diuji live |
| A22 | Status SOS milik jemaah (BE): status benar; simpan ≠ ditangani | **BLOCKED** | Sisi FE: `test/jemaah_sos_status_test.dart` (6) lulus | Semantik server tidak diuji live |

---

## E. Login Google (GOOGLE-01–GOOGLE-08)

| ID | Kriteria (ringkas) | Status | Bukti (tes/file/commit) | Catatan |
|---|---|---|---|---|
| GOOGLE-01 | Akun uji login di APK kandidat nyata sampai profil/role | **BLOCKED** | Tidak ada sesi perangkat; `adb devices` kosong; tidak ada APK R7 | Kode Google/auth tidak berubah sejak baseline |
| GOOGLE-02 | Cancel kembali ke login yang bisa dipakai tanpa sesi palsu/spinner | **PASS** | `test/google_auth_service_test.dart` (7): cancel → null; `test/google_auth_pages_test.dart` (7): cancel → pesan jelas, 0 request, tombol aktif lagi | — |
| GOOGLE-03 | Offline/server error/token invalid → state jelas & bisa coba lagi | **PARTIAL** | `test/google_auth_service_test.dart` (7), `test/google_auth_pages_test.dart` (7), `test/google_token_exchange_test.dart` (5) | Tidak ada tes 500 khusus/token audience invalid; perangkat BLOCKED |
| GOOGLE-04 | Tap berulang tidak membuat proses/sesi ganda atau navigasi ganda | **PASS** | `test/google_auth_service_test.dart`: "overlapping calls share initialization and one native account flow"; `lib/services/google_auth_service.dart` single-flight; `login_page.dart:139` guard | — |
| GOOGLE-05 | Restart ikut kebijakan sesi; logout bersihkan sesi & state akun lama | **PARTIAL** | `test/s4_b6_b7_test.dart` (28): logout bersihkan `conversation_id`; `test/rbac_auth_test.dart` (10); `test/runtime_defects_test.dart` (6) | Restart aplikasi di perangkat belum diuji |
| GOOGLE-06 | Pindah akun tidak menampilkan chat/tracker/SOS akun lama | **PARTIAL** | Memori chat per `userId` (`test/s4_b6_b7_test.dart`), `test/sos_intent_test.dart` per akun, `test/jemaah_sos_status_test.dart` filter reporter, `test/ticket_page_test.dart` isolasi akun | Uji end-to-end ganti akun di perangkat belum ada |
| GOOGLE-07 | Verifikasi token tidak dilonggarkan; audience salah/expired/invalid ditolak | **BLOCKED** | FE: `test/google_token_exchange_test.dart` (5) (token kosong tidak dikirim); verifikasi audience/expired ada di BE | Tidak ada tes BE dijalankan |
| GOOGLE-08 | Build & sertifikat yang diuji dicatat; debug ≠ release | **NOT TESTED** | `android/app/build.gradle.kts` masih debug & release pakai signing `demo`; tidak ada build APK/sertifikat R7 yang dibuat/diverifikasi | Tidak ada artefak build pada commit ini |

---

## F. Sandi & Build (PWD-01/02, BUILD-01)

| ID | Kriteria (ringkas) | Status | Bukti (tes/file/commit) | Catatan |
|---|---|---|---|---|
| PWD-01 | Buktikan berhasil & gagal sesuai kebijakan, termasuk jaringan gagal | **PASS** | `test/change_password_test.dart` (5): 2xx, 422, 5xx bukan sukses, koneksi putus bukan sukses, payload field benar; `test/profile_page_test.dart` (16): validasi + PUT; `lib/services/travel_api.dart:627-646`; `profile_change_password_page.dart` | Level unit/widget; endpoint BE live tidak diuji |
| PWD-02 | Sesi aktif hanya ubah akun sendiri; akun Google-only ditangani resmi tanpa karang sandi lama | **PARTIAL** | `lib/services/travel_api.dart:627-646` `PUT /me/password` memakai token aktif tanpa parameter user id; `test/change_password_test.dart:111` payload; tidak ada penanganan khusus akun Google-only di UI | Tidak ada tes lintas akun/Google-only; tidak berubah |
| BUILD-01 | Pisahkan fixture dari integrasi; API tujuan benar; verifikasi sertifikat; APK tanpa rahasia backend | **FAIL** | `lib/core/api_config.dart:17-23` default **production URL** bila `API_BASE_URL` tidak di-set; `android/app/src/main/AndroidManifest.xml:16` `usesCleartextTraffic="true"`; `android/app/doaibu-demo.jks` ter-track (`git ls-files`) + `android/app/build.gradle.kts:25-33` password plaintext dipakai debug & release | Tidak ada build/verifikasi sertifikat/APK scan pada `bfc8e8a`; risiko PRD §5.3 tetap |

---

## G. Ringkasan Status

| Status | Jumlah | ID |
|---|---:|---|
| **PASS** | **24** | P02, P04, MT-03, MT-05, MT-07, MT-08, FE-02, FE-03, FE-05, FE-07, FE-09, FE-11, FE-12, FE-14, FE-16, FE-17, FE-18, A04, A05, A06, A07, GOOGLE-02, GOOGLE-04, PWD-01 |
| **PARTIAL** | **30** | P01, P03, P05, P06, P07, P08, P09, MT-01, MT-02, MT-04, MT-06, MT-09, MT-10, FE-01, FE-04, FE-06, FE-08, FE-10, FE-13, FE-15, A01, A02, A03, A08, A09, A21, GOOGLE-03, GOOGLE-05, GOOGLE-06, PWD-02 |
| **FAIL** | **1** | BUILD-01 |
| **BLOCKED** | **9** | P10, A10, A11, A18, A19, A20, A22, GOOGLE-01, GOOGLE-07 |
| **NOT TESTED** | **7** | A12, A13, A14, A15, A16, A17, GOOGLE-08 |

Total baris: **71** (P01–P10, MT-01–MT-10, FE-01–FE-18, A01–A22, GOOGLE-01–GOOGLE-08, PWD-01/02, BUILD-01).

Perubahan vs `0309cd8` (v1): PASS 17→24 (+ FE-02, FE-14, FE-17, MT-03, MT-05, MT-07, MT-08), PARTIAL 33→30 (− MT-03/05/07/08, + MT-02), FAIL 5→1 (− MT-02, FE-02, FE-14, FE-17), BLOCKED 9→9, NOT TESTED 7→7.
Perubahan vs baseline `6aa7e0a`: PASS 10→24, PARTIAL 25→30, FAIL 20→1, BLOCKED 9→9, NOT TESTED 7→7.

> Semua PASS hanya menyatakan perilaku yang diuji otomatis (unit/widget) atau diaudit pada kode `bfc8e8a`; tidak ada PASS yang mengklaim uji perangkat/Sandbox/live. Uji perangkat tetap **BLOCKED**.

---

## H. Blocker Perangkat & Backend (5 teratas)

1. **Perangkat QA tidak tersambung** — `adb devices` kosong di LUCIFER; tablet `192.168.110.143:5555` dan `192.168.0.143:5555` timeout (beda subnet dari LUCIFER); di Pi `adb` tidak tersedia. `P10`, `GOOGLE-01`, screenshot/sesi nyata, kamera nyata FE-17, dan seluruh bukti perangkat tetap **BLOCKED**.
2. **Tidak ada verifikasi APK/sertifikat pada audit ini** — tidak ada artefak build/sertifikat yang diverifikasi di repo untuk `bfc8e8a`; `GOOGLE-08` **NOT TESTED**, `BUILD-01` tetap **FAIL** (default API produksi, `usesCleartextTraffic`, keystore/password di repo tidak berubah).
3. **Backend non-payment belum diuji** — Pi hanya menjalankan `MidtransPaymentTest|MobilePaymentFavoriteTest` (11 tes: 10 PASS, 1 ERROR karena ekstensi GD tidak terpasang). Tidak ada tes endpoint AI/SOS, webhook Midtrans eksternal, atau verifikasi SHA/Sandbox live → `A10/A11/A18/A19/A20/A22/GOOGLE-07` tetap **BLOCKED**.
4. **Sisa gap integrasi/perilaku** — redirect resmi Snap masih via `LaunchMode.externalApplication`, belum WebView/Custom Tab (`MT-02`); uji terkontrol ujung-ke-ujung status pembayaran belum ada (`MT-06`, `MT-09`, `P08`); restart/Cek Status live & beda 200/201 belum diuji (`MT-04`, `P07`); dua layar muat di `jemaah_services_pages.dart:248,420` masih `e.toString()` (catatan FE-14).
5. **Deliverable desain UI/UX `A12–A17` tidak ada di repo** (NOT TESTED).

Blocker lingkungan: `php-gd` tidak terpasang di Pi → 1 ERROR Laravel (`MobilePaymentFavoriteTest::test_payment_proof_flow_with_admin_verification`); uji ulang setelah ekstensi dipasang belum dilakukan.

---

## I. Verifikasi `grep -c` File Tes yang Dirujuk

Dijalankan di worktree `~/work/wt-r7-mx2` (HEAD `bfc8e8a`). Kolom `grep -c` = `grep -cE 'test\(|testWidgets\(' <file>`; kolom `decl` = deklarasi `test(`/`testWidgets(`/`_testWidgets(` di awal baris.

| File tes | grep -c | decl | Dipakai untuk |
|---|---:|---:|---|
| `test/booking_checkout_r7_test.dart` | 16 | 16 | P01–P04, P09, FE-08, FE-09 |
| `test/booking_flow_test.dart` | 6 | 6 | P01, P02, FE-09 |
| `test/midtrans_redirect_test.dart` | 6 | 6 | P05/P07, MT-02, MT-04 |
| `test/online_payment_contract_test.dart` | 19 | 19 | P07/P08, MT-03–MT-05, MT-08 |
| `test/package_share_favorite_test.dart` | 3 | 3 | FE-07 |
| `test/payment_manual_test.dart` | 41 | 40 | P03–P06, FE-01, FE-03, MT-07/MT-08 |
| `test/payment_models_rules_test.dart` | 13 | 13 | P03/P04/P08, MT-01/MT-06/MT-07 |
| `test/ticket_page_test.dart` | 14 | 14 | P06/P09, FE-04–FE-06, MT-04/MT-06 |
| `test/responsive_layout_test.dart` | 7 | 7 | P01/P10 |
| `test/assistant_service_test.dart` | 33 | 33 | FE-11, A01, A04 |
| `test/assistant_panel_test.dart` | 18 | 18 | FE-11, A02–A04 |
| `test/assistant_ui_spec_test.dart` | 9 | 9 | A02, A03 |
| `test/s4_b6_b7_test.dart` | 28 | 28 | FE-11, FE-12, A04, A07, A09 |
| `test/sos_intent_test.dart` | 15 | 15 | FE-12, A06, A20 |
| `test/sos_confirm_test.dart` | 5 | 5 | A06 |
| `test/sos_handling_test.dart` | 13 | 13 | A08, A09, FE-13 |
| `test/jemaah_sos_status_test.dart` | 6 | 6 | A07, A22 |
| `test/maps_page_test.dart` | 9 | 9 | A05, A06 |
| `test/google_auth_service_test.dart` | 7 | 7 | GOOGLE-02–04 |
| `test/google_auth_pages_test.dart` | 7 | 7 | GOOGLE-02, GOOGLE-03 |
| `test/google_token_exchange_test.dart` | 5 | 5 | GOOGLE-03, GOOGLE-07 |
| `test/forgot_password_flow_test.dart` | 4 | 4 | FE-10 |
| `test/change_password_test.dart` | 5 | 5 | PWD-01, PWD-02, A21 |
| `test/rbac_auth_test.dart` | 10 | 10 | FE-18, GOOGLE-05 |
| `test/profile_page_test.dart` | 14 | 14 | FE-02, A21, PWD-01 |
| `test/r7_wire_test.dart` | 7 | 7 | P07/P08, MT-03–MT-05, MT-07/MT-08 |
| `test/r7_fe14_name_change_session_test.dart` | 9 | 9 | FE-14 |
| `test/r7_fe17_document_camera_test.dart` | 9 | 9 | FE-17 |
| `test/map_controls_visibility_test.dart` | 5 | 5 | FE-16 |

Catatan: `test/payment_manual_test.dart` memakai helper `_testWidgets` sehingga `grep -c test(` menghitung 41 baris (40 deklarasi + 1 definisi helper `testWidgets(description, ...)`); total **687** tes berasal dari run penuh LUCIFER pada `bfc8e8a`, termasuk tes yang di-generate loop (mis. matriks halaman × ukuran layar). Selisih deklarasi vs `0309cd8`: +25 (7 `r7_wire_test` + 9 `r7_fe14…` + 9 `r7_fe17…`) dan −2 (`profile_page_test` 16→14) → 664 + 23 = 687.

Run verifikasi Flutter (LUCIFER, `C:\Users\syahr\protein-r7-int2`, commit `bfc8e8a`):
- `flutter analyze` → exit 0, `No issues found!`
- `flutter test --reporter expanded` → **687 lulus / 0 gagal / 0 skip** (`All tests passed!`)
- `adb devices` → kosong; `adb connect 192.168.110.143:5555` / `192.168.0.143:5555` → timeout (tablet beda subnet)

Verifikasi host Pi (15 Des 2026, 07:32–07:45 WIB, worktree `~/work/wt-r7-mx2` @ `bfc8e8a`):
- Kolom `grep -c` = `grep -cE 'test\(|testWidgets\(' <file>`; kolom `decl` = deklarasi `test(`/`testWidgets(`/`_testWidgets(` di awal baris.
- Laravel `~/doa-ibuu` @ `c833373`, PHP 8.4.21: `php artisan test --filter='MidtransPaymentTest|MobilePaymentFavoriteTest'` → 11 tes, 10 PASS, 128 assertion, 1 ERROR `GD extension is not installed`; detail `docs/r7/HASIL_TEST_R7.md`.
- `adb devices` → `adb` tidak tersedia di PATH Pi; status perangkat tetap BLOCKED (lihat LUCIFER).
