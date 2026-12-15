# QA MATRIX R7 FINAL — W-MATRIX

Kandidat yang dinilai: **FE `0309cd8`** (`s4-r7`, merge W1–W4 + docs QA; worktree `feat/r7-matrix`).
Pembanding: `docs/r7/QA_MATRIX_R7.md` pada `6aa7e0a` (567 tes). Detail regresi baseline: `docs/r7/REGRESSION_AUDIT_R7.md`.

| Item | Nilai |
|---|---|
| Tanggal/jam audit | **15 Des 2026, 06:45–06:56 WIB** |
| Runner | LUCIFER (Windows), `C:\Users\syahr\protein-r7-mx` (tar bersih worktree `0309cd8`) |
| Flutter | 3.41.2 stable |
| `flutter analyze` | **exit 0** — `No issues found! (ran in 60.0s)` (`analyze.log`) |
| `flutter test` penuh | **exit 0** — **664 lulus / 0 gagal / 0 skip** (`01:12 +664: All tests passed!`, `test.log`) |
| Perangkat | **BLOCKED** — `adb devices` kosong di LUCIFER (06:54 WIB); tablet `192.168.110.143:5555` tetap tidak terjangkau (timeout baseline); tidak ada APK kandidat R7 |
| Backend QA | `http://127.0.0.1:8001/up` menjawab **200** pada 06:54 WIB, tetapi **tidak ada** suite/tes Laravel maupun smoke test endpoint berizin yang dijalankan untuk R7 → baris BE tetap **BLOCKED** karena tidak ada bukti perilaku |
| Log LUCIFER | `pubget.log`, `analyze.log`, `test.log` di `C:\Users\syahr\protein-r7-mx` |

Status: **PASS** (bukti otomatis/kode memenuhi kriteria pada tingkat yang diuji) · **PARTIAL** (sebagian terbukti) · **FAIL** (kode/tes menyimpang) · **BLOCKED** (butuh perangkat/backend/lingkungan yang tidak tersedia) · **NOT TESTED** (belum ada bukti).
Semua PASS di bawah adalah **bukti unit/widget test atau audit kode** pada `0309cd8`, bukan uji perangkat/live. Uji perangkat tetap **BLOCKED**.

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
| P07 | Snap Sandbox: order baru/aktif, tutup browser, resume, restart, Cek Status; VA nol awal; satu order aktif | **PARTIAL** | `test/online_payment_contract_test.dart` (19): "201 baru vs 200 dipakai ulang; body hanya purpose", "POST timeout direkonsiliasi sebelum percobaan berikutnya", "permintaan bersamaan… digabung"; `test/midtrans_redirect_test.dart` (6); `lib/ui/ticket_page.dart:581-607,2136-2164` ("Lanjutkan pembayaran" dari `open_online_payment`); `lib/ui/booking_form_page.dart:3491-3560` indikator sisa waktu | "Cek Status" di `ticket_page.dart` hanya `_loadTickets()` (GET `/me/bookings`), tidak memanggil `GET /me/online-payments/{order_id}`; VA belum ditampilkan di UI (lihat MT-07); Sandbox perangkat/restart belum diuji |
| P08 | Order paid DP `partially_paid`, pelunasan `remaining`, expired/failed/cancelled/refunded, `synced=false`, 422, 503; uji terkontrol | **PARTIAL** | `test/payment_models_rules_test.dart`: "status label dari server dipakai dan status tak dikenal ditangani" (pending/paid/failed/cancelled/expired/refunded/unknown), "membedakan harga belum ditetapkan dari sisa nol/lunas", "membaca `open_online_payment`…"; `test/online_payment_contract_test.dart`: 422 (lunas/DP tak tersedia/bukti pending), 503, 401/403/404/429, timeout, `synced=false`, rekonsiliasi | UI tidak merender status order online enam status; `syncOnlinePayment` tidak dipanggil UI; belum ada tes terkontrol ujung-ke-ujung |
| P09 | Keluar pembayaran mempertahankan booking; cancel sah panggil server setelah konfirmasi; akun lain ditolak; e-tiket data resmi | **PARTIAL** | `test/booking_checkout_r7_test.dart`: "Step 4 mendelegasikan pembayaran ke OrderPaymentDialog" (tutup dialog → tetap di Bayar Sekarang, 1 POST); `test/ticket_page_test.dart` (14): "konfirmasi mengirim satu POST lalu memuat ulang daftar", "422…", "timeout…", "ganti akun membersihkan tiket akun lama…", "QR hanya dari qr_token server…", "riwayat order…"; `lib/ui/booking_form_page.dart:920-950` dialog "Batalkan Pembayaran? / Bayar Nanti" | Jalur "Bayar Nanti" (keluar checkout) hanya audit kode, belum ada tes widget; penolakan 422 akun lain di server tidak diuji (BE BLOCKED) |
| P10 | Bandingkan perangkat vs PNG 402×874; 360 dp & layar besar/teks besar; keyboard, nominal panjang, safe area, QR; screenshot berdampingan | **BLOCKED** | `test/responsive_layout_test.dart` 7 tes, `test/ui_polish_test.dart` 16 tes lulus; `adb devices` kosong (LUCIFER, 06:54 WIB) | Tidak ada screenshot perangkat kandidat `0309cd8`; tablet timeout |

---

## B. Midtrans (MT-01–MT-10)

| ID | Kriteria (ringkas) | Status | Bukti (tes/file/commit) | Catatan |
|---|---|---|---|---|
| MT-01 | FE/BE sinkron + SHA; Sandbox terverifikasi tanpa kredensial di app/laporan; 4 kombinasi flag | **PARTIAL** | `test/payment_models_rules_test.dart`: flag online/manual independen; `lib/services/midtrans_redirect.dart:21-49`; `test/midtrans_redirect_test.dart` 6 tes; tidak ada `serverKey`/`clientKey` nyata di `lib/` (hanya field model `payment_models.dart`) | BE QA/SHA tidak diverifikasi; 4 kombinasi UI belum lengkap; kredensial tidak ditulis di laporan ini |
| MT-02 | "Bayar Online" sesuai akses/flag; halaman tiruan dihapus; redirect resmi WebView/Custom Tab; URL invalid ditolak | **FAIL** | URL invalid ditolak: `test/midtrans_redirect_test.dart` (scheme/host/userinfo/port), `travel_api.dart:901-906`; tetapi **halaman tiruan masih ada**: `lib/ui/profile_card_payment_page.dart`, `profile_paypal_page.dart`, `profile_digital_payment_page.dart`, diimpor `profile_page.dart:9`/dites `test/profile_page_test.dart:13-19`; redirect dibuka via `launchUrl(..., LaunchMode.externalApplication)` (`order_payment_dialog.dart:156`, `ticket_page.dart:599`) bukan WebView/Custom Tab | Kriteria "halaman tiruan dihapus" belum terpenuhi |
| MT-03 | Body `full`/`dp`/`remaining` benar, nominal dari server; DP null → tanpa opsi DP | **PARTIAL** | `test/online_payment_contract_test.dart`: "201 baru vs 200 dipakai ulang; body hanya purpose" (`{'purpose':'dp'}`, tanpa amount), "menandai nominal berubah tanpa menolak respons server", "menolak purpose tak dikenal tanpa memanggil HTTP", "422 … DP tak tersedia"; `lib/services/travel_api.dart:734-853`; `test/booking_checkout_r7_test.dart`: DP null → hanya `full` | Dialog UI masih memanggil `startOnlinePayment` dengan `purpose: paymentStatus == 'partially_paid' ? 'remaining' : 'full'` (`order_payment_dialog.dart:143-148`) — **tidak pernah `dp`**; integrasi UI DP belum ada |
| MT-04 | Klik berulang, 201, 200 reuse, timeout, restart tanpa transaksi ganda; "Lanjutkan pembayaran" pakai order aktif | **PARTIAL** | `test/online_payment_contract_test.dart`: 201 vs 200 reuse, timeout reconcile, permintaan bersamaan digabung, akun lama diabaikan; `lib/ui/widgets/order_payment_dialog.dart:128-179` (`_busy`); `lib/ui/ticket_page.dart:581-607` "Lanjutkan pembayaran" dari `open_online_payment` (dites: "tombol batal disembunyikan saat masih ada pembayaran online" mengharapkan label itu); `test/midtrans_redirect_test.dart` | Restart aplikasi & Cek Status live belum diuji; UI belum membedakan hasil 200 reuse vs 201 |
| MT-05 | Kembali dari checkout / buka Tiket → GET status + refresh billing; respons bersamaan; logout memisahkan order | **PARTIAL** | API: `lib/services/travel_api.dart:915-965` `syncOnlinePayment`; `test/online_payment_contract_test.dart`: "synced=false…", "permintaan bersamaan… digabung", "hasil dari akun lama diabaikan…", "GET /me/bookings/{id}/online-payments…" | **Tidak ada pemanggil `syncOnlinePayment` di `lib/ui/`** (grep hanya definisi); "Cek Status" `ticket_page.dart` hanya `_loadTickets()`; refresh billing manual ada lewat `_loadTickets`, tetapi bukan GET status order |
| MT-06 | Label & tindakan enam status order; DP sukses bukan lunas; pelunasan/expired/batal/gagal/refund dibedakan | **PARTIAL** | `test/payment_models_rules_test.dart`: "status label dari server dipakai…" (enam status + unknown), billing partially_paid/lunas; `test/payment_manual_test.dart`: "201 pending bukan lunas…"; `test/ticket_page_test.dart`: "menampilkan status, tiket, dan billing dari server", "waktu bayar hanya tampil bila server mengirim paid_at" | Tidak ada UI yang menampilkan/menindaklanjuti enam status transaksi online; tes hanya level model |
| MT-07 | VA, bank, kode alternatif, salin, nol awal, rincian kosong; tanpa VA rekaan/bocor | **PARTIAL** | `test/payment_models_rules_test.dart`: "nomor VA dan kode bayar dibaca sebagai string dengan nol di depan utuh", "payment_details berbentuk string JSON tetap diurai", "payment_details kosong/null menghasilkan daftar kosong"; `lib/models/payment_models.dart:413-480` (`detailRows`) | `detailRows` **tidak direferensikan di `lib/ui/`** (grep hanya definisi) → VA/bank/kode belum ditampilkan atau bisa disalin di UI |
| MT-08 | 422, 503, `synced=false`, jaringan, akses → pesan aman & pemulihan; tanpa sukses palsu | **PARTIAL** | `test/online_payment_contract_test.dart`: "422 sudah lunas, harga belum ada, DP tak tersedia, bukti pending", "503 memakai pesan baku layanan pembayaran", "401/403/404/429 ditangani terpisah…", "timeout dan koneksi putus tidak menghasilkan sukses palsu", "synced=false…"; `test/payment_manual_test.dart`: "422…", "503…"; `lib/ui/payment_manual/manual_payment_form.dart:439-449` | Penanganan `synced=false` hanya di API/model; tidak ada pemulihan UI yang memanggil sync; akses 401/403 di dialog hanya pesan error umum |
| MT-09 | Bukti manual pending, transaksi online terbuka, pembatalan booking, pembayaran sebagian konsisten; alur manual saat diizinkan server | **PARTIAL** | `test/payment_manual_test.dart`: "bukti pending di riwayat menahan pembayaran baru", "riwayat pending memblokir form…"; `test/ticket_page_test.dart`: "tombol batal disembunyikan saat masih ada pembayaran online", "can_cancel=false…", billing `partially_paid`; `lib/ui/ticket_page.dart:2119-2134,615-635` | Tidak ada tes terkontrol yang menghubungkan pending manual + order online terbuka + pembatalan + pelunasan sekaligus; koordinasi penuh belum terbukti |
| MT-10 | Tes Flutter & Laravel, checkout Sandbox perangkat, sinkron status, notifikasi backend dicatat terpisah; ulang pasca-integrasi | **PARTIAL** | Flutter: `flutter test` **664/664 lulus** di LUCIFER; Laravel: tidak dijalankan; Sandbox perangkat: BLOCKED (`adb devices` kosong); webhook: tidak diuji; tidak ada transaksi nyata | — |

---

## C. Pekerjaan Mobile (FE-01–FE-18)

| ID | Kriteria (ringkas) | Status | Bukti (tes/file/commit) | Catatan |
|---|---|---|---|---|
| FE-01 | Transfer/QRIS dari `/payment-info`; flag false, bank saja, QRIS saja, keduanya, gagal, perubahan config | **PARTIAL** | `test/payment_manual_test.dart`: "rekening lengkap + salin nol depan, QRIS terpisah dari flag manual", "manual false meski objek qris ada: QRIS tidak ditampilkan", "QRIS tampil BoxFit.contain dan gambar gagal punya Coba Lagi", "opsi dimuat dari API: manual true karena bank saja → kanal pindah ke bank"; `lib/ui/profile_bank_transfer_qris_page.dart:34-58,96-140` | "Perubahan config" saat halaman terbuka (selain tarik-refresh manual) tidak diuji; failure state halaman profil hanya audit kode |
| FE-02 | Halaman tiruan Kartu, PayPal, Dompet Digital dihapus; metode online hanya checkout resmi | **FAIL** | `lib/ui/profile_card_payment_page.dart`, `lib/ui/profile_paypal_page.dart`, `lib/ui/profile_digital_payment_page.dart` masih ada; `lib/ui/profile_page.dart:9` masih impor digital payment; `test/profile_page_test.dart` (16) masih mengimpor/menguji navigasi ketiga halaman | Tidak ada file yang dihapus pada `0309cd8` |
| FE-03 | Bukti transfer valid → pending; berkas rusak/oversize ditolak; status hanya dari server | **PASS** | `test/payment_manual_test.dart`: "berkas >10.240 KB / tipe salah ditolak…", "201 pending bukan lunas, menampilkan status menunggu & riwayat pending", "422…", "503…", "riwayat rejected…", "riwayat verified…", "pratinjau, ganti, hapus, lalu kirim multipart QRIS tanpa bank_name"; `lib/services/travel_api.dart:979-1007`; `test/ticket_page_test.dart` reload server | Level widget/unit; unggah nyata perangkat BLOCKED |
| FE-04 | Status/rincian tiket = booking server setelah refresh, restart, pindah akun; tanpa tiket lokal confirmed | **PARTIAL** | `test/ticket_page_test.dart`: "menampilkan status, tiket, dan billing dari server", "tanpa sesi tidak menampilkan seed tiket lokal", "ganti akun membersihkan tiket akun lama lalu memuat akun baru", reload setelah batal/422/timeout; `lib/ui/ticket_page.dart:65-130` | Restart aplikasi di perangkat belum diuji; lifecycle resume hanya audit kode |
| FE-05 | Batalkan hanya `can_cancel=true` tanpa transaksi online terbuka; dialog, 422, sinkron ulang | **PASS** | `test/ticket_page_test.dart`: "tombol batal disembunyikan saat masih ada pembayaran online", "can_cancel=false menyembunyikan tombol batal", "konfirmasi mengirim satu POST lalu memuat ulang daftar", "422 menampilkan pesan aman dan menyinkronkan ulang", "timeout tidak mengklaim sukses dan memuat ulang data"; `lib/ui/ticket_page.dart:391-515` | — |
| FE-06 | QR resmi didekode sesuai token sintetis server uji; tanpa token QR tidak muncul | **PARTIAL** | `test/ticket_page_test.dart`: "QR hanya dari qr_token server untuk status booked" (cek `qrToken` & key QR), "QR disembunyikan bila belum booked atau token null"; `lib/ui/eticket_view_page.dart` `QrImageView(data: qrToken)` | Tidak ada tes decode/pindai QR nyata; perangkat BLOCKED |
| FE-07 | Favorit tersimpan antarhalaman per akun; bagikan buka share sheet dengan `share_url`/`share_text` resmi tanpa duplikasi | **PASS** | `test/package_share_favorite_test.dart` (3): "bagikan memakai share_url dan share_text dari backend" (teks persis `share_text`, tanpa snackbar clipboard), "bagikan tanpa share_url/share_text menampilkan pesan aman", "favorit memakai /me/favorites dan mengikuti akun aktif" (PUT/DELETE, ganti akun → status favorit hilang); `lib/services/share_service.dart` (`share_plus`), `lib/ui/package_detail_page.dart:150-184` | E-tiket kini tidak menampilkan tombol Bagikan/Unduh palsu (dites); favorit UI hanya di PackageDetailPage, tersimpan via server `/me/favorites` |
| FE-08 | DP hanya tampil bila `down_payment` valid; nominal/label cicilan dari config; bukan 30%/Rp10 jt | **PARTIAL** | `test/booking_checkout_r7_test.dart`: DP null → tidak ada opsi, DP dari server (5jt×2, 10jt×2, >=total tidak ditawarkan), payload `payment_type` sesuai; `lib/ui/booking_form_page.dart:253-280` | `installment` hanya di-parse `payment_models.dart`; tidak ada rendering label cicilan di `lib/ui/` (grep `installment` UI kosong) |
| FE-09 | Empat field booking terkirim terpisah; kota wajib dari input sah tanpa Jakarta otomatis | **PASS** | `test/booking_checkout_r7_test.dart`: "mengirim identitas sebagai field terpisah tanpa special_requests" (`nik`, `passport_number`, `birth_date`, tanpa `special_requests`/`preferred_date`), "terms_accepted default false…", "kota wajib dari input; tidak ada default Jakarta", "kota dapat diisi dari profil sah…"; `lib/ui/booking_form_page.dart:576-596`; `lib/models/models.dart` BookingRequest | — |
| FE-10 | OTP salah, offline, 5xx tidak menghasilkan token/sukses; verifikasi sah aktifkan reset | **PARTIAL** | `test/forgot_password_flow_test.dart` (4): request/verify-otp/reset + alur 5 langkah; `lib/services/travel_api.dart:412-430` melempar bila `reset_token` kosong | Tidak ada tes OTP salah/offline/5xx; tidak ada perubahan pada `0309cd8` |
| FE-11 | Enam status AI terbaca; `redacted` List kategori; penolakan/eskalasi/sesi gagal tanpa bubble palsu | **PASS** | `test/assistant_service_test.dart` (33), `test/assistant_panel_test.dart` (18), `test/s4_b6_b7_test.dart` (28); kode `lib/services/assistant_api.dart`, `lib/ui/assistant/` tidak berubah | Level unit/widget; AI live tidak diuji |
| FE-12 | UUID acak beda per intent baru; retry key+payload sama; `sos_intent_test.dart` hijau | **PASS** | `test/sos_intent_test.dart` (15), `test/s4_b6_b7_test.dart` (28); `lib/services/sos_intent.dart` | — |
| FE-13 | Kegagalan request terlihat, bisa dicoba lagi, dibedakan dari data kosong | **PARTIAL** | `test/homepage_jemaah_test.dart`, `test/jemaah_sos_status_test.dart` (6), `test/sos_handling_test.dart` (13); `test/maps_page_test.dart` (9) | `lib/services/travel_api.dart:443-471` `me()` menelan error → `currentUser`; `myMuthawwif()` catch → null (bukan 404); tidak berubah sejak baseline |
| FE-14 | Edit nama tunduk `name_change.allowed`; pesan aman bebas exception mentah | **FAIL** | `grep -rn "name_change\|available_at" lib test` → kosong; `lib/ui/profile_account_info_page.dart` masih membuka edit nama; `lib/ui/jemaah_services_pages.dart:561` masih `'Gagal mengunggah: $e'` | Tidak ada perubahan terkait pada `0309cd8` |
| FE-15 | Beranda muthawwif menampilkan seluruh grup yang diizinkan; detail grup kedua data benar | **PARTIAL** | `test/muthawwif_group_selection_test.dart` (4), `test/muthawwif_flow_test.dart` (11) | Tidak ada uji akun muthawwif live dengan >1 grup (perangkat/BE BLOCKED) |
| FE-16 | Kalender memakai `departure_groups`; tombol layer mengubah peta atau disembunyikan | **PASS** | `lib/ui/booking_form_page.dart:1496-1500` tombol `Lihat Kalender` → `_showDepartureCalendarSheet` (`:2243-2349`), sheet memakai `widget.package.departureGroups`, pilih grup menutup sheet; layer: `test/map_controls_visibility_test.dart` (5) lulus | Bukti kalender = audit kode; belum ada tes widget khusus kalender |
| FE-17 | Kamera & file picker berjalan; izin ditolak, batal, ambil ulang, gagal unggah teruji | **FAIL** | Tidak ada `image_picker`/kamera di `lib/`/`pubspec.yaml`; hanya `FilePicker.platform.pickFiles` (`jemaah_services_pages.dart:536`, `manual_payment_form.dart:229`); `jemaah_services_pages.dart:561` masih error mentah; tidak ada tes izin kamera/retake | Form bukti manual kini punya tes batal pilih/tipe/ukuran, tetapi kamera & izin tetap tidak ada |
| FE-18 | Dua file login lama dihapus; admin/muthawwif tetap lewat autentikasi & cek role | **PASS** | `lib/ui/` hanya `login_page.dart` & `register_page.dart`; `test/rbac_auth_test.dart` (10) lulus; `test/admin_profile_flow_test.dart` (6) | Level widget; login perangkat BLOCKED |

---

## D. 33 AC Sprint 4 (A01–A22)

| ID | Kriteria (ringkas) | Status | Bukti (tes/file/commit) | Catatan |
|---|---|---|---|---|
| A01 | Chat AI (FE): jawaban dalam cakupan; dokumen sensitif tidak dikirim; akses profil tunggu kebijakan | **PARTIAL** | `test/assistant_service_test.dart` (33): payload hanya `message`; status answered/unknown/out_of_scope/refused; `lib/ui/assistant/` | Cakupan live/penolakan provider tidak diuji; tidak berubah |
| A02 | Panel awal & saran AI: launcher, ciutkan & tutup, sapaan, 5 saran, keyboard, screenshot | **PARTIAL** | `test/assistant_ui_spec_test.dart` (9), `test/assistant_panel_test.dart` (18); `test/qa_render_test.dart` (7) | Tidak ada kontrol ciutkan — `lib/ui/assistant/assistant_panel.dart:512-529` hanya tooltip Kembali/Tutup; screenshot perangkat commit ini tidak ada |
| A03 | Percakapan & CTA Lihat Paket: bubble/typing/CTA/kartu paket/scroll; screenshot | **PARTIAL** | `test/assistant_ui_spec_test.dart` (9), `test/assistant_panel_test.dart` (18) | Screenshot perangkat `0309cd8` tidak tersedia (BLOCKED) |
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
| BUILD-01 | Pisahkan fixture dari integrasi; API tujuan benar; verifikasi sertifikat; APK tanpa rahasia backend | **FAIL** | `lib/core/api_config.dart:17-23` default **production URL** bila `API_BASE_URL` tidak di-set; `android/app/src/main/AndroidManifest.xml:16` `usesCleartextTraffic="true"`; `android/app/doaibu-demo.jks` ter-track (`git ls-files`) + `android/app/build.gradle.kts:25-33` password plaintext dipakai debug & release | Tidak ada build/verifikasi sertifikat/APK scan pada `0309cd8`; risiko PRD §5.3 tetap |

---

## G. Ringkasan Status

| Status | Jumlah | ID |
|---|---:|---|
| **PASS** | **17** | P02, P04, FE-03, FE-05, FE-07, FE-09, FE-11, FE-12, FE-16, FE-18, A04, A05, A06, A07, GOOGLE-02, GOOGLE-04, PWD-01 |
| **PARTIAL** | **33** | P01, P03, P05, P06, P07, P08, P09, MT-01, MT-03, MT-04, MT-05, MT-06, MT-07, MT-08, MT-09, MT-10, FE-01, FE-04, FE-06, FE-08, FE-10, FE-13, FE-15, A01, A02, A03, A08, A09, A21, GOOGLE-03, GOOGLE-05, GOOGLE-06, PWD-02 |
| **FAIL** | **5** | MT-02, FE-02, FE-14, FE-17, BUILD-01 |
| **BLOCKED** | **9** | P10, A10, A11, A18, A19, A20, A22, GOOGLE-01, GOOGLE-07 |
| **NOT TESTED** | **7** | A12, A13, A14, A15, A16, A17, GOOGLE-08 |

Total baris: **71** (P01–P10, MT-01–MT-10, FE-01–FE-18, A01–A22, GOOGLE-01–GOOGLE-08, PWD-01/02, BUILD-01).

Perubahan vs baseline `6aa7e0a`: PASS 10→17, PARTIAL 25→33, FAIL 20→5, BLOCKED 9→9, NOT TESTED 7→7.

> Semua PASS hanya menyatakan perilaku yang diuji otomatis (unit/widget) atau diaudit pada kode `0309cd8`; tidak ada PASS yang mengklaim uji perangkat/Sandbox/live.

---

## H. Blocker Perangkat & Backend (5 teratas)

1. **Perangkat QA tidak tersambung** — `adb devices` kosong di LUCIFER (06:54 WIB); tablet `192.168.110.143:5555` timeout; `P10`, `GOOGLE-01`, `GOOGLE-08` dan seluruh bukti screenshot/scan QR/sesi nyata BLOCKED.
2. **Tidak ada APK kandidat R7** — belum ada build/verifikasi sertifikat untuk `0309cd8`; `GOOGLE-08` NOT TESTED, `BUILD-01` FAIL, login Google nyata tidak bisa dibuktikan.
3. **Tidak ada tes/verifikasi backend untuk R7** — `http://127.0.0.1:8001/up` menjawab 200 di LUCIFER, tetapi tidak ada Laravel test suite, smoke test berizin, webhook Midtrans, atau bukti sinkron SHA BE; `A10/A11/A18/A19/A20/A22/GOOGLE-07` tetap BLOCKED.
4. **Celah integrasi UI–API yang belum ditutup** — `order_payment_dialog.dart:143-148` tidak pernah mengirim `purpose=dp`; `syncOnlinePayment()` tidak punya pemanggil di `lib/ui/`; VA (`detailRows`) tidak dirender di UI (`MT-03`, `MT-05`, `MT-07`).
5. **Sisa halaman/metode terlarang & build config** — halaman tiruan Kartu/PayPal/Dompet Digital masih ada (`FE-02`, `MT-02`); `name_change.allowed` belum diimplementasikan (`FE-14`); kamera tidak ada (`FE-17`); default API produksi + cleartext + keystore/password di repo (`BUILD-01`).

Blocker tambahan: deliverable desain UI/UX `A12–A17` tidak ada di repo (NOT TESTED).

---

## I. Verifikasi `grep -c` File Tes yang Dirujuk

Dijalankan di worktree `~/work/wt-r7-mx` (HEAD `0309cd8`). Kolom `grep -c` = `grep -cE 'test\(|testWidgets\(' <file>`; kolom `decl` = deklarasi `test(`/`testWidgets(`/`_testWidgets(` di awal baris.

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
| `test/profile_page_test.dart` | 16 | 16 | FE-02, A21, PWD-01 |
| `test/map_controls_visibility_test.dart` | 5 | 5 | FE-16 |

Catatan: `test/payment_manual_test.dart` memakai helper `_testWidgets` sehingga `grep -c test(` menghitung 41 baris (40 deklarasi + 1 definisi helper `testWidgets(description, ...)`); total 664 tes berasal dari run penuh LUCIFER, termasuk tes yang di-generate loop (mis. matriks halaman × ukuran layar).

Run verifikasi LUCIFER (`C:\Users\syahr\protein-r7-mx`, 06:51–06:56 WIB):
- `flutter pub get` (pubget.log)
- `flutter analyze` → `No issues found! (ran in 60.0s)`
- `flutter test --reporter expanded` → `01:12 +664: All tests passed!`
- `adb devices` → kosong; `GET http://127.0.0.1:8001/up` → 200 (tetapi tidak ada tes BE dijalankan).
