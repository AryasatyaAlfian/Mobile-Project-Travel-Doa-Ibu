import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';

import '../core/smooth_page_route.dart';
import '../core/storage/app_storage.dart';
import '../models/models.dart';
import '../models/payment_models.dart';
import '../models/ticket_order.dart';
import '../services/midtrans_redirect.dart';
import '../services/travel_api.dart';
import 'eticket_view_page.dart';
import 'widgets/order_payment_dialog.dart';
import 'widgets/skeleton_view.dart';

/// Elysian Horizon — Halaman Tiket Saya (Tiket, Riwayat Order, Detail Order)
/// Mengimplementasikan 3 sub-tab dengan transisi animasi halus (smooth slide & fade)
/// dan 100% presisi visual sesuai desain Figma.
class TicketPage extends StatefulWidget {
  const TicketPage({
    super.key,
    this.initialTab = 0,
    this.initialTicketId,
    this.api,
    this.isLoading = false,
  });

  final int initialTab;
  final String? initialTicketId;
  final TravelApi? api;
  final bool isLoading;

  @override
  State<TicketPage> createState() => _TicketPageState();
}

class _TicketPageState extends State<TicketPage> with WidgetsBindingObserver {
  late final PageController _pageController;
  int _currentTab = 0;
  bool _isLoading = false;
  String? _loadError;

  List<TicketOrder> _activeTickets = [];
  List<TicketOrder> _completedTickets = [];
  TicketOrder? _selectedTicket;
  bool _openedFromTicketPage = false;
  String? _cancellingTicketId;
  bool _needsSignIn = false;
  String? _loadedAccountKey;
  int _loadSeq = 0;
  final Map<String, String> _onlineSyncNotices = {};
  final Map<String, OnlinePayment> _syncedOnlinePayments = {};
  final Set<String> _onlineSyncInFlight = {};

  static const Color _gold = Color(0xFFECC485);
  static const Color _ink = Color(0xFF1F1F1F);
  static const Color _bg = Color(0xFFFFF8EC);

  @override
  void initState() {
    super.initState();
    _isLoading = widget.isLoading;
    if (widget.api != null) _isLoading = true;
    _currentTab = widget.initialTicketId == null
        ? widget.initialTab.clamp(0, 2)
        : 2;
    _pageController = PageController(initialPage: _currentTab);
    WidgetsBinding.instance.addObserver(this);
    TravelApi.userNotifier.addListener(_onAccountChanged);
    if (!widget.isLoading) _loadTickets();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Kembali dari halaman pembayaran/checkout: segarkan status dari server.
    if (state == AppLifecycleState.resumed && _hasSession && !_isLoading) {
      _loadTickets();
    }
  }

  /// Identitas akun yang sedang login; dipakai untuk membuang state saat akun berganti.
  String? get _accountKey {
    final user = TravelApi.userNotifier.value;
    if (user != null) return 'user:${user.id}';
    final token = widget.api?.client.token;
    if (token != null && token.isNotEmpty) return 'token:$token';
    return null;
  }

  bool get _hasSession => widget.api != null && _accountKey != null;

  void _onAccountChanged() {
    if (!mounted) return;
    if (_accountKey == _loadedAccountKey && _hasSession) return;
    setState(() {
      _activeTickets = [];
      _completedTickets = [];
      _selectedTicket = null;
      _openedFromTicketPage = false;
      _cancellingTicketId = null;
      _loadedAccountKey = null;
      _loadError = null;
      _onlineSyncNotices.clear();
      _syncedOnlinePayments.clear();
      _onlineSyncInFlight.clear();
    });
    if (_hasSession) {
      _loadTickets();
    } else {
      setState(() {
        _needsSignIn = true;
        _isLoading = false;
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Precache background dan asset lokal ke memory cache agar langsung muncul instan
    precacheImage(const AssetImage('assets/images/Background.webp'), context);
    precacheImage(const AssetImage('assets/images/Background.png'), context);
    precacheImage(const AssetImage('assets/images/mecca.jpg'), context);
    precacheImage(const AssetImage('assets/images/fuji.jpg'), context);
  }

  Future<void> _handleRefresh() async {
    await _loadTickets();
  }

  Future<void> _loadTickets({bool syncOnlinePayments = true}) async {
    final seq = ++_loadSeq;
    if (!_hasSession) {
      if (mounted) {
        setState(() {
          _activeTickets = [];
          _completedTickets = [];
          _selectedTicket = null;
          _openedFromTicketPage = false;
          _needsSignIn = true;
          _isLoading = false;
          _loadError = null;
          _loadedAccountKey = null;
          _onlineSyncNotices.clear();
          _syncedOnlinePayments.clear();
          _onlineSyncInFlight.clear();
        });
      }
      return;
    }
    final accountKey = _accountKey!;
    final accountChanged =
        _loadedAccountKey != null && _loadedAccountKey != accountKey;
    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
        _needsSignIn = false;
        if (accountChanged) {
          _activeTickets = [];
          _completedTickets = [];
          _selectedTicket = null;
          _openedFromTicketPage = false;
          _onlineSyncNotices.clear();
          _syncedOnlinePayments.clear();
          _onlineSyncInFlight.clear();
        }
      });
    }
    try {
      final bookings = await widget.api!.myBookings();
      if (!mounted || seq != _loadSeq || _accountKey != accountKey) return;
      final orders = bookings.map(_fromBooking).toList();
      _activeTickets = orders.where((ticket) {
        return ticket.statusGroup != 'completed' &&
            ticket.statusGroup != 'cancelled';
      }).toList();
      _completedTickets = orders.where((ticket) {
        return ticket.statusGroup == 'completed' ||
            ticket.statusGroup == 'cancelled';
      }).toList();
      _loadedAccountKey = accountKey;

      final selectedId = widget.initialTicketId ?? _selectedTicket?.id;
      if (selectedId != null) {
        TicketOrder? match;
        for (final ticket in [..._activeTickets, ..._completedTickets]) {
          if (ticket.id == selectedId) {
            match = ticket;
            break;
          }
        }
        if (match != null) {
          _selectedTicket = match;
          _markAccommodationSeen(match);
        } else if (_selectedTicket != null) {
          _selectedTicket = null;
          _openedFromTicketPage = false;
        }
      }
    } on ApiException catch (error) {
      if (!mounted || seq != _loadSeq) return;
      if (error.statusCode == 401) {
        _activeTickets = [];
        _completedTickets = [];
        _selectedTicket = null;
        _openedFromTicketPage = false;
        _loadedAccountKey = null;
        _needsSignIn = true;
        _loadError = null;
      } else {
        _loadError = error.message;
      }
    } catch (_) {
      if (!mounted || seq != _loadSeq) return;
      _loadError = 'Pesanan gagal dimuat. Periksa koneksi lalu coba lagi.';
    } finally {
      if (mounted && seq == _loadSeq) {
        setState(() => _isLoading = false);
      }
    }
    if (!syncOnlinePayments) return;
    if (!mounted || seq != _loadSeq || _loadError != null || !_hasSession) {
      return;
    }
    await _syncOpenOnlinePayments();
  }

  String _onlineOrderId(Map<String, dynamic>? open) {
    if (open == null) return '';
    final raw = open['order_id'];
    return raw == null ? '' : '$raw'.trim();
  }

  OnlinePayment? _effectiveOnlinePayment(TicketOrder ticket) {
    final raw = ticket.openOnlinePayment;
    if (raw == null) return null;
    final orderId = _onlineOrderId(raw);
    if (orderId.isNotEmpty) {
      final synced = _syncedOnlinePayments[orderId];
      if (synced != null) return synced;
    }
    try {
      return OnlinePayment.fromJson(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> _syncOpenOnlinePayments({String? onlyOrderId}) async {
    final api = widget.api;
    if (api == null || !_hasSession) return;
    final accountKey = _accountKey!;
    final entries = <String, OnlinePayment>{};
    final tickets = <TicketOrder>[
      ..._activeTickets,
      ..._completedTickets,
      ?_selectedTicket,
    ];
    for (final ticket in tickets) {
      final raw = ticket.openOnlinePayment;
      if (raw == null) continue;
      final orderId = _onlineOrderId(raw);
      if (orderId.isEmpty) continue;
      if (onlyOrderId != null && orderId != onlyOrderId) continue;
      if (entries.containsKey(orderId)) continue;
      try {
        entries[orderId] = OnlinePayment.fromJson(raw);
      } catch (_) {
        // Bentuk data tidak dikenal: biarkan tampilan memakai data terakhir.
      }
    }
    var needsReload = false;
    for (final entry in entries.entries) {
      final orderId = entry.key;
      if (_onlineSyncInFlight.contains(orderId)) continue;
      _onlineSyncInFlight.add(orderId);
      try {
        final result = await api.syncOnlinePayment(orderId);
        if (!mounted || _accountKey != accountKey) return;
        if (!result.synced) {
          setState(() {
            _onlineSyncNotices[orderId] = result.statusNotice.isNotEmpty
                ? result.statusNotice
                : 'Status terbaru belum dapat diperiksa';
          });
          continue;
        }
        setState(() {
          _onlineSyncNotices.remove(orderId);
          _syncedOnlinePayments[orderId] = result.payment;
        });
        if (result.payment.isFinal ||
            result.payment.status != entry.value.status) {
          needsReload = true;
        }
      } on OnlinePaymentException catch (error) {
        if (error.kind == OnlinePaymentErrorKind.staleAccount) continue;
        if (!mounted || _accountKey != accountKey) return;
        setState(() {
          _onlineSyncNotices[orderId] = 'Status terbaru belum dapat diperiksa';
        });
      } on ApiException catch (_) {
        if (!mounted || _accountKey != accountKey) return;
        setState(() {
          _onlineSyncNotices[orderId] = 'Status terbaru belum dapat diperiksa';
        });
      } catch (_) {
        if (!mounted || _accountKey != accountKey) return;
        setState(() {
          _onlineSyncNotices[orderId] = 'Status terbaru belum dapat diperiksa';
        });
      } finally {
        _onlineSyncInFlight.remove(orderId);
      }
    }
    if (needsReload && mounted && _accountKey == accountKey) {
      await _loadTickets(syncOnlinePayments: false);
    }
  }

  Future<void> _retryOnlineSync(String orderId) async {
    await _syncOpenOnlinePayments(onlyOrderId: orderId);
  }

  bool _hasActiveOnlineSyncNotice() {
    final tickets = <TicketOrder>[
      ..._activeTickets,
      ..._completedTickets,
      ?_selectedTicket,
    ];
    for (final ticket in tickets) {
      final orderId = _onlineOrderId(ticket.openOnlinePayment);
      if (orderId.isNotEmpty && _onlineSyncNotices.containsKey(orderId)) {
        return true;
      }
    }
    return false;
  }

  TicketOrder _fromBooking(Map<String, dynamic> booking) {
    final departure =
        (booking['departure_group'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final billing =
        (booking['billing'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final ticket =
        (booking['ticket'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final rawDate =
        (departure['departure_date'] ??
                booking['preferred_date'] ??
                booking['created_at'])
            ?.toString();
    final date = rawDate == null ? null : DateTime.tryParse(rawDate);
    final createdAtRaw = booking['created_at']?.toString();
    final packageName =
        (booking['package_name'] ??
                (booking['package'] as Map?)?['name'] ??
                '-')
            .toString();
    final rawAirlines = departure['airlines'] ?? ticket['airlines'];
    final airlines = rawAirlines is List
        ? rawAirlines.map((value) => '$value').toList()
        : const <String>[];
    final flights = departure['flight_numbers'] ?? ticket['flight_numbers'];
    final flightNumber = flights is List
        ? flights.map((value) => '$value').join(', ')
        : (flights?.toString() ?? '');
    final rawOpenPayment = billing['open_online_payment'];
    final openPayment = rawOpenPayment is Map
        ? rawOpenPayment.cast<String, dynamic>()
        : null;
    final rawHotels = departure['hotels'];
    final hotels = rawHotels is List
        ? rawHotels
              .whereType<Map>()
              .map((item) => OutlineItem.fromJson(item.cast<String, dynamic>()))
              .toList()
        : const <OutlineItem>[];
    return TicketOrder(
      id: (booking['booking_code'] ?? booking['id'] ?? '-').toString(),
      route: packageName,
      packageName: packageName,
      status: (booking['status'] ?? '').toString(),
      airline: airlines.isEmpty
          ? (ticket['airline']?.toString() ?? 'Belum tersedia')
          : airlines.first,
      airlines: airlines,
      flightNumber: flightNumber,
      departureSchedule: date == null
          ? '-'
          : '${date.day}/${date.month}/${date.year}',
      flightRoute: (ticket['flight_route'] ?? booking['flight_route'] ?? '-')
          .toString(),
      departureAirport: '-',
      arrivalAirport: '-',
      arrivalSchedule: '-',
      flightDuration: '-',
      passengerName: (booking['customer_name'] ?? '-').toString(),
      imageUrl: 'assets/images/Background.webp',
      createdAt: createdAtRaw == null
          ? (date ?? DateTime.fromMillisecondsSinceEpoch(0))
          : (DateTime.tryParse(createdAtRaw) ??
                date ??
                DateTime.fromMillisecondsSinceEpoch(0)),
      backendBookingId: (booking['id'] as num?)?.toInt(),
      canCancel: booking['can_cancel'] as bool? ?? false,
      backendStatusLabel: booking['status_label'] as String?,
      statusGroup: booking['status_group'] as String?,
      paymentStatus: billing['payment_status'] as String?,
      paymentStatusLabel: billing['payment_status_label'] as String?,
      pricePerPerson: (billing['price_per_person'] as num?)?.toDouble(),
      totalPrice: (billing['total_price'] as num?)?.toDouble(),
      amountDue: (billing['remaining_amount'] as num?)?.toDouble(),
      paidAmount: (billing['paid_amount'] as num?)?.toDouble(),
      paidAt: booking['paid_at'] as String?,
      openOnlinePayment: openPayment,
      participantCount: (booking['participants'] as num?)?.toInt(),
      roomTypeValue: booking['room_type'] as String?,
      returnDate: departure['return_date']?.toString(),
      paymentMethodName: booking['payment_method'] as String?,
      whatsappGroupUrlValue: departure['whatsapp_group_url'] as String?,
      tourLeaderNameValue: departure['tour_leader_name'] as String?,
      serverTicketNumber: ticket['ticket_number'] as String?,
      qrToken: ticket['qr_token'] as String?,
      seatInfo: ticket['seat_number']?.toString() ?? 'Belum tersedia',
      checkedBaggage:
          ticket['baggage_allowance']?.toString() ?? 'Belum tersedia',
      cabinBaggage: ticket['cabin_baggage']?.toString() ?? 'Belum tersedia',
      transitInfoValue: (ticket['transit_info'] ?? departure['transit_info'])
          ?.toString(),
      hotels: hotels,
      hotelsConfirmed: departure['hotels_confirmed'] as bool?,
      airlinesConfirmed: departure['airlines_confirmed'] as bool?,
      accommodationUpdatedAt: departure['accommodation_updated_at']?.toString(),
    );
  }

  String get _seenAccKey => 'ticket_seen_acc_${_accountKey ?? 'guest'}_';

  bool _isAccommodationUpdated(TicketOrder ticket) {
    if (ticket.accommodationUpdatedAt == null) return false;
    final seen = AppStorage.instance.get('$_seenAccKey${ticket.id}');
    if (seen == null || seen.isEmpty) return true;
    try {
      final updatedDt = DateTime.parse(ticket.accommodationUpdatedAt!);
      final seenDt = DateTime.parse(seen);
      return updatedDt.isAfter(seenDt);
    } catch (_) {
      return false;
    }
  }

  void _markAccommodationSeen(TicketOrder ticket) {
    if (ticket.accommodationUpdatedAt != null) {
      AppStorage.instance.set(
        '$_seenAccKey${ticket.id}',
        DateTime.now().toIso8601String(),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    TravelApi.userNotifier.removeListener(_onAccountChanged);
    _pageController.dispose();
    super.dispose();
  }

  void _switchTab(int index) {
    if (_currentTab == index) {
      if (index == 2 && _selectedTicket != null) {
        setState(() {
          _selectedTicket = null;
          _openedFromTicketPage = false;
        });
      }
      return;
    }
    setState(() {
      _currentTab = index;
      if (index == 2) {
        _selectedTicket = null;
        _openedFromTicketPage = false;
      }
    });
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOutCubic,
    );
  }

  void _openDetailOrder(TicketOrder ticket) {
    _markAccommodationSeen(ticket);
    setState(() {
      _selectedTicket = ticket;
      _openedFromTicketPage = true;
      _currentTab = 2;
    });
    _pageController.animateToPage(
      2,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOutCubic,
    );
  }

  void _showMessage(String message, {Color? backgroundColor}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: backgroundColor),
    );
  }

  Future<void> _handleDeleteTicket(TicketOrder ticket) async {
    if (_cancellingTicketId != null) return;
    if (!ticket.canCancelNow) {
      _showMessage(
        ticket.hasOpenOnlinePayment
            ? 'Pesanan tidak dapat dibatalkan karena masih ada pembayaran online yang berjalan. Selesaikan atau tunggu tagihan kedaluwarsa.'
            : 'Pesanan ini tidak dapat dibatalkan dari aplikasi.',
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Batalkan Pesanan?',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 17),
        ),
        content: Text(
          'Pesanan ${ticket.packageName} (${ticket.id}) akan dibatalkan di server. '
          'Kursi yang dipesan akan dilepas dan pembatalan tidak dapat dibatalkan dari aplikasi.',
          style: GoogleFonts.poppins(
            fontSize: 13,
            height: 1.45,
            color: Colors.grey.shade700,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Kembali',
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade600,
              ),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFC0392B),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(
              'Ya, Batalkan',
              style: GoogleFonts.poppins(
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;
    if (_cancellingTicketId != null) return;
    final api = widget.api;
    final bookingId = ticket.backendBookingId;
    if (api == null || !_hasSession || bookingId == null) {
      _showMessage(
        'Hubungkan ke akun Anda untuk membatalkan pesanan ini.',
        backgroundColor: Colors.red.shade700,
      );
      return;
    }

    setState(() => _cancellingTicketId = ticket.id);
    try {
      final result = await api.cancelBooking(bookingId);
      if (!mounted) return;
      setState(() {
        _selectedTicket = null;
        _openedFromTicketPage = false;
      });
      await _loadTickets();
      if (!mounted) return;
      _showMessage(
        result['message'] as String? ?? 'Pemesanan berhasil dibatalkan.',
        backgroundColor: const Color(0xFF2E7D32),
      );
      _switchTab(0);
    } on ApiException catch (error) {
      if (!mounted) return;
      String message;
      if (error.statusCode == 422) {
        final fieldMessages = error.errors['booking'];
        message = (fieldMessages != null && fieldMessages.isNotEmpty)
            ? fieldMessages.first
            : (error.message.trim().isNotEmpty
                  ? error.message
                  : 'Pesanan tidak dapat dibatalkan saat ini.');
      } else if (error.statusCode == null) {
        message =
            'Server tidak merespons sehingga status pembatalan belum dapat dipastikan. Data pesanan dimuat ulang; periksa status terbaru.';
      } else {
        message = error.message;
      }
      await _loadTickets();
      if (!mounted) return;
      _showMessage(message, backgroundColor: Colors.red.shade700);
    } catch (_) {
      if (!mounted) return;
      await _loadTickets();
      if (!mounted) return;
      _showMessage(
        'Pesanan gagal dibatalkan. Data pesanan dimuat ulang; periksa status terbaru.',
        backgroundColor: Colors.red.shade700,
      );
    } finally {
      if (mounted) setState(() => _cancellingTicketId = null);
    }
  }

  Future<void> _checkOrderStatus() async {
    if (!_hasSession) {
      _showMessage('Masuk ke akun Anda untuk memeriksa status pesanan.');
      return;
    }
    await _loadTickets();
    if (!mounted) return;
    if (_loadError != null) {
      _showMessage(_loadError!, backgroundColor: Colors.red.shade700);
    } else if (_hasActiveOnlineSyncNotice()) {
      _showMessage(
        'Status terbaru belum dapat diperiksa',
        backgroundColor: Colors.orange.shade800,
      );
    } else {
      _showMessage('Status pesanan diperbarui dari server.');
    }
  }

  Future<void> _openETicket(TicketOrder ticket) async {
    final api = widget.api;
    final bookingId = ticket.backendBookingId;
    if (api == null || !_hasSession || bookingId == null) {
      _showMessage('Masuk ke akun Anda untuk membuka e-tiket resmi.');
      return;
    }
    try {
      final data = await api.bookingTicket(bookingId);
      if (!mounted) return;
      final token = data['qr_token'];
      final rawAirlines = data['airlines'];
      final airlines = rawAirlines is List
          ? rawAirlines.map((value) => '$value').toList()
          : const <String>[];
      final rawFlights = data['flight_numbers'];
      final flightNumber = rawFlights is List
          ? rawFlights.map((value) => '$value').join(', ')
          : (rawFlights?.toString() ?? ticket.flightNumber);
      final status = data['status']?.toString();
      final validToken = token is String && token.isNotEmpty ? token : null;
      final ticketData = ticket.copyWith(
        status: (status != null && status.isNotEmpty) ? status : ticket.status,
        qrToken: validToken,
        clearQrToken: token == null || token is! String || token.isEmpty,
        serverTicketNumber: data['ticket_number'] as String?,
        seatInfo: data['seat_number']?.toString() ?? ticket.seatInfo,
        checkedBaggage:
            data['baggage_allowance']?.toString() ?? ticket.checkedBaggage,
        flightNumber: flightNumber.isNotEmpty
            ? flightNumber
            : ticket.flightNumber,
        airlines: airlines.isNotEmpty ? airlines : ticket.airlines,
        airline: airlines.isNotEmpty ? airlines.first : ticket.airline,
        transitInfoValue:
            data['transit_info']?.toString() ?? ticket.transitInfoValue,
        id: (data['booking_code']?.toString().isNotEmpty == true)
            ? data['booking_code'].toString()
            : ticket.id,
      );
      if (!mounted) return;
      Navigator.of(
        context,
      ).push(SmoothPageRoute(page: ETicketViewPage(ticket: ticketData)));
    } on ApiException catch (error) {
      if (!mounted) return;
      _showMessage(error.message, backgroundColor: Colors.red.shade700);
    } catch (_) {
      if (!mounted) return;
      _showMessage(
        'E-tiket gagal dimuat. Coba lagi.',
        backgroundColor: Colors.red.shade700,
      );
    }
  }

  Future<void> _continueOnlinePayment(TicketOrder ticket) async {
    final open = ticket.openOnlinePayment;
    if (open == null) {
      _showMessage('Tidak ada tagihan online yang sedang berjalan.');
      return;
    }
    final effective = _effectiveOnlinePayment(ticket);
    if (effective?.isFinal == true) {
      _showMessage(
        'Tagihan online ini sudah tidak aktif. Instruksi pembayaran dihentikan.',
      );
      return;
    }
    final isProduction = open['is_production'] == true;
    final url = MidtransRedirect.validate(
      open['redirect_url']?.toString(),
      isProduction: isProduction,
    );
    if (url == null) {
      _showMessage(
        'Tautan pembayaran yang sedang berjalan tidak valid. Periksa status pesanan lalu coba lagi.',
        backgroundColor: Colors.red.shade700,
      );
      return;
    }
    try {
      final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
      if (!opened) {
        _showMessage(
          'Halaman pembayaran tidak dapat dibuka.',
          backgroundColor: Colors.red.shade700,
        );
      }
    } catch (_) {
      _showMessage(
        'Halaman pembayaran tidak dapat dibuka.',
        backgroundColor: Colors.red.shade700,
      );
    }
  }

  void _showPaymentProofDialog(TicketOrder ticket) {
    if (widget.api == null || ticket.backendBookingId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pembayaran hanya tersedia untuk pesanan dari server.'),
        ),
      );
      return;
    }
    final effectiveOnline = _effectiveOnlinePayment(ticket);
    if (ticket.hasOpenOnlinePayment && effectiveOnline?.isFinal != true) {
      _continueOnlinePayment(ticket);
      return;
    }
    showDialog<void>(
      context: context,
      builder: (_) => OrderPaymentDialog(
        api: widget.api!,
        ticket: ticket,
        onUpdated: _loadTickets,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: _bg,
        body: Stack(
          children: [
            // 1. Header Latar Belakang Ka'bah & Lentera Emas (WebP Cepat ~19KB)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 280,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.asset(
                    'assets/images/Background.webp',
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    errorBuilder: (context, error, stackTrace) => Image.asset(
                      'assets/images/Background.png',
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      errorBuilder: (context, error, stackTrace) => Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFF2B2117), Color(0xFF19120B)],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.transparent,
                          _bg.withValues(alpha: 0.7),
                          _bg,
                        ],
                        stops: const [0.0, 0.65, 0.9, 1.0],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 2. Konten Utama
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        InkWell(
                          onTap: () {
                            if (_currentTab == 2 && _selectedTicket != null) {
                              if (_openedFromTicketPage) {
                                _switchTab(0);
                              } else {
                                setState(() => _selectedTicket = null);
                              }
                            } else if (_currentTab > 0) {
                              _switchTab(0);
                            } else {
                              Navigator.maybePop(context);
                            }
                          },
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.1),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.arrow_back,
                              color: _ink,
                              size: 18,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Center(
                            child: Text(
                              _currentTab == 2
                                  ? 'Detail Order'
                                  : (_currentTab == 1
                                        ? 'Riwayat Order'
                                        : 'Tiket Saya'),
                              style: GoogleFonts.poppins(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: _gold,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 38), // spacer penyeimbang
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 3-Tab Segmented Capsule (Glassmorphism)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(30),
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                        child: Container(
                          height: 46,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.15),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              _buildSegmentButton(
                                0,
                                'Tiket Saya',
                                Icons.confirmation_num_outlined,
                              ),
                              _buildSegmentButton(
                                1,
                                'Riwayat Order',
                                Icons.format_list_bulleted_rounded,
                              ),
                              _buildSegmentButton(
                                2,
                                'Detail Order',
                                Icons.description_outlined,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // 3. PageView untuk 3 Tab dengan transisi animasi halus
                  Expanded(
                    child: PageView(
                      controller: _pageController,
                      physics: const ClampingScrollPhysics(),
                      onPageChanged: (idx) {
                        setState(() {
                          _currentTab = idx;
                          if (idx != 2) {
                            _openedFromTicketPage = false;
                          }
                        });
                      },
                      children: [
                        _buildTiketSayaTab(),
                        _buildRiwayatOrderTab(),
                        _buildDetailOrderTab(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Tombol Kapsul Segmented Navigasi
  Widget _buildSegmentButton(int index, String label, IconData icon) {
    final isSelected = _currentTab == index;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _switchTab(index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: isSelected ? _gold : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: _gold.withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: isSelected ? _ink : Colors.white.withValues(alpha: 0.75),
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected
                        ? _ink
                        : Colors.white.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // SUB-TAB 1: TIKET SAYA (Active Tickets)
  // ===========================================================================
  Widget _buildLoadErrorView() {
    return RefreshIndicator(
      onRefresh: _handleRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(28),
        children: [
          const SizedBox(height: 110),
          const Icon(
            Icons.cloud_off_outlined,
            size: 52,
            color: Color(0xFFB45309),
          ),
          const SizedBox(height: 12),
          Text(
            'Pesanan tidak dapat dimuat',
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _loadError!,
            textAlign: TextAlign.center,
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: Colors.grey.shade700,
            ),
          ),
          const SizedBox(height: 14),
          Center(
            child: TextButton(
              onPressed: _loadTickets,
              child: const Text('Coba lagi'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSignInView() {
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      child: Container(
        height: 380,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline_rounded,
              size: 56,
              color: Colors.grey.shade400,
            ),
            const SizedBox(height: 12),
            Text(
              'Masuk untuk Melihat Tiket',
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Tiket dan riwayat resmi hanya tersedia setelah Anda masuk ke akun.',
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 12,
                color: Colors.grey.shade600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTiketSayaTab() {
    if (_isLoading) {
      return _buildSkeletonTicketList();
    }
    if (_loadError != null) return _buildLoadErrorView();
    if (_needsSignIn) return _buildSignInView();

    if (_activeTickets.isEmpty) {
      return RefreshIndicator(
        onRefresh: _handleRefresh,
        color: _gold,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Container(
            height: 380,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.airplane_ticket_outlined,
                  size: 56,
                  color: Colors.grey.shade400,
                ),
                const SizedBox(height: 12),
                Text(
                  'Belum Ada Tiket Aktif',
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Tiket perjalanan Anda yang akan datang akan tampil di sini.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _handleRefresh,
      color: _gold,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
        itemCount: _activeTickets.length,
        itemBuilder: (context, index) {
          final ticket = _activeTickets[index];
          return _buildTicketCard(ticket, isHistory: false);
        },
      ),
    );
  }

  // ===========================================================================
  // SUB-TAB 2: RIWAYAT ORDER (Completed Tickets)
  // ===========================================================================
  Widget _buildRiwayatOrderTab() {
    if (_isLoading) {
      return _buildSkeletonHistoryList();
    }

    if (_loadError != null) return _buildLoadErrorView();
    if (_needsSignIn) return _buildSignInView();

    if (_completedTickets.isEmpty) {
      return RefreshIndicator(
        onRefresh: _handleRefresh,
        color: _gold,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Container(
            height: 380,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.history_rounded,
                  size: 56,
                  color: Colors.grey.shade400,
                ),
                const SizedBox(height: 12),
                Text(
                  'Belum Ada Riwayat Order',
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Pesanan perjalanan yang telah selesai akan diarsipkan di sini.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _handleRefresh,
      color: _gold,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
        itemCount: _completedTickets.length,
        itemBuilder: (context, index) {
          final ticket = _completedTickets[index];
          return _buildTicketCard(ticket, isHistory: true);
        },
      ),
    );
  }

  // ===========================================================================
  // SUB-TAB 3: DETAIL ORDER (Full Order Inspection sesuai Gambar 2)
  // ===========================================================================
  Widget _buildDetailOrderTab() {
    if (_isLoading) {
      return _buildSkeletonDetailView();
    }
    if (_loadError != null) return _buildLoadErrorView();
    if (_needsSignIn) return _buildSignInView();

    final ticket = _selectedTicket;

    if (ticket == null) {
      return _buildOrderSelectionView();
    }

    return RefreshIndicator(
      onRefresh: _handleRefresh,
      color: _gold,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Baris Tombol Pilih Pesanan Lain
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Order ID #${ticket.id}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () {
                      setState(() {
                        _selectedTicket = null;
                        _openedFromTicketPage = false;
                      });
                    },
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.swap_horiz_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Ganti Pesanan',
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 1. Header Card Ringkasan Paket (Gambar 2)
            _buildDetailSummaryCard(ticket),
            const SizedBox(height: 14),

            // 2. WhatsApp Community Card: Grup WhatsApp Keberangkatan (Gambar 2)
            if (ticket.whatsappGroupUrl.isNotEmpty) ...[
              _buildWhatsAppCommunityCard(ticket),
              const SizedBox(height: 16),
            ],

            // 3. Detail Penerbangan (Gambar 2)
            _buildFlightDetailCard(ticket),
            const SizedBox(height: 16),

            // 4. Detail Pesanan (Gambar 2)
            _buildOrderDetailCard(ticket),
            const SizedBox(height: 16),

            // 5. Pembayaran (Gambar 2)
            _buildPaymentCard(ticket),
            const SizedBox(height: 16),

            // 6. Tour Leader (Gambar 2)
            if (ticket.tourLeaderNameValue != null)
              _buildTourLeaderCard(ticket),
          ],
        ),
      ),
    );
  }

  /// Tampilan Pemilihan Pesanan saat tab Detail Order dibuka secara langsung
  Widget _buildOrderSelectionView() {
    final Set<String> seenIds = {};
    final List<TicketOrder> allTickets = [];
    for (final t in [..._activeTickets, ..._completedTickets]) {
      if (seenIds.add(t.id)) {
        allTickets.add(t);
      }
    }

    if (allTickets.isEmpty) {
      return RefreshIndicator(
        onRefresh: _handleRefresh,
        color: _gold,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Container(
            height: 380,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.inbox_outlined,
                  size: 54,
                  color: Colors.grey.shade400,
                ),
                const SizedBox(height: 12),
                Text(
                  'Belum Ada Pesanan',
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Belum ada tiket atau pesanan yang terdaftar.',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _handleRefresh,
      color: _gold,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
        itemCount: allTickets.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _gold.withValues(alpha: 0.35)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: _gold.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.touch_app_rounded,
                      color: Color(0xFF8B6B23),
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pilih Pesanan',
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                        Text(
                          'Pilih salah satu pesanan untuk melihat detail rincian:',
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            color: Colors.grey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }
          final ticket = allTickets[index - 1];
          return _buildOrderSelectionCard(ticket);
        },
      ),
    );
  }

  /// Kartu Pesanan untuk Pemilihan di Tab Detail Order
  Widget _buildOrderSelectionCard(TicketOrder ticket) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () {
            _markAccommodationSeen(ticket);
            setState(() {
              _selectedTicket = ticket;
              _openedFromTicketPage = false;
            });
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF5F5F5),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Order ID: #${ticket.id}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildStatusBadge(ticket),
                        if (_isAccommodationUpdated(ticket)) ...[
                          const SizedBox(width: 6),
                          _buildUpdatedBadge(),
                        ],
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: SizedBox(
                        width: 54,
                        height: 54,
                        child: _buildTicketThumbnail(ticket.imageUrl),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ticket.packageName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${ticket.airlines.isNotEmpty ? ticket.airlines.join(", ") : ticket.airline} • ${ticket.flightNumber}',
                            style: GoogleFonts.poppins(
                              fontSize: 11.5,
                              color: Colors.grey.shade600,
                            ),
                          ),
                          Text(
                            '${ticket.departureSchedule} • ${ticket.statusLabel}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: const Color(0xFF8B6B23),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Nama: ${ticket.passengerName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.poppins(
                          fontSize: 11.5,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Row(
                      children: [
                        Text(
                          'Pilih Detail',
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF8B6B23),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 11,
                          color: Color(0xFF8B6B23),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDetailSummaryCard(TicketOrder ticket) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: const Color(0xFFFFF4DE),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(
              Icons.flight_takeoff_rounded,
              color: Color(0xFF9E651E),
              size: 28,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F5E9),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 12,
                              color: Color(0xFF2E7D32),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                ticket.statusLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.poppins(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF2E7D32),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (ticket.canCancelNow)
                      IconButton(
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        icon: Icon(
                          Icons.delete_outline_rounded,
                          color: _cancellingTicketId == ticket.id
                              ? Colors.grey
                              : Colors.redAccent,
                          size: 20,
                        ),
                        tooltip: 'Batalkan Pesanan',
                        onPressed: _cancellingTicketId == ticket.id
                            ? null
                            : () => _handleDeleteTicket(ticket),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  ticket.route,
                  style: GoogleFonts.poppins(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
                Text(
                  ticket.packageName,
                  style: GoogleFonts.poppins(
                    fontSize: 11.5,
                    color: Colors.grey.shade600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Order ID: ${ticket.id}',
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.grey.shade500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWhatsAppCommunityCard(TicketOrder ticket) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFF25D366).withValues(alpha: 0.6),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF25D366).withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: const BoxDecoration(
                  color: Color(0xFFE8F5E9),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.chat_bubble_outline_rounded,
                  color: Color(0xFF25D366),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Grup WhatsApp Keberangkatan',
                      style: GoogleFonts.poppins(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                    Text(
                      '${ticket.packageName.contains('Japan') ? 'Japan Discovery' : 'Umrah Barokah'} · ${ticket.departureSchedule.split(' - ').first}',
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Gabung untuk info jadwal, titik kumpul, dan pengumuman penting dari tour leader selama perjalanan.',
            style: GoogleFonts.poppins(
              fontSize: 11.5,
              color: Colors.grey.shade700,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          const SizedBox(height: 14),
          // Tombol Gabung Grup WhatsApp
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: () async {
                final rawUrl = ticket.whatsappGroupUrl;
                final uri = Uri.tryParse(
                  rawUrl.startsWith('http') ? rawUrl : 'https://$rawUrl',
                );
                if (uri == null ||
                    !await launchUrl(
                      uri,
                      mode: LaunchMode.externalApplication,
                    )) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Tautan grup WhatsApp tidak dapat dibuka.',
                        ),
                      ),
                    );
                  }
                }
              },
              icon: const Icon(
                Icons.chat_rounded,
                color: Colors.white,
                size: 18,
              ),
              label: Text(
                'Gabung Grup WhatsApp',
                style: GoogleFonts.poppins(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF25D366),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                elevation: 0,
              ),
            ),
          ),
          const SizedBox(height: 10),
          // Link dan tombol Salin
          Row(
            children: [
              Expanded(
                child: Text(
                  ticket.whatsappGroupUrl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.grey.shade600,
                  ),
                ),
              ),
              InkWell(
                onTap: () {
                  Clipboard.setData(
                    ClipboardData(text: 'https://${ticket.whatsappGroupUrl}'),
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Tautan grup WhatsApp disalin!',
                        style: GoogleFonts.poppins(fontSize: 13),
                      ),
                      backgroundColor: const Color(0xFF2E7D32),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.copy_rounded,
                        size: 14,
                        color: Colors.grey.shade600,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Salin',
                        style: GoogleFonts.poppins(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: _ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFlightDetailCard(TicketOrder ticket) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Detail Penerbangan',
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade200),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            ticket.airlines.isNotEmpty
                                ? ticket.airlines.join(', ')
                                : ticket.airline,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFFD71921),
                            ),
                          ),
                        ),
                        if (ticket.airlinesConfirmed != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: ticket.airlinesConfirmed!
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              ticket.airlinesConfirmed!
                                  ? 'Sudah pasti'
                                  : 'Rencana (atau setaraf)',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: ticket.airlinesConfirmed!
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFFB45309),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ticket.flightCodePair,
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      ticket.departureSchedule,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      ticket.routeDescription,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.poppins(
                        fontSize: 10.5,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOrderDetailCard(TicketOrder ticket) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Detail Pesanan',
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            children: [
              _buildDetailRow('Paket', ticket.packageName),
              const Divider(height: 20, thickness: 0.8),
              _buildDetailRow(
                'Keberangkatan',
                ticket.departureSchedule.split(' - ').first,
              ),
              const Divider(height: 20, thickness: 0.8),
              _buildDetailRow('Kepulangan', ticket.returnDateFormatted),
              const Divider(height: 20, thickness: 0.8),
              _buildDetailRow(
                'Jumlah Peserta',
                ticket.participantCount == null
                    ? 'Belum tersedia'
                    : '${ticket.participantCount} peserta',
              ),
              const Divider(height: 20, thickness: 0.8),
              _buildDetailRow('Tipe Kamar', ticket.roomType),
              if (ticket.hotels.isNotEmpty) ...[
                const Divider(height: 20, thickness: 0.8),
                _buildDetailRow(
                  'Hotel',
                  ticket.hotels.map((h) => h.text).join(' · ') +
                      (ticket.hotelsConfirmed != null
                          ? (ticket.hotelsConfirmed!
                                ? ' (Sudah pasti)'
                                : ' (Rencana/setaraf)')
                          : ''),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPaymentCard(TicketOrder ticket) {
    final onlinePayment = _effectiveOnlinePayment(ticket);
    final onlineOrderId = _onlineOrderId(ticket.openOnlinePayment);
    final onlineFinal = onlinePayment?.isFinal ?? false;
    final onlineNotice = onlineOrderId.isEmpty
        ? null
        : _onlineSyncNotices[onlineOrderId];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pembayaran',
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            children: [
              _buildDetailRow('Metode', ticket.paymentMethod),
              if (ticket.pricePerPerson != null) ...[
                const Divider(height: 20, thickness: 0.8),
                _buildDetailRow(
                  'Harga per peserta',
                  ticket.pricePerPersonFormatted,
                ),
              ],
              if (ticket.totalPrice != null) ...[
                const Divider(height: 20, thickness: 0.8),
                _buildDetailRow('Total tagihan', ticket.totalPriceFormatted),
              ],
              const Divider(height: 20, thickness: 0.8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Status',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: ticket.paymentStatus == 'paid'
                          ? const Color(0xFFE8F5E9)
                          : const Color(0xFFFFF3CD),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      ticket.paymentStatusLabel ?? 'Status belum tersedia',
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: ticket.paymentStatus == 'paid'
                            ? const Color(0xFF2E7D32)
                            : const Color(0xFF856404),
                      ),
                    ),
                  ),
                ],
              ),
              if (ticket.paymentStatus == 'paid' && ticket.paidAt != null) ...[
                const Divider(height: 20, thickness: 0.8),
                _buildDetailRow('Waktu bayar', _formatDateTime(ticket.paidAt)),
              ],
              const Divider(height: 24, thickness: 1.2),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Terverifikasi dibayar',
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      color: Colors.grey.shade700,
                    ),
                  ),
                  Flexible(
                    child: Text(
                      ticket.totalPaidFormatted,
                      textAlign: TextAlign.right,
                      style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: _ink,
                      ),
                    ),
                  ),
                ],
              ),
              if (ticket.amountDue != null) ...[
                const Divider(height: 20, thickness: 0.8),
                _buildDetailRow('Sisa tagihan', ticket.remainingFormatted),
              ],
              if (onlinePayment != null) ...[
                const Divider(height: 20, thickness: 0.8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Pembayaran online',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        onlinePayment.displayStatusLabel,
                        key: const Key('payment-online-status'),
                        textAlign: TextAlign.right,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: onlineFinal
                              ? Colors.grey.shade700
                              : const Color(0xFF856404),
                        ),
                      ),
                    ),
                  ],
                ),
                if (onlineFinal) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Instruksi pembayaran dihentikan karena tagihan online sudah final.',
                    key: const Key('payment-online-final-note'),
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      height: 1.4,
                      color: const Color(0xFF6B6B6B),
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: 8),
                  Text(
                    'Masih ada tagihan online yang berjalan. Selesaikan pembayaran atau tunggu kedaluwarsa sebelum membatalkan pesanan.',
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      height: 1.4,
                      color: const Color(0xFF856404),
                    ),
                  ),
                  if (onlinePayment.detailRows.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (var i = 0; i < onlinePayment.detailRows.length; i++)
                      _onlineDetailRow(i, onlinePayment.detailRows[i]),
                  ],
                ],
                if (onlineNotice != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const Key('payment-sync-notice'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF3D6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFFE0A800)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          onlineNotice,
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            color: const Color(0xFF7A5200),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            key: const Key('payment-sync-retry'),
                            onPressed: () => _retryOnlineSync(onlineOrderId),
                            child: const Text('Cek Lagi'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
              if (widget.api != null && ticket.backendBookingId != null) ...[
                const SizedBox(height: 14),
                if (!ticket.isCancelled && ticket.paymentStatus != 'paid' && !onlineFinal)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const Key('payment-action-button'),
                      onPressed:
                          ticket.hasOpenOnlinePayment && !onlineFinal
                          ? () => _continueOnlinePayment(ticket)
                          : () => _showPaymentProofDialog(ticket),
                      icon: const Icon(Icons.payment_outlined),
                      label: Text(_paymentActionLabel(ticket, onlineFinal: onlineFinal)),
                    ),
                  ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    key: const Key('payment-check-status'),
                    onPressed: _checkOrderStatus,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Cek Status'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _onlineDetailRow(int index, OnlinePaymentDetailRow row) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.label,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.grey.shade600,
                  ),
                ),
                Text(
                  row.value,
                  key: Key('payment-detail-value-$index'),
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: Key('payment-detail-copy-$index'),
            tooltip: 'Salin ${row.label}',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.copy_rounded, size: 18),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: row.value));
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('${row.label} disalin.')),
              );
            },
          ),
        ],
      ),
    );
  }

  String _paymentActionLabel(TicketOrder ticket, {bool onlineFinal = false}) {
    if (ticket.hasOpenOnlinePayment && !onlineFinal) {
      return 'Lanjutkan pembayaran';
    }
    if (ticket.paymentStatus == 'partially_paid') return 'Lunasi Sisa';
    if (ticket.paymentStatus == 'waiting_verification') return 'Unggah Bukti';
    return 'Bayar / unggah bukti';
  }

  String _formatDateTime(String? raw) {
    if (raw == null || raw.isEmpty) return 'Belum tersedia';
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final local = parsed.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year} ${two(local.hour)}:${two(local.minute)}';
  }

  Widget _buildTourLeaderCard(TicketOrder ticket) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tour Leader',
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: _ink,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: Color(0xFFFFF4DE),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  ticket.tourLeaderName
                      .trim()
                      .split(RegExp(r'\s+'))
                      .take(2)
                      .map((part) => part.isEmpty ? '' : part[0])
                      .join()
                      .toUpperCase(),
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF9E651E),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ticket.tourLeaderName,
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                    Text(
                      ticket.tourLeaderRole,
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              // Tombol Call
              InkWell(
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Menghubungi ${ticket.tourLeaderName}...',
                        style: GoogleFonts.poppins(fontSize: 13),
                      ),
                      backgroundColor: _ink,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: const Icon(
                    Icons.phone_outlined,
                    color: _ink,
                    size: 18,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Tombol WhatsApp
              InkWell(
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Membuka chat WhatsApp ${ticket.tourLeaderName}...',
                        style: GoogleFonts.poppins(fontSize: 13),
                      ),
                      backgroundColor: const Color(0xFF25D366),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: const BoxDecoration(
                    color: Color(0xFFE8F5E9),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.chat_bubble_outline_rounded,
                    color: Color(0xFF25D366),
                    size: 18,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey.shade600),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: GoogleFonts.poppins(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: _ink,
            ),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // KARTU TIKET (Reusable Card untuk Tab 0, 1, dan 2)
  // ===========================================================================
  Widget _buildTicketCard(
    TicketOrder ticket, {
    required bool isHistory,
    bool isDetailMode = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: isHistory ? () => _openETicket(ticket) : null,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Baris Atas: Thumbnail & Detail Pesanan
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 68,
                        height: 68,
                        child: _buildTicketThumbnail(ticket.imageUrl),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Badge Status
                          Row(
                            children: [
                              _buildStatusBadge(ticket),
                              if (_isAccommodationUpdated(ticket)) ...[
                                const SizedBox(width: 6),
                                _buildUpdatedBadge(),
                              ],
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            ticket.route,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: _ink,
                            ),
                          ),
                          Text(
                            ticket.packageName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              color: Colors.grey.shade600,
                            ),
                          ),
                          Text(
                            'Order ID: ${ticket.id}',
                            style: GoogleFonts.poppins(
                              fontSize: 10.5,
                              color: Colors.grey.shade500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isHistory)
                      Padding(
                        padding: const EdgeInsets.only(top: 24, left: 4),
                        child: Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 16,
                          color: _ink.withValues(alpha: 0.7),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),

                // Baris Tengah: Container Rincian Penerbangan
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      // Kiri: Logo Emirates & No Penerbangan
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ticket.airlines.isNotEmpty
                                ? ticket.airlines.join(', ')
                                : ticket.airline,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFFD71921),
                            ),
                          ),
                          Text(
                            ticket.flightNumber,
                            style: GoogleFonts.poppins(
                              fontSize: 11,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 8),
                      // Kanan: Tanggal & Rute Bandara
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              ticket.departureSchedule,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              ticket.flightRoute,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(
                                fontSize: 10,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Baris Bawah: 3 Tombol Aksi Kapsul (Hanya untuk Tiket Aktif & Detail)
                if (!isHistory) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _buildActionButton(
                          label: 'E-tiket',
                          icon: Icons.confirmation_num_outlined,
                          onTap: () => _openETicket(ticket),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildActionButton(
                          label: 'Bukti Pembayaran',
                          icon: Icons.credit_card_outlined,
                          onTap: () => _showPaymentProofDialog(ticket),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: isDetailMode && ticket.canCancelNow
                            ? _buildActionButton(
                                label: 'Batalkan',
                                icon: Icons.delete_outline_rounded,
                                onTap: () => _handleDeleteTicket(ticket),
                              )
                            : isDetailMode
                            ? const SizedBox.shrink()
                            : _buildActionButton(
                                label: 'Lihat Detail',
                                icon: Icons.info_outline_rounded,
                                onTap: () => _openDetailOrder(ticket),
                              ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildUpdatedBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFDCFCE7),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF86EFAC)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.sync_rounded, size: 12, color: Color(0xFF166534)),
          const SizedBox(width: 4),
          Text(
            'Diperbarui',
            style: GoogleFonts.poppins(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF166534),
            ),
          ),
        ],
      ),
    );
  }

  /// Badge status sesuai status backend ('new', 'booked', 'completed')
  Widget _buildStatusBadge(TicketOrder ticket) {
    if (ticket.backendStatusLabel != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: ticket.statusGroup == 'cancelled'
              ? const Color(0xFFFEE2E2)
              : const Color(0xFFFFF3CD),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          ticket.statusLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.poppins(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: ticket.statusGroup == 'cancelled'
                ? const Color(0xFF991B1B)
                : const Color(0xFF856404),
          ),
        ),
      );
    }
    if (ticket.isPendingPayment) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF3CD),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.access_time_rounded,
              size: 12,
              color: Color(0xFF856404),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                'Menunggu Pembayaran',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF856404),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (ticket.isConfirmed) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFD4EDDA),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.check_circle_rounded,
              size: 12,
              color: Color(0xFF155724),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                'Sudah Dibayar',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF155724),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Default / History: Selesai
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFE2E3E5),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'Selesai',
        style: GoogleFonts.poppins(
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF383D41),
        ),
      ),
    );
  }

  /// Tombol aksi rounded bergaris halus
  Widget _buildActionButton({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: const Color(0xFFC79848)),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: _ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Thumbnail tiket teroptimasi (cacheWidth & cacheHeight 140px untuk render cepat instan)
  Widget _buildTicketThumbnail(String imageUrl) {
    if (imageUrl.startsWith('assets/')) {
      return Image.asset(
        imageUrl,
        cacheWidth: 140,
        cacheHeight: 140,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => _buildThumbnailFallback(),
      );
    }
    return Image.network(
      imageUrl,
      cacheWidth: 140,
      cacheHeight: 140,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => _buildThumbnailFallback(),
    );
  }

  Widget _buildThumbnailFallback() {
    return Container(
      color: _gold.withValues(alpha: 0.5),
      child: const Icon(Icons.mosque_rounded, color: Colors.white, size: 32),
    );
  }

  // ===========================================================================
  // SKELETON LOADERS
  // ===========================================================================
  Widget _buildSkeletonTicketList() {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
      children: const [
        _SkeletonTicketCard(isHistory: false),
        _SkeletonTicketCard(isHistory: false),
      ],
    );
  }

  Widget _buildSkeletonHistoryList() {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
      children: const [
        _SkeletonTicketCard(isHistory: true),
        _SkeletonTicketCard(isHistory: true),
        _SkeletonTicketCard(isHistory: true),
      ],
    );
  }

  Widget _buildSkeletonDetailView() {
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 110),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SkeletonTicketCard(isHistory: false, isDetailMode: true),
          const SizedBox(height: 16),
          // Skeleton Detail Keberangkatan
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                SkeletonBox(width: 170, height: 18, borderRadius: 4),
                SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(width: 32, height: 32, borderRadius: 8),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SkeletonBox(width: 120, height: 16, borderRadius: 4),
                          SizedBox(height: 6),
                          SkeletonBox(width: 180, height: 12, borderRadius: 4),
                        ],
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 16),
                SkeletonBox(height: 52, borderRadius: 14),
                SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(width: 32, height: 32, borderRadius: 8),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SkeletonBox(width: 120, height: 16, borderRadius: 4),
                          SizedBox(height: 6),
                          SkeletonBox(width: 180, height: 12, borderRadius: 4),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // Skeleton Info Penumpang
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                SkeletonBox(width: 170, height: 18, borderRadius: 4),
                SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    SkeletonBox(width: 140, height: 18, borderRadius: 4),
                    SkeletonBox(width: 70, height: 22, borderRadius: 11),
                  ],
                ),
                SizedBox(height: 14),
                Row(
                  children: [
                    SkeletonBox(width: 90, height: 14, borderRadius: 4),
                    SizedBox(width: 16),
                    SkeletonBox(width: 90, height: 14, borderRadius: 4),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Kartu placeholder skeleton shimmer untuk tiket dan riwayat
class _SkeletonTicketCard extends StatelessWidget {
  const _SkeletonTicketCard({
    required this.isHistory,
    this.isDetailMode = false,
  });

  final bool isHistory;
  final bool isDetailMode;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SkeletonBox(width: 64, height: 64, borderRadius: 14),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(
                      width: isHistory ? 65 : 140,
                      height: 20,
                      borderRadius: isHistory ? 6 : 10,
                    ),
                    const SizedBox(height: 8),
                    const SkeletonBox(width: 150, height: 16, borderRadius: 4),
                    const SizedBox(height: 6),
                    const SkeletonBox(width: 110, height: 12, borderRadius: 4),
                  ],
                ),
              ),
              if (isHistory)
                const SkeletonBox(width: 20, height: 20, borderRadius: 10),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Row(
              children: const [
                SkeletonBox(width: 30, height: 30, borderRadius: 8),
                SizedBox(width: 10),
                SkeletonBox(width: 60, height: 14, borderRadius: 4),
                Spacer(),
                SkeletonBox(width: 130, height: 14, borderRadius: 4),
              ],
            ),
          ),
          if (!isHistory) ...[
            const SizedBox(height: 14),
            Row(
              children: const [
                Expanded(child: SkeletonBox(height: 38, borderRadius: 12)),
                SizedBox(width: 8),
                Expanded(child: SkeletonBox(height: 38, borderRadius: 12)),
                SizedBox(width: 8),
                Expanded(child: SkeletonBox(height: 38, borderRadius: 12)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
