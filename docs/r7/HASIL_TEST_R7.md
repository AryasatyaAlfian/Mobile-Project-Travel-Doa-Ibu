# HASIL TES R7 — `bfc8e8a` (W-MATRIX2)

| Item | Nilai |
|---|---|
| Tanggal/jam WIB | **15 Desember 2026, 07:32–07:40 WIB** |
| Commit FE | `bfc8e8a` (`s4-r7`; merge W1–W4, W-WIRE `fa5eb49`, W-FE2 `6e727bd`; worktree `feat/r7-matrix2`) |
| Commit BE | `c833373` (`~/doa-ibuu`, deployment Pi) |
| Flutter | 3.41.2 stable — run LUCIFER (Windows), worktree `C:\Users\syahr\protein-r7-int2` |
| Backend | Pi `~/doa-ibuu`, PHP 8.4.21, PHPUnit 12.5.30, PHPUnit config `phpunit.xml` (`DB_CONNECTION=sqlite`, `DB_DATABASE=:memory:`, `APP_ENV=testing`) |
| Perangkat | **BLOCKED** — ADB kosong/tablet timeout (beda subnet) |

## 1. Flutter

> Catatan: `flutter` tidak terpasang di Pi ini (`which flutter` kosong), sehingga tes Flutter tidak dijalankan ulang di Pi. Angka di bawah adalah hasil run LUCIFER pada commit `bfc8e8a`.

| Pemeriksaan | Hasil |
|---|---|
| `flutter analyze` | **exit 0** — `No issues found!` |
| `flutter test` penuh | **exit 0** — **687 lulus / 0 gagal / 0 skip** |

Rincian perubahan tes vs `0309cd8` (664 tes):
- `test/r7_wire_test.dart`: **7 tes** (baru, W-WIRE)
- `test/r7_fe14_name_change_session_test.dart`: **9 tes** (baru, W-FE2)
- `test/r7_fe17_document_camera_test.dart`: **9 tes** (baru, W-FE2)
- `test/profile_page_test.dart`: **16 → 14 tes** (tes halaman pembayaran tiruan dihapus, diganti tes menu Pembayaran resmi)
- Selisih: +25 − 2 = **+23** → 664 + 23 = **687 tes**.

## 2. Laravel (Pi, sqlite `:memory:`)

Perintah:

```bash
cd ~/doa-ibuu
php artisan test --filter='MidtransPaymentTest|MobilePaymentFavoriteTest'
php vendor/bin/phpunit --filter 'MidtransPaymentTest|MobilePaymentFavoriteTest' --testdox
```

| Item | Nilai |
|---|---|
| Waktu eksekusi | 15 Desember 2026, 07:33–07:36 WIB |
| Tes | **11** |
| Lulus | **10 PASS** |
| Assertion | **128** |
| Error | **1 ERROR** |
| Durasi | 10,36 detik (memori 66,50 MB) |
| Hasil total | `ERRORS! Tests: 11, Assertions: 128, Errors: 1.` |

Rincian:
- `Tests\Feature\MidtransPaymentTest` — **5/5 PASS**:
  - `test_payment_info_exposes_only_client_key`
  - `test_full_payment_flow_via_notification_marks_booking_paid`
  - `test_dp_then_remaining_and_status_sync_without_notification`
  - `test_access_rules_and_expired_or_mismatched_payments`
  - `test_cancel_blocked_while_online_payment_is_open`
- `Tests\Feature\MobilePaymentFavoriteTest` — **5 PASS, 1 ERROR**:
  - ERROR: `test_payment_proof_flow_with_admin_verification`
  - Pesan: `LogicException: GD extension is not installed.`
  - Lokasi: `vendor/laravel/framework/src/Illuminate/Http/Testing/FileFactory.php:77` (dipanggil dari `tests/Feature/MobilePaymentFavoriteTest.php` baris ~164–167)

Akar masalah: ekstensi PHP **GD tidak terpasang di Pi** (`php -m | grep -i '^gd$'` kosong; `extension_loaded("gd") === false`). Ini kegagalan lingkungan/harness unggah berkas Laravel, **bukan kegagalan kode**. Uji ulang setelah `php-gd` dipasang belum dilakukan.

## 3. ADB / Perangkat

| Pemeriksaan | Hasil |
|---|---|
| `adb devices` (LUCIFER) | **kosong** |
| `adb connect 192.168.110.143:5555` | **timeout** |
| `adb connect 192.168.0.143:5555` | **timeout** (tablet beda subnet dari LUCIFER) |
| `adb` di Pi | tidak tersedia di PATH |

Kesimpulan: **uji perangkat tetap BLOCKED** — tidak ada sesi perangkat, screenshot, kamera nyata, pindai QR, atau transaksi Sandbox live yang dapat diverifikasi.

## 4. Ringkasan

| Lapisan | Status |
|---|---|
| `flutter analyze` | **BERSIH** (exit 0) |
| `flutter test` | **687 / 687 PASS** |
| Laravel BE (targeted) | **10 / 11 PASS, 1 ERROR (GD missing — lingkungan Pi)** |
| Perangkat/ADB | **BLOCKED** |
