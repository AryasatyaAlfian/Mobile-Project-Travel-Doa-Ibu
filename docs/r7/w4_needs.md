# W4 — kebutuhan API / kontrak untuk W2 (Tiket & sisa FE)

Tidak ada method baru yang wajib ditambahkan ke `travel_api.dart` / `api_client.dart`
untuk pekerjaan W4; semua alur di `ticket_page.dart`, `eticket_view_page.dart`, dan
`package_detail_page.dart` memakai method yang sudah ada.

## Method yang dipakai W4 (sudah ada)

- `myBookings()` — `GET /me/bookings` (semua halaman).
- `cancelBooking(bookingId)` — `POST /me/bookings/{id}/cancel` (satu kali per aksi).
- `bookingTicket(bookingId)` — `GET /bookings/{id}/ticket` untuk `qr_token` resmi.
- `favoritePackages()` — `GET /me/favorites`; `setPackageFavorite(slug, favorite)` —
  `PUT/DELETE /me/favorites/{slug}`.
- `package(slug)` — `GET /packages/{slug}` (termasuk `share_url`, `share_text`).

## Kontrak data yang diandalkan

- Item `GET /me/bookings`:
  `status`, `status_group`, `status_label`, `can_cancel`, `paid_at`,
  `billing.price_per_person`, `billing.total_price`, `billing.paid_amount`,
  `billing.remaining_amount`, `billing.payment_status`,
  `billing.payment_status_label`, `billing.open_online_payment` (objek/non-null =
  ada tagihan online berjalan), `ticket.ticket_number`, `ticket.qr_token` (bila ada).
- `billing.open_online_payment` diharapkan memuat `redirect_url` dan `is_production`
  (bentuk `OnlinePaymentResource`). Tombol **Lanjutkan pembayaran** di Detail Order
  membuka `redirect_url` itu langsung lewat `MidtransRedirect.validate` (host HTTPS
  Midtrans) tanpa memanggil `POST /me/bookings/{id}/online-payments`, sehingga tidak
  membuat tagihan ganda. Bila `redirect_url` tidak ada/tidak valid, UI hanya memberi
  pesan aman dan tidak POST.
- Pembatalan: error 422 dibaca dari `errors.booking[]` (atau `message`); UI
  menampilkan pesan itu dan memuat ulang `GET /me/bookings`. Timeout diperlakukan
  sebagai status belum pasti (bukan sukses) lalu memuat ulang daftar.

## Catatan / celah kontrak (opsional untuk BE/W2)

1. `GET /me/bookings` saat ini (`ticket` di `BookingInquiryResource`) hanya mengirim
   `qr_url`, belum `qr_token`. W4 karena itu selalu memanggil
   `GET /bookings/{id}/ticket` saat membuka E-Tiket. Bila ingin satu panggilan,
   tambahkan `qr_token` pada objek `ticket` di daftar (tanpa mengubah aturan izin).
2. `GET /bookings/{id}/ticket` tidak memiliki `share_url` / `share_text`. Tombol
   Bagikan/Unduh palsu di E-Tiket sudah dihapus; E-Tiket belum punya tombol bagikan
   resmi sampai backend menyediakan data berbagi untuk tiket (atau master memutuskan
   memakai `share_url` paket). Paket Detail sudah memakai `share_url`/`share_text`
   dari `PackageResource` melalui lembar berbagi sistem.
3. `bookingTicket()` di W2 mengembalikan `data`; W4 membutuhkan `status`,
   `qr_token`, `ticket_number`, `seat_number`, `baggage_allowance`,
   `flight_numbers`, `transit_info`, `airlines` apa adanya dari
   `BookingTicketResource` (sudah sesuai referensi BE).
