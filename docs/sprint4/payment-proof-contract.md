# Kontrak Komponen Unggah Bukti Pembayaran (B45)

Komponen: `PaymentProofForm` / `PaymentProofPage` di `lib/ui/payment_proof_form.dart`.

## Antarmuka

```dart
PaymentProofForm(
  api: TravelApi,              // wajib
  bookingId: int,              // ID numerik pesanan dari GET /me/bookings (bukan booking_code)
  initialAmount: int?,         // opsional, mis. billing.remaining_amount
  paymentInfo: PaymentInfo?,   // opsional; bila null memuat GET /payment-info sendiri
  onSubmitted: void Function(PaymentSubmission)?, // dipanggil setelah 201/200
  onCancel: VoidCallback?,     // opsional
  pickProof: ProofFilePicker?, // opsional untuk test
)
```

Halaman penuh: `PaymentProofPage(api:, bookingId:, initialAmount:, onSubmitted:)`.

## Endpoint

`POST /api/v1/me/bookings/{id}/payments` multipart:

| Field | Aturan |
|---|---|
| `method` | `bank_transfer` atau `qris` |
| `bank_name` | wajib untuk `bank_transfer`, ≤50 karakter |
| `sender_name` | opsional, ≤100 karakter |
| `amount` | integer rupiah bulat ≥ 1.000 (tanpa pemisah/`Rp`) |
| `transferred_at` | `YYYY-MM-DD`, ≤ hari ini |
| `proof` | satu file JPG/JPEG/PNG/PDF ≤ 10 MB |

Validasi klien: `PaymentProofValidation.validateFile(name:, sizeBytes:)` menolak
> 10 MB dan ekstensi selain JPG/PNG/PDF sebelum request dikirim. 201/200 berarti
bukti tersimpan dan **pending** (menunggu verifikasi admin), bukan lunas. 422/429/5xx
ditampilkan apa adanya tanpa mengklaim sukses dan tanpa retry otomatis.

## Integrasi B45

- Form bukti **terpisah** dari form booking; jangan gabungkan field bukti ke `POST /bookings`.
- Tampilkan bila `paymentInfo.showBankOrQris == true`; bila false komponen menampilkan
  pesan belum tersedia.
- Setelah `onSubmitted(submission)`, muat ulang detail pesanan dari server; jangan mengubah
  status lokal menjadi lunas.
- `submission.status == 'pending'` dan `submission.statusLabel` berasal dari server.

## Pembayaran online (Midtrans)

- Flag `online_payment_available` dan `midtrans` dibaca dari `GET /payment-info` (tidak hardcode).
- `POST /me/bookings/{id}/online-payments` hanya mengirim `{"purpose": "full"|"dp"|"remaining"}`;
  nominal dihitung server. 201 baru, 200 reuse transaksi terbuka.
- `redirect_url` divalidasi host Midtrans lalu dibuka di browser/Custom Tab; Bearer tidak dikirim.
- Sinkronisasi `GET /me/online-payments/{order_id}` saat resume/kembali; envelope `synced=false`
  mempertahankan status terakhir dan menampilkan tombol cek ulang.
- Lanjutkan pembayaran memakai `billing.open_online_payment` (redirect_url + order_id) tanpa POST baru.
