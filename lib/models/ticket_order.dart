import 'models.dart';

/// Format nominal rupiah tanpa desimal, dengan pemisah ribuan titik.
String formatRupiah(num? amount) {
  if (amount == null) return 'Belum tersedia';
  final rounded = amount.round();
  final digits = rounded.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return '${rounded < 0 ? '-' : ''}Rp $buffer';
}

/// Model data untuk pesanan tiket jemaah.
/// Sumber kebenaran adalah respons server (`GET /me/bookings`, `GET /bookings/{id}/ticket`).
/// Tidak ada status transaksi lokal atau data contoh di model ini.
class TicketOrder {
  TicketOrder({
    required this.id,
    required this.route,
    required this.packageName,
    required this.status,
    required this.airline,
    this.airlines = const [],
    required this.flightNumber,
    required this.departureSchedule,
    required this.flightRoute,
    required this.departureAirport,
    required this.arrivalAirport,
    required this.arrivalSchedule,
    required this.flightDuration,
    required this.passengerName,
    this.passengerType = 'Dewasa',
    this.cabinBaggage = 'Belum tersedia',
    this.checkedBaggage = 'Belum tersedia',
    this.seatInfo = 'Belum tersedia',
    required this.imageUrl,
    this.hotels = const [],
    this.hotelsConfirmed,
    this.airlinesConfirmed,
    this.accommodationUpdatedAt,
    this.backendBookingId,
    this.canCancel = false,
    this.backendStatusLabel,
    this.statusGroup,
    this.paymentStatus,
    this.paymentStatusLabel,
    this.pricePerPerson,
    this.totalPrice,
    this.amountDue,
    this.paidAmount,
    this.paidAt,
    this.openOnlinePayment,
    this.participantCount,
    this.roomTypeValue,
    this.returnDate,
    this.paymentMethodName,
    this.whatsappGroupUrlValue,
    this.tourLeaderNameValue,
    this.serverTicketNumber,
    this.qrToken,
    this.transitInfoValue,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);

  final String id;
  final String route;
  final String packageName;

  /// Status langsung dari backend Laravel:
  /// `new`, `contacted`, `followed_up`, `booked`, `cancelled`.
  final String status;

  final String airline;
  final List<String> airlines;
  final String flightNumber;
  final String departureSchedule;
  final String flightRoute;
  final String departureAirport;
  final String arrivalAirport;
  final String arrivalSchedule;
  final String flightDuration;

  final String passengerName;
  final String passengerType;
  final String cabinBaggage;
  final String checkedBaggage;
  final String seatInfo;
  final String imageUrl;
  final List<OutlineItem> hotels;
  final bool? hotelsConfirmed;
  final bool? airlinesConfirmed;
  final String? accommodationUpdatedAt;
  final int? backendBookingId;

  /// Hanya true bila server mengizinkan pembatalan jemaah (`can_cancel`).
  final bool canCancel;
  final String? backendStatusLabel;
  final String? statusGroup;
  final String? paymentStatus;
  final String? paymentStatusLabel;

  /// `billing.price_per_person` dari server.
  final double? pricePerPerson;

  /// `billing.total_price` dari server.
  final double? totalPrice;

  /// `billing.remaining_amount` dari server (sisa tagihan).
  final double? amountDue;

  /// `billing.paid_amount` dari server (jumlah terverifikasi).
  final double? paidAmount;

  /// `paid_at` dari server, null bila belum ada pembayaran terverifikasi.
  final String? paidAt;

  /// `billing.open_online_payment` dari server; null bila tidak ada tagihan online berjalan.
  final Map<String, dynamic>? openOnlinePayment;

  final int? participantCount;
  final String? roomTypeValue;
  final String? returnDate;
  final String? paymentMethodName;
  final String? whatsappGroupUrlValue;
  final String? tourLeaderNameValue;
  final String? serverTicketNumber;

  /// `ticket.qr_token` resmi dari server; null bila belum dikonfirmasi.
  final String? qrToken;
  final String? transitInfoValue;
  final DateTime createdAt;

  bool get hasOpenOnlinePayment => openOnlinePayment != null;

  /// Aturan UI: batalkan hanya jika `can_cancel == true` dan tidak ada
  /// pembayaran online yang masih berjalan.
  bool get canCancelNow => canCancel && !hasOpenOnlinePayment && !isCancelled;

  bool get isBooked => status == 'booked';
  bool get isCancelled => status == 'cancelled' || statusGroup == 'cancelled';
  bool get isCompleted => statusGroup == 'completed';

  /// QR check-in hanya untuk pemesanan berstatus `booked` dengan token resmi.
  bool get hasOfficialQr =>
      isBooked && qrToken != null && qrToken!.trim().isNotEmpty;

  bool get isPendingPayment =>
      !isCancelled &&
      (paymentStatus == 'unpaid' ||
          paymentStatus == 'waiting_verification' ||
          status == 'new' ||
          status == 'contacted' ||
          status == 'followed_up');
  bool get isConfirmed => isBooked;

  String get statusLabel {
    if (backendStatusLabel != null && backendStatusLabel!.isNotEmpty) {
      return backendStatusLabel!;
    }
    switch (status) {
      case 'new':
        return 'Menunggu konfirmasi admin';
      case 'contacted':
        return 'Sudah dihubungi admin';
      case 'followed_up':
        return 'Sedang ditindaklanjuti';
      case 'booked':
        return 'Terkonfirmasi';
      case 'cancelled':
        return 'Dibatalkan';
      default:
        return status.isEmpty ? 'Status belum tersedia' : status;
    }
  }

  /// Kode booking resmi dari server (tanpa menambah awalan buatan).
  String get bookingCode => id;
  String get ticketNumber => serverTicketNumber ?? '';

  String get transitInfo =>
      (transitInfoValue != null && transitInfoValue!.trim().isNotEmpty)
      ? transitInfoValue!.trim()
      : 'Belum tersedia';

  String get routeDescription =>
      flightRoute.trim().isNotEmpty && flightRoute.trim() != '-'
      ? flightRoute.trim()
      : 'Belum tersedia';

  String get flightCode =>
      flightNumber.trim().isEmpty ? 'Belum tersedia' : flightNumber.trim();
  String get flightCodePair => flightCode;
  String get seatNumber =>
      seatInfo.trim().isEmpty ? 'Belum tersedia' : seatInfo.trim();

  String get baggageAllowance =>
      checkedBaggage.trim().isEmpty ? 'Belum tersedia' : checkedBaggage.trim();
  String get baggageWeight => baggageAllowance;

  String get whatsappGroupUrl => whatsappGroupUrlValue ?? '';
  String get tourLeaderName => tourLeaderNameValue ?? 'Belum tersedia';
  String get tourLeaderRole => 'Tour Leader';
  String get paymentMethod => paymentMethodName ?? 'Belum tersedia';
  String get totalPaidFormatted => formatRupiah(paidAmount);
  String get totalPriceFormatted => formatRupiah(totalPrice);
  String get pricePerPersonFormatted => formatRupiah(pricePerPerson);
  String get remainingFormatted => formatRupiah(amountDue);
  String get roomType => roomTypeValue ?? 'Belum tersedia';
  String get returnDateFormatted => returnDate ?? 'Belum tersedia';

  TicketOrder copyWith({
    String? id,
    String? route,
    String? packageName,
    String? status,
    String? airline,
    List<String>? airlines,
    String? flightNumber,
    String? departureSchedule,
    String? flightRoute,
    String? departureAirport,
    String? arrivalAirport,
    String? arrivalSchedule,
    String? flightDuration,
    String? passengerName,
    String? passengerType,
    String? cabinBaggage,
    String? checkedBaggage,
    String? seatInfo,
    String? imageUrl,
    List<OutlineItem>? hotels,
    bool? hotelsConfirmed,
    bool? airlinesConfirmed,
    String? accommodationUpdatedAt,
    int? backendBookingId,
    bool? canCancel,
    String? backendStatusLabel,
    String? statusGroup,
    String? paymentStatus,
    String? paymentStatusLabel,
    double? pricePerPerson,
    double? totalPrice,
    double? amountDue,
    double? paidAmount,
    String? paidAt,
    Map<String, dynamic>? openOnlinePayment,
    bool clearOpenOnlinePayment = false,
    int? participantCount,
    String? roomTypeValue,
    String? returnDate,
    String? paymentMethodName,
    String? whatsappGroupUrlValue,
    String? tourLeaderNameValue,
    String? serverTicketNumber,
    String? qrToken,
    bool clearQrToken = false,
    String? transitInfoValue,
    DateTime? createdAt,
  }) {
    return TicketOrder(
      id: id ?? this.id,
      route: route ?? this.route,
      packageName: packageName ?? this.packageName,
      status: status ?? this.status,
      airline: airline ?? this.airline,
      airlines: airlines ?? this.airlines,
      flightNumber: flightNumber ?? this.flightNumber,
      departureSchedule: departureSchedule ?? this.departureSchedule,
      flightRoute: flightRoute ?? this.flightRoute,
      departureAirport: departureAirport ?? this.departureAirport,
      arrivalAirport: arrivalAirport ?? this.arrivalAirport,
      arrivalSchedule: arrivalSchedule ?? this.arrivalSchedule,
      flightDuration: flightDuration ?? this.flightDuration,
      passengerName: passengerName ?? this.passengerName,
      passengerType: passengerType ?? this.passengerType,
      cabinBaggage: cabinBaggage ?? this.cabinBaggage,
      checkedBaggage: checkedBaggage ?? this.checkedBaggage,
      seatInfo: seatInfo ?? this.seatInfo,
      imageUrl: imageUrl ?? this.imageUrl,
      hotels: hotels ?? this.hotels,
      hotelsConfirmed: hotelsConfirmed ?? this.hotelsConfirmed,
      airlinesConfirmed: airlinesConfirmed ?? this.airlinesConfirmed,
      accommodationUpdatedAt:
          accommodationUpdatedAt ?? this.accommodationUpdatedAt,
      backendBookingId: backendBookingId ?? this.backendBookingId,
      canCancel: canCancel ?? this.canCancel,
      backendStatusLabel: backendStatusLabel ?? this.backendStatusLabel,
      statusGroup: statusGroup ?? this.statusGroup,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paymentStatusLabel: paymentStatusLabel ?? this.paymentStatusLabel,
      pricePerPerson: pricePerPerson ?? this.pricePerPerson,
      totalPrice: totalPrice ?? this.totalPrice,
      amountDue: amountDue ?? this.amountDue,
      paidAmount: paidAmount ?? this.paidAmount,
      paidAt: paidAt ?? this.paidAt,
      openOnlinePayment: clearOpenOnlinePayment
          ? null
          : (openOnlinePayment ?? this.openOnlinePayment),
      participantCount: participantCount ?? this.participantCount,
      roomTypeValue: roomTypeValue ?? this.roomTypeValue,
      returnDate: returnDate ?? this.returnDate,
      paymentMethodName: paymentMethodName ?? this.paymentMethodName,
      whatsappGroupUrlValue:
          whatsappGroupUrlValue ?? this.whatsappGroupUrlValue,
      tourLeaderNameValue: tourLeaderNameValue ?? this.tourLeaderNameValue,
      serverTicketNumber: serverTicketNumber ?? this.serverTicketNumber,
      qrToken: clearQrToken ? null : (qrToken ?? this.qrToken),
      transitInfoValue: transitInfoValue ?? this.transitInfoValue,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'route': route,
    'package_name': packageName,
    'status': status,
    'airline': airline,
    if (airlines.isNotEmpty) 'airlines': airlines,
    'flight_number': flightNumber,
    'departure_schedule': departureSchedule,
    'flight_route': flightRoute,
    'departure_airport': departureAirport,
    'arrival_airport': arrivalAirport,
    'arrival_schedule': arrivalSchedule,
    'flight_duration': flightDuration,
    'passenger_name': passengerName,
    'passenger_type': passengerType,
    'cabin_baggage': cabinBaggage,
    'checked_baggage': checkedBaggage,
    'seat_info': seatInfo,
    'image_url': imageUrl,
    if (hotels.isNotEmpty) 'hotels': hotels.map((h) => h.toJson()).toList(),
    if (hotelsConfirmed != null) 'hotels_confirmed': hotelsConfirmed,
    if (airlinesConfirmed != null) 'airlines_confirmed': airlinesConfirmed,
    if (accommodationUpdatedAt != null)
      'accommodation_updated_at': accommodationUpdatedAt,
    if (backendBookingId != null) 'backend_booking_id': backendBookingId,
    'can_cancel': canCancel,
    if (backendStatusLabel != null) 'backend_status_label': backendStatusLabel,
    if (statusGroup != null) 'status_group': statusGroup,
    if (paymentStatus != null) 'payment_status': paymentStatus,
    if (paymentStatusLabel != null) 'payment_status_label': paymentStatusLabel,
    if (pricePerPerson != null) 'price_per_person': pricePerPerson,
    if (totalPrice != null) 'total_price': totalPrice,
    if (amountDue != null) 'amount_due': amountDue,
    if (paidAmount != null) 'paid_amount': paidAmount,
    if (paidAt != null) 'paid_at': paidAt,
    if (openOnlinePayment != null) 'open_online_payment': openOnlinePayment,
    if (participantCount != null) 'participant_count': participantCount,
    if (roomTypeValue != null) 'room_type_value': roomTypeValue,
    if (returnDate != null) 'return_date': returnDate,
    if (paymentMethodName != null) 'payment_method_name': paymentMethodName,
    if (whatsappGroupUrlValue != null)
      'whatsapp_group_url': whatsappGroupUrlValue,
    if (tourLeaderNameValue != null) 'tour_leader_name': tourLeaderNameValue,
    if (serverTicketNumber != null) 'server_ticket_number': serverTicketNumber,
    if (qrToken != null) 'qr_token': qrToken,
    if (transitInfoValue != null) 'transit_info': transitInfoValue,
    'created_at': createdAt.toIso8601String(),
  };

  factory TicketOrder.fromJson(Map<String, dynamic> json) {
    final rawAirlines =
        (json['airlines'] as List?)?.map((e) => '$e').toList() ??
        const <String>[];
    final singleAirline = json['airline'] as String?;
    final resolvedAirline =
        singleAirline ?? (rawAirlines.isNotEmpty ? rawAirlines.first : '');
    final List<String> effectiveAirlines = rawAirlines.isNotEmpty
        ? rawAirlines
        : (singleAirline != null && singleAirline.isNotEmpty
              ? [singleAirline]
              : const <String>[]);
    final rawOpenPayment = json['open_online_payment'];

    return TicketOrder(
      id: json['id'] as String,
      route: json['route'] as String? ?? '-',
      packageName: json['package_name'] as String? ?? '-',
      status: json['status'] as String? ?? '',
      airline: resolvedAirline,
      airlines: effectiveAirlines,
      flightNumber: json['flight_number'] as String? ?? '',
      departureSchedule: json['departure_schedule'] as String? ?? '-',
      flightRoute: json['flight_route'] as String? ?? '-',
      departureAirport: json['departure_airport'] as String? ?? '-',
      arrivalAirport: json['arrival_airport'] as String? ?? '-',
      arrivalSchedule: json['arrival_schedule'] as String? ?? '-',
      flightDuration: json['flight_duration'] as String? ?? '-',
      passengerName: json['passenger_name'] as String? ?? '-',
      passengerType: json['passenger_type'] as String? ?? 'Dewasa',
      cabinBaggage: json['cabin_baggage'] as String? ?? 'Belum tersedia',
      checkedBaggage: json['checked_baggage'] as String? ?? 'Belum tersedia',
      seatInfo: json['seat_info'] as String? ?? 'Belum tersedia',
      imageUrl: json['image_url'] as String? ?? '',
      hotels:
          (json['hotels'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(OutlineItem.fromJson)
              .toList() ??
          const [],
      hotelsConfirmed: json['hotels_confirmed'] as bool?,
      airlinesConfirmed: json['airlines_confirmed'] as bool?,
      accommodationUpdatedAt: json['accommodation_updated_at'] as String?,
      backendBookingId: (json['backend_booking_id'] as num?)?.toInt(),
      canCancel: json['can_cancel'] as bool? ?? false,
      backendStatusLabel: json['backend_status_label'] as String?,
      statusGroup: json['status_group'] as String?,
      paymentStatus: json['payment_status'] as String?,
      paymentStatusLabel: json['payment_status_label'] as String?,
      pricePerPerson: (json['price_per_person'] as num?)?.toDouble(),
      totalPrice: (json['total_price'] as num?)?.toDouble(),
      amountDue: (json['amount_due'] as num?)?.toDouble(),
      paidAmount: (json['paid_amount'] as num?)?.toDouble(),
      paidAt: json['paid_at'] as String?,
      openOnlinePayment: rawOpenPayment is Map
          ? rawOpenPayment.cast<String, dynamic>()
          : null,
      participantCount: (json['participant_count'] as num?)?.toInt(),
      roomTypeValue: json['room_type_value'] as String?,
      returnDate: json['return_date'] as String?,
      paymentMethodName: json['payment_method_name'] as String?,
      whatsappGroupUrlValue: json['whatsapp_group_url'] as String?,
      tourLeaderNameValue: json['tour_leader_name'] as String?,
      serverTicketNumber: json['server_ticket_number'] as String?,
      qrToken: json['qr_token'] as String?,
      transitInfoValue: json['transit_info'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'] as String)
          : null,
    );
  }
}
