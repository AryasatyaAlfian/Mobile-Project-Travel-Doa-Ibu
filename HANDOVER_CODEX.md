# HANDOVER_CODEX — PROTEIN Sprint 4 (per 15 Des 2026)

Dokumen ini untuk melanjutkan pekerjaan dengan Codex. Tidak memuat nilai kredensial apa pun.

## 1. Lokasi repository

**Frontend (Flutter)**
- Working copy (Pi): `/home/syahrivalputra/work/mobile-project-travel-doa-ibu`
- Branch aktif: `s4-next` (basis `origin/main` = `4732f1b`, sudah di-merge)
- Remote `origin`: https://github.com/AryasatyaAlfian/Mobile-Project-Travel-Doa-Ibu (upstream, jangan push langsung ke main)
- Remote `fork`: https://github.com/syahrivald/Mobile-Project-Travel-Doa-Ibu (push branch di sini)
- PR terbuka: #10 (`syahrivald:s4-next` → `AryasatyaAlfian:main`) — status terakhir CONFLICTING karena upstream bergerak lagi setelah PR dibuat
- Worktree worker (semua ada, jangan dihapus): `~/work/wt-a1`, `wt-ac`, `wt-ai`, `wt-auth`, `wt-b45`, `wt-b67`, `wt-f1318`, `wt-fix`, `wt-pay`, `wt-qa`, `wt-s4-final`, `wt-sos`, `wt-sos2`, `wt-ui`, `wt-vis`, `protein-qa-sync`, `protein-s2`

**Backend (Laravel)**
- Repo: https://github.com/syahrivald/Project-travel-doa-ibu
- Commit acuan bekerja: `f06c44f8b75dd36e1fbbec210dcfc721350a15b3`
- Clone referensi di Pi: `/home/syahrivalputra/work/be-ref` (HEAD `f06c44f`)
- Deployment produksi di Pi: `/home/syahrivalputra/doa-ibuu` (branch `main`, HEAD `f06c44f`, MySQL `travel_doa_ibu_20261023`), live di `https://doaibu.sangcakapuniverse.my.id`
- Instance QA terisolasi di LUCIFER: `C:\Users\syahr\protein-web-f06` (SQLite salinan, port **8001**), dibuat agar tidak menimpa `C:\Users\syahr\protein-web` (checkout lama, MySQL mati, sering 500)

## 2. Branch & commit

| Repo | Branch | Commit | Catatan |
|---|---|---|---|
| FE | `s4-next` | lihat `git log -1` (setelah commit handover ini) | berisi merge upstream `4732f1b` + Midtrans/manual + AI + SOS |
| FE | `feat/s4-b4-booking` | `5e1262c` | B4/B5 booking + e-tiket QR; **belum di-merge** (9 file konflik) |
| FE | `feat/s4-f13-f18` | `f2aeb10` | WIP FE-13/18, terhenti, belum diverifikasi |
| FE | `feat/s4-a1-sim` | `8ba3fb4` | DILEWATI: menghapus pembayaran manual yang justru diperlukan |
| FE | `feat/s4-visual-proof` | `92e6ab3` | screenshot perangkat S1–S7 + skor SSIM (< 90%) |
| FE | `feat/s4-b6-b7` | `34dd661` | sudah di-merge ke `s4-next` |
| FE | `feat/s4-pay-manual` | `6a9a409` | sudah di-merge |
| FE | `feat/s4-sos-confirm` | `7f707ba` | sudah di-merge (A06/A07) |
| BE | `main` | `f06c44f` | Midtrans Snap + payment manual + favorit |

## 3. Status implementasi

**Selesai & terverifikasi sebelumnya (pada `5c57dd5`)**
- `flutter analyze` bersih, `flutter test` 569/569 PASS
- APK debug: SHA-256 `4866b8234f18de4a88021d62663793b4993f508a8f59230230e4f7d5a0c01194`, sertifikat SHA-1 `00:5F:F2:5F:69:DE:FA:33:2E:B1:62:8E:A1:56:EE:51:3F:2B:4E:B4`
- Backend web: `POST /assistant/chat` → **200 `answered`** (login `zara@traveldoaibu.test`), `/payment-info` → `online_payment_available=true` (Midtrans Sandbox aktif di `.env` web)
- Backend QA lokal: `f06c44f` port 8001, DB sqlite, `manual_payment_available=true` (QRIS statis), AI `answered`
- Midtrans: order creation + status sync + `synced=false` + VA/`payment_code` + hapus halaman tiruan (via kode PAY-MANUAL, sebagian digantikan implementasi upstream)
- Pembayaran manual: rekening/QRIS dari `/payment-info`, upload bukti multipart (pending ≠ lunas), DP/cicilan hanya dari server
- OTP: `forgot → verify-otp → reset` dengan `reset_token` server; semua `mock_reset_token_*` dihapus
- AI: `escalated`/`refused`, `redacted` = List<String>, memori `conversation_id`, riwayat percakapan server
- SOS: `Idempotency-Key` UUID v4, `POST /me/sos/cancel`, sinkron status petugas, label "Dibatalkan oleh jemaah", A06 konfirmasi pra-kirim, A07 layar status jemaah
- Google login: root cause = keystore signing; build debug memakai `android/app/doaibu-demo.jks` (SHA-1 terdaftar). Jangan ubah `applicationId`/OAuth client.

**Belum selesai / belum terbukti**
- Setelah merge upstream `4732f1b`: 13 file konflik diselesaikan dengan **mengambil versi upstream** (booking, tiket, payment, profile). Halaman pembayaran buatan kita (`online_payment_page`, `payment_methods_page`, `payment_proof_form`) dihapus; sekarang memakai UI upstream.
- `cancelActiveSos` + `SosCancelStatus/SosCancelOutcome` di-port manual ke `travel_api.dart` versi upstream — butuh verifikasi test ulang.
- B45 (`5e1262c`) belum di-merge: e-tiket QR dari `qr_token`, billing detail, cancel via server, favorit/share.
- FE-07 (favorit/share), FE-13 (error ≠ data kosong), FE-14 (batas nama, akun nonaktif, tautkan Google), FE-15 (semua grup muthawwif), FE-16 (kalender/layer peta), FE-17 (kamera dokumen), FE-18 (hapus dua halaman login lama)
- A-31 kartu identitas, A-36 jadwal, A-38 riwayat, tracker grup
- Visual S1–S7: target 95/100 belum tercapai; skor SSIM terakhir < 90% (bukti di `docs/sprint4/device/` dan `docs/sprint4/VISUAL_SCORE.md`)
- Uji Midtrans Sandbox di perangkat (MT-01..MT-10), uji Laravel `MidtransPaymentTest`/`MobilePaymentFavoriteTest`
- Matriks 33 AC + matriks FE/MT final belum diperbarui untuk state terakhir

## 4. Known bugs / risiko

1. **PR #10 konflik** karena upstream `4732f1b` menyentuh file yang sama; merge sudah dilakukan lokal, push ulang diperlukan.
2. **Stale files di direktori build LUCIFER**: `tar` tidak menghapus file yang dihapus di repo. Setelah sync, hapus manual file yang sudah dihapus agar `analyze` tidak error (pernah terjadi pada `profile_*_payment_page.dart`, `online_payment_page.dart`, `payment_methods_page.dart`, `payment_proof_form.dart`).
3. **Test flaky**: `flutter test` kadang 568/569 lalu hijau pada run berikutnya (belum diisolasi penyebabnya).
4. **`doaibu-demo.jks` + password ada di repo** (dipakai signing debug/release). Ini celah keamanan; jangan diubah tanpa keputusan PM.
5. **QRIS pribadi PM** dipasang sebagai QRIS statis di dua backend (web publik `doa-ibuu` dan QA `protein-web-f06`) atas persetujuan PM. Ganti dengan QRIS dummy sebelum demo publik.
6. **`.env` berisi kredensial** (OpenRouter, Midtrans Sandbox). Jangan commit; backup ada: `.env.bak-ai`, `.env.bak-midtrans`.
7. Chat AI butuh PHP CA bundle di Windows: `C:\php-8.4.12\cacert.pem` + `curl.cainfo` di `php.ini` (sudah diset).
8. `.env` di LUCIFER punya `MIDTRANS_CLIENT_KEY==...` (dua `=`) pada satu versi — cek bila memakai salinan lama.

## 5. Cara menjalankan

**Laravel (QA, LUCIFER)**
```
cd /d C:\Users\syahr\protein-web-f06
C:\php-8.4.12\php.exe artisan config:clear
C:\php-8.4.12\php.exe artisan migrate --force   (DB sqlite salinan)
C:\php-8.4.12\php.exe artisan serve --host=127.0.0.1 --port=8001
```
Deployment Pi: `~/scripts/auto-deploy-doaibu.sh` (cron), project `~/doa-ibuu`.

**Flutter (LUCIFER)**
```
C:\src\flutter\bin\flutter.bat analyze
C:\src\flutter\bin\flutter.bat test
C:\src\flutter\bin\flutter.bat build apk --debug
```
Gunakan direktori kerja terpisah per worker agar tidak saling menimpa.

**ADB**
```
adb connect 192.168.110.143:5555
adb -s 192.168.110.143:5555 reverse tcp:8000 tcp:8001
adb shell wm size 804x1748     # untuk parity visual
adb shell wm size reset
```

**Akses host**
- LUCIFER: `ssh syahr@192.168.0.103` (LAN, saat di kos) atau `ssh lucifer-tunnel` (Cloudflare; sering `websocket: bad handshake`)
- Pi ↔ pc-lab: `ssh pc-lab` (jangan lewat LAN/IP 192.168.x)

## 6. Konfigurasi environment (lokasi saja, tanpa nilai)

| Item | Lokasi |
|---|---|
| `.env` web produksi | `/home/syahrivalputra/doa-ibuu/.env` (backup `.env.bak-midtrans`) |
| `.env` QA LUCIFER | `C:\Users\syahr\protein-web-f06\.env` (backup `.env.bak-ai`) |
| Keystore signing | `android/app/doaibu-demo.jks` (SHA-1 `00:5F:F2:5F:69:DE:FA:33:2E:B1:62:8E:A1:56:EE:51:3F:2B:4E:B4`) |
| Keystore QA (tidak dipakai) | `~/.config/protein/qa-debug.keystore` (SHA-1 `56:FF:65:C0:…:83`) |
| QRIS statis | `storage/app/public/payment/qris-dummy.png` di kedua backend |
| Referensi Figma | `/home/syahrivalputra/work/protein-sprint4/figma-package/PROTEIN_SPRINT4_FIGMA_REFERENCE_PACKAGE/` (7 PNG 804×1748 + spec) |
| Bukti visual | `docs/sprint4/device/`, `docs/sprint4/VISUAL_SCORE.md` |
| Handover lama | `/home/syahrivalputra/work/protein-sprint4/HANDOVER_SPRINT4.md` |

## 7. Hasil testing terakhir

- Pada `5c57dd5`: `flutter analyze` bersih; `flutter test` **569/569 PASS**; APK debug terverifikasi (SHA-256 & sertifikat di atas).
- Backend web: login `200`, `assistant/chat` `200 answered` (161–163 karakter), `/payment-info` `online=true manual=true` (setelah QRIS dipasang).
- Backend QA 8001: `payment-info` `online=true manual=true qris HTTP 200`.
- Setelah merge upstream `4732f1b` + port `cancelActiveSos`: **belum diverifikasi ulang** (analyze/test belum hijau). Jalankan gate dulu sebelum membuat APK baru.

## 8. Langkah pertama untuk Codex

1. `flutter analyze` → perbaiki sisa error (terutama `travel_api.dart`, `assistant_api.dart`, test yang menunjuk halaman yang dihapus).
2. `flutter test` sampai hijau; catat jumlah.
3. Integrasikan `feat/s4-b4-booking` (`5e1262c`) secara manual di atas `s4-next` (jangan cherry-pick mentah).
4. Selesaikan FE-13/14/15/16/17/18, A-31/A-36/A-38, tracker.
5. Push `s4-next` ke fork, buka PR baru (jangan merge ke main).
