# Google Sign-In Android — RCA & perbaikan signing (14 Des 2026)

Status: **login Google diverifikasi end-to-end di perangkat fisik** setelah perbaikan
signing. Tidak ada perubahan Google Cloud Console, tidak ada client OAuth baru, tidak
ada perubahan `applicationId`.

## 1. Gejala

Tombol "Google" di halaman Login tidak pernah menghasilkan sesi. Pada build yang
terpasang saat laporan masuk, pemilih akun Google sempat muncul, akun dipilih, lalu
aplikasi kembali ke halaman Login tanpa pesan error yang jelas. Logcat memuat:

```
W/GoogleApiManager: Not showing notification since connectionResult is not user-facing:
ConnectionResult{statusCode=DEVELOPER_ERROR, resolution=null, message=null, ...}
```

`statusCode=DEVELOPER_ERROR` adalah Google Play Services `ApiException: 10`: package
APK + sertifikat penandatangan tidak cocok dengan Android OAuth client mana pun.

## 2. Akar masalah (terbukti, bukan dugaan)

**APK yang diuji ditandatangani debug keystore mesin build (LUCIFER), bukan keystore
yang terdaftar sebagai Android OAuth client.**

| Identitas | SHA-1 | Keterangan |
|---|---|---|
| `android/app/doaibu-demo.jks` (alias `doaibu`) | `00:5F:F2:5F:69:DE:FA:33:2E:B1:62:8E:A1:56:EE:51:3F:2B:4E:B4` | **Terdaftar** sebagai Android OAuth client `Travel Doa Ibu - Android (debug laptop)`, package `com.example.mobile_project_doa_ibu` |
| `C:\Users\syahr\.android\debug.keystore` di LUCIFER (alias `androiddebugkey`) | `8F:24:23:F6:26:19:2C:0C:78:08:2E:DC:03:46:04:42:29:46:C5:B4` | **Tidak terdaftar** |
| `C:\Users\syahr\.protein-qa\qa-debug.keystore` (alias `androiddebugkey`) | `56:FF:65:C0:D3:A6:63:E2:18:2A:DC:AB:DA:46:A9:6A:72:20:AF:83` | Keystore QA terpisah; tidak dipakai pada perbaikan ini |

Bukti dari APK, bukan dari Gradle:

```
# APK yang terpasang sebelum perbaikan (ditarik dari perangkat)
apksigner verify --print-certs base.apk
  Signer #1 certificate DN: C=US, O=Android, CN=Android Debug
  Signer #1 certificate SHA-1 digest: 8f2423f626192c0c78082edc034604422946c5b4
  SHA-256 APK: 1D4528D6F56D55104C68496110A5579B08F25BF806AE42C45038A9101E280ECE

# Seluruh APK historis di mesin build (Nov–Des 2026)
C:\src\protein-qa\...\app-debug.apk           2026-11-20  SHA-1 8f2423f6…
C:\hermes-share\PROTEIN-c0467b7-7A827692.apk  2026-11-22  SHA-1 8f2423f6…   (APK audit)
C:\src\protein-s2\...\app-debug.apk           2026-11-24  SHA-1 8f2423f6…
C:\src\protein-s2\...\app-profile.apk         2026-11-24  SHA-1 8f2423f6…
C:\protein-qa\repo\...\app-debug.apk          2026-12-11  SHA-1 8f2423f6…
```

Tidak ada satu pun `app-release.apk` untuk proyek ini di mesin build, padahal hanya
build `release` yang memakai keystore terdaftar.

### Kenapa "dulu berfungsi"

`git show 44759ad -- android/app/build.gradle.kts` menunjukkan sebelum 10 Nov 2026
`buildTypes.release` ditandatangani `signingConfigs.getByName("debug")` — yaitu debug
keystore **mesin yang dipakai saat itu**. Commit 44759ad menambahkan keystore `demo`
"agar SHA-1 build stabil dan bisa didaftarkan sebagai Android OAuth client"; SHA-1
keystore itulah yang terdaftar di Console. Artinya:

- login Google berfungsi pada APK yang ditandatangani keystore tersebut (build release
  atau build dari mesin lama), dan
- build `--debug` di LUCIFER selalu memakai `~/.android/debug.keystore` yang **tidak
  pernah** terdaftar, sehingga login Google gagal tanpa perubahan kode apa pun.

### Yang bukan penyebab (sudah diuji)

- **Dependency**: `google_sign_in` 7.2.0 dan `google_sign_in_android` 7.2.11 tidak
  berubah sejak commit pertama (`c64b2b5`). Tidak ada migrasi 6.x → 7.x di repo ini.
- **applicationId**: sempat diubah ke `com.doaibu.app` (`e63012f`) lalu dikembalikan ke
  `com.example.mobile_project_doa_ibu` (`b795db0`) pada 10 Nov 2026; HEAD sudah benar.
- **serverClientId**: tetap `782459815456-lh9l70kc3eqoblskg4gc67c6t6kg27dt` (Web client)
  dan backend memverifikasi `aud` terhadap allowlist `GOOGLE_CLIENT_IDS` — tidak
  dilonggarkan.

## 3. Perbaikan (minimal, tanpa Console)

`android/app/build.gradle.kts`:

```kotlin
buildTypes {
    debug {
        // APK debug/QA WAJIB ditandatangani keystore yang sudah terdaftar
        // (`demo`, SHA-1 00:5F:F2:…:B4), bukan ~/.android/debug.keystore mesin build.
        signingConfig = signingConfigs.getByName("demo")
    }
    release {
        signingConfig = signingConfigs.getByName("demo")
    }
}
```

`applicationId`, manifest, label, dan konfigurasi release tidak berubah.

Build: `flutter build apk --debug` →
`build/app/outputs/flutter-apk/app-debug.apk`
(SHA-256 `5FBD680072D6E39B84DD50D4BDA6487B445EED9008102D172DF33F0867518C9B`,
sertifikat `00:5F:F2:…:B4`, package `com.example.mobile_project_doa_ibu`, label `Doa Ibu`).

## 4. Verifikasi end-to-end (perangkat fisik 192.168.110.143)

Akun uji: `akunbuatpayment@gmail.com` (bukan akun produksi tim).

| Langkah | Hasil |
|---|---|
| Tap Google pada build `8F:24` | Pemilih akun muncul → pilih akun → `DEVELOPER_ERROR`, kembali ke Login, token tidak ada |
| Tap Google pada build `00:5F:F2` | Pemilih akun → consent "Allow Google to sign you in to Doa Ibu" → berhasil |
| Halaman setelah login | `Hi, yaboy neko` (katalog paket tampil) |
| `GET /api/v1/auth/me` | **HTTP 200**, `id=11`, `role=jemaah` |
| Force-stop + relaunch | sesi tetap (home langsung, tanpa landing/login) |
| Logout | kembali ke landing page; `auth_token` hilang dari `shared_preferences` |
| Login ulang (akun sama) | berhasil; `auth/me` tetap `id=11` (tidak membuat akun duplikat) |

## 5. Dampak ke update APK

- Sertifikat APK berubah untuk build **debug** (`8F:24` → `00:5F:F2`). Perangkat yang
  masih menyimpan build debug lama harus **uninstall** dulu sebelum memasang build baru
  (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`), lalu login ulang. Tidak ada data produksi
  yang perlu dihapus.
- Build **release** tidak berubah (sudah `demo`), jadi perangkat dengan APK release
  dapat menerima update biasa.
- Aplikasi varian `.qa` (bila ada di perangkat) adalah package terpisah dan tidak
  terpengaruh.

## 6. Bila ke depan ingin memakai debug keystore mesin lagi

Tanpa mengubah kode, daftarkan SHA-1 perangkat di Console: **tambahkan SHA-1
`8F:24:23:F6:26:19:2C:0C:78:08:2E:DC:03:46:04:42:29:46:C5:B4` ke client Android yang
sudah ada** (`Travel Doa Ibu - Android (debug laptop)`, package
`com.example.mobile_project_doa_ibu`) — bukan membuat client baru. Cara yang dipilih di
repo ini adalah sebaliknya: build memakai keystore yang sudah terdaftar.

## 7. Syarat backend yang harus tetap benar

- `serverClientId` aplikasi = Web client ID
  `782459815456-lh9l70kc3eqoblskg4gc67c6t6kg27dt.apps.googleusercontent.com`.
- `GOOGLE_CLIENT_IDS` di server **harus memuat** Web client ID tersebut. Backend
  memverifikasi `aud` terhadap allowlist itu (`app/Services/GoogleIdTokenVerifier.php`),
  issuer, `exp`/`iat`, dan `email_verified`; token tidak valid dijawab 422, allowlist
  kosong dijawab 503. Jangan melonggarkan validasi untuk "mengejar" login berhasil.
- Email Google yang sudah punya akun password akan dijawab 409 (tidak ada auto-link);
  akun baru dari Google mendapat role `jemaah`.

## 8. Catatan keamanan (belum diperbaiki)

`android/app/doaibu-demo.jks` beserta password-nya (`doaibu2026`) tersimpan di repo dan
dipakai untuk menandatangani build release. Siapa pun yang punya akses repo dapat
membuat APK yang diterima OAuth client ini. Sebelum publikasi: pindahkan keystore ke
secret CI, rotasi kunci, dan daftarkan SHA-1 baru di Console.

## 9. Perbaikan audit yang menyertai RCA ini

1. `lib/services/google_auth_service.dart`: `providerConfigurationError` tidak lagi
   dilaporkan sebagai "Google Play Services tidak tersedia" (pesan itu menyesatkan
   untuk kasus package/SHA-1 salah); pesan baru menyebut konfigurasi OAuth build.
   Kode SDK asli dicatat lewat `debugPrint` hanya pada build debug.
2. `lib/services/travel_api.dart`: `changePassword` tidak lagi mengembalikan
   "Password berhasil diubah." saat server 5xx atau koneksi putus — semua kegagalan
   diteruskan ke UI (fail-closed).
3. Test: `test/change_password_test.dart` (5 kasus) + penyesuaian
   `test/google_auth_service_test.dart`. `flutter analyze`: bersih; `flutter test`:
   **486/486 lulus**.
