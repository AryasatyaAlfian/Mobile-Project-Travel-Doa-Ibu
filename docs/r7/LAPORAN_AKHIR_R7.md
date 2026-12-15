# LAPORAN AKHIR SPRINT 4 — R7 (15 Des 2026)

Disusun oleh Hermes (master). Waktu laporan: 09:05 WIB. Deadline: 12:00 WIB.

## 1. Commit, branch, lingkungan

| Item | Nilai |
|---|---|
| FE repo | `/home/syahrivalputra/work/mobile-project-travel-doa-ibu` (fork: `syahrivald/Mobile-Project-Travel-Doa-Ibu`) |
| Branch integrasi | `s4-r7` → di-push sebagai `fork/s4-next` |
| Commit | `d055876` (merge W1–W4, W-WIRE, W-FE2, matriks QA, Custom Tab) |
| PR | #10 `AryasatyaAlfian/Mobile-Project-Travel-Doa-Ibu` (head fork `s4-next`) |
| Upstream FE | `4732f1b` (sudah di-merge) |
| BE | `syahrivald/Project-travel-doa-ibu` @ `c833373` (deployment Pi `~/doa-ibuu`, web `doaibu.sangcakapuniverse.my.id`) |
| BE QA lokal | `C:\Users\syahr\protein-web-f06` port 8001, SQLite salinan, Midtrans Sandbox |
| Mode build | APK debug, applicationId `com.example.mobile_project_doa_ibu` |

## 2. APK

- URL: https://gofile.io/d/31bch2Uv
- Ukuran: 165.879.070 B
- SHA-256: `41276e3fd5c879462f2b06bc2403f9d194fede3cebd0f296eb5c2b3a3a5027cb`
- Sertifikat SHA-1: `005ff25f69defa332eb1628ea156ee513f2b4eb4` (`00:5F:F2:5F:69:DE:FA:33:2E:B1:62:8E:A1:56:EE:51:3F:2B:4E:B4`) — `apksigner verify --print-certs`
- Sumber: `d055876` (LUCIFER `C:\Users\syahr\protein-r7-int2`)
- Scan rahasia: `strings` APK untuk `SB-Mid-server|sk-or-v1|MIDTRANS_SERVER_KEY` → 0 match

## 3. Hasil tes

| Lapisan | Hasil |
|---|---|
| `flutter analyze` | No issues found |
| `flutter test` | **687 / 687 PASS** |
| Laravel (Pi, sqlite :memory:) `MidtransPaymentTest\|MobilePaymentFavoriteTest` | 11 tes: **10 PASS, 1 ERROR** (`GD extension is not installed` — lingkungan Pi, bukan kode) |
| Backend QA | `GET /up` → 200; `GET /api/v1/payment-info` → 200 (`online=true, manual=true, qris` ada) |
| Web produksi | `POST /assistant/chat` → 200 `answered`; `payment-info` `online=true manual=true` |
| Perangkat | **BLOCKED** — `adb connect 192.168.110.143:5555` & `192.168.0.143:5555` timeout; `adb devices` kosong (tablet beda subnet dari LUCIFER) |

## 4. Perubahan utama pada R7

- **Checkout 4 langkah** (W1): Data Diri → Detail Pesanan → Konfirmasi → Pembayaran; tanpa default kota Jakarta, tanpa DP 30%/Rp10 jt; field `nik`, `passport_number`, `birth_date`, `payment_type` terpisah; identitas keluar dari `special_requests`; 422 per field; satu POST per submit; `data.id` → `GET /me/bookings/{id}`.
- **Midtrans & API** (W2): `POST /me/bookings/{id}/online-payments` hanya `{"purpose":...}`; 201 vs 200 reuse; `synced` dibaca di envelope terluar; validasi host redirect (`app.sandbox.midtrans.com` vs `app.midtrans.com`); VA/kode bayar sebagai string; aturan DP `min(sisa, dp×peserta)` dan batas QRIS Rp10.000.000.
- **QRIS & bukti manual** (W3): layar “Pembayaran QRIS” dari `qris.image_url` (BoxFit.contain, tanpa crop), Salin nominal, “Saya Sudah Bayar • Unggah Bukti”; transfer bank hanya `bank_accounts[]`; form bukti (tanggal editable, 1.000–999.999.999.999, ≤10.240 KB, JPG/PNG/PDF), pending ≠ lunas, riwayat verified/rejected.
- **Tiket & sisa FE** (W4): tiket dari server (status, status_group, billing.*, qr_token), e-tiket QR dari `qr_token` saja, pembatalan hanya `can_cancel && !open_online_payment`, riwayat, favorit & share (`share_url`/`share_text`), isolasi akun.
- **W-WIRE** (`fa5eb49`): opsi Bayar DP (`purpose=dp`), `syncOnlinePayment` dipanggil saat buka Tiket/resume/Cek Status/Cek Lagi, render VA + Salin, Lanjutkan pembayaran pakai `redirect_url` tanpa POST.
- **W-FE2** (`6e727bd`): halaman tiruan Kartu/PayPal/Dompet Digital dihapus; `name_change.allowed`/`available_at`; 403 `account_inactive` terpusat; kamera dokumen (`image_picker`, izin CAMERA).

## 5. Yang belum selesai / blocker

1. **Uji perangkat** (P01–P10, MT di perangkat, screenshot pembayaran 402×874, bukti perangkat) — BLOCKED: tablet tidak terjangkau dari LUCIFER.
2. **Visual P10** — belum ada perbandingan berdampingan vs `PROTOTYPE PEMBAYARAN.png` karena butuh tangkapan perangkat.
3. **Webhook Midtrans eksternal** — QA hanya localhost; kontrak signature diverifikasi dari `MidtransPaymentTest` (PHPUnit), bukan webhook nyata.
4. **BE test ERROR 1** — `GD extension` tidak terpasang di Pi.
5. **Sisa matrix**: lihat `docs/r7/QA_MATRIX_R7_FINAL_v2.md` (PARTIAL mayoritas karena bukti masih unit/widget).

## 6. Berkas bukti

- `docs/r7/QA_MATRIX_R7_FINAL.md` (baseline 0309cd8) & `_v2.md` (bfc8e8a)
- `docs/r7/REGRESSION_AUDIT_R7.md`
- `docs/r7/HASIL_TEST_R7.md`
- `docs/sprint4/device/` (screenshot visual sebelumnya; skor SSIM < 90%)
- PR #10: https://github.com/AryasatyaAlfian/Mobile-Project-Travel-Doa-Ibu/pull/10


## 7. Matriks v2 (`docs/r7/QA_MATRIX_R7_FINAL_v2.md`, commit bfc8e8a)

PASS 24 · PARTIAL 30 · FAIL 1 · BLOCKED 9 · NOT TESTED 7 (71 baris).
- FAIL tersisa: **BUILD-01** (APK default URL produksi + `usesCleartextTraffic` + keystore di repo — catatan keamanan, bukan kegagalan fungsi).
- MT-02 dinaikkan ke PARTIAL → kini Custom Tab (`LaunchMode.inAppBrowserView`, commit d055876); belum diuji di perangkat.
- Semua PASS berbasis unit/widget/audit kode; baris perangkat tetap BLOCKED.
