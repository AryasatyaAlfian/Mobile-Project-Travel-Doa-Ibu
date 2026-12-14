import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/api_client.dart';
import '../core/smooth_page_route.dart';
import '../core/storage/app_storage.dart';
import '../models/payment_models.dart';
import '../models/ticket_order.dart';
import '../services/ticket_service.dart';
import '../services/travel_api.dart';
import 'eticket_view_page.dart';
import 'online_payment_page.dart';
import 'payment_proof_form.dart';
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

  List<TicketOrder> _activeTickets = [];
  List<TicketOrder> _completedTickets = [];
  TicketOrder? _selectedTicket;
  bool _openedFromTicketPage = false;
  PaymentInfo? _paymentInfo;
  bool _onlineSyncFailed = false;
  String _onlineSyncNotice = '';

  static const Color _gold = Color(0xFFECC485);
  static const Color _ink = Color(0xFF1F1F1F);
  static const Color _bg = Color(0xFFFFF8EC);

  @override
  void initState() {
    super.initState();
    _isLoading = widget.isLoading;
    _currentTab = widget.initialTab.clamp(0, 2);
    _pageController = PageController(initialPage: _currentTab);
    WidgetsBinding.instance.addObserver(this);
    _loadTickets();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || widget.api == null) return;
    _syncOpenOnlinePayments().then((reload) {
      if (reload && mounted) _loadTickets(syncOnline: false);
    });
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
    setState(() => _isLoading = true);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    setState(() {
      _loadTickets();
      _isLoading = false;
    });
  }

  Future<void> _loadTickets({bool syncOnline = true}) async {
    if (widget.api == null) {
      _activeTickets = TicketService.instance.getActiveTickets();
      _completedTickets = TicketService.instance.getCompletedTickets();
    } else {
      final bookings = await widget.api!.myBookings();
      final orders = bookings.map(_fromBooking).toList();
      _activeTickets = orders
          .where((t) => const {'new', 'booked', 'confirmed'}.contains(t.status))
          .toList();
      _completedTickets = orders
          .where((t) => const {'completed', 'cancelled'}.contains(t.status))
          .toList();
      try {
        _paymentInfo = await widget.api!.paymentInfo();
      } catch (_) {
        _paymentInfo = null;
      }
      if (syncOnline) {
        final reloadNeeded = await _syncOpenOnlinePayments();
        if (reloadNeeded) {
          await _loadTickets(syncOnline: false);
          return;
        }
      }
    }

    if (widget.initialTicketId != null) {
      final all = [..._activeTickets, ..._completedTickets];
      for (final t in all) {
        if (t.id == widget.initialTicketId) {
          _selectedTicket = t;
          break;
        }
      }
      if (_selectedTicket != null) {
        _openedFromTicketPage = true;
        _markAccommodationSeen(_selectedTicket!);
      }
    }
    if (mounted) setState(() {});
  }

  void _replaceTicket(TicketOrder updated) {
    void replaceIn(List<TicketOrder> list) {
      for (var i = 0; i < list.length; i++) {
        if (list[i].id == updated.id) {
          list[i] = updated;
          return;
        }
      }
    }

    replaceIn(_activeTickets);
    replaceIn(_completedTickets);
    if (_selectedTicket?.id == updated.id) {
      _selectedTicket = updated;
    }
  }

  /// Sinkron status transaksi online saat layar Tiket dibuka / app resume.
  /// `synced=false` mempertahankan status terakhir dan menawarkan cek ulang.
  Future<bool> _syncOpenOnlinePayments() async {
    final api = widget.api;
    if (api == null) return false;
    final all = [..._activeTickets, ..._completedTickets];
    final open = all
        .where((t) =>
            t.openOnlinePayment != null &&
            t.openOnlinePayment!.orderId.isNotEmpty &&
            t.openOnlinePayment!.isPending)
        .toList();
    var reloadNeeded = false;
    var failed = false;
    var notice = '';
    for (final ticket in open) {
      final orderId = ticket.openOnlinePayment!.orderId;
      try {
        final result = await api.syncOnlinePayment(orderId);
        if (!result.synced) {
          failed = true;
          notice = result.message.isNotEmpty
              ? result.message
              : 'Status pembayaran online belum dapat disinkronkan.';
          continue;
        }
        failed = false;
        notice = '';
        final updated = ticket.copyWith(openOnlinePayment: result.payment);
        _replaceTicket(updated);
        if (result.payment.status != 'pending') reloadNeeded = true;
      } on ApiException catch (e) {
        failed = true;
        notice = e.message;
      } catch (_) {
        failed = true;
        notice = 'Gagal memeriksa status pembayaran online.';
      }
    }
    if (mounted) {
      setState(() {
        _onlineSyncFailed = failed;
        _onlineSyncNotice = notice;
      });
    }
    return reloadNeeded;
  }

  TicketOrder _fromBooking(Map<String, dynamic> booking) {
    final rawDate = (booking['preferred_date'] ?? booking['created_at'])?.toString();
    final date = rawDate == null ? null : DateTime.tryParse(rawDate);
    final packageName = (booking['package_name'] ?? '-').toString();
    final rawBilling = booking['billing'];
    final billing =
        rawBilling is Map ? Map<String, dynamic>.from(rawBilling) : null;
    double? numOrNull(dynamic value) => value is num ? value.toDouble() : null;
    OnlinePayment? openOnline;
    final rawOpen = billing?['open_online_payment'];
    if (rawOpen is Map) {
      openOnline = OnlinePayment.fromJson(Map<String, dynamic>.from(rawOpen));
    }
    final paymentStatus = billing?['payment_status']?.toString();
    final paymentStatusLabel = billing?['payment_status_label']?.toString();
    return TicketOrder(
      id: (booking['booking_code'] ?? booking['id'] ?? '-').toString(),
      route: packageName,
      packageName: packageName,
      status: (booking['status'] ?? 'new').toString(),
      airline: '-',
      flightNumber: '-',
      departureSchedule: date == null ? '-' : '${date.day}/${date.month}/${date.year}',
      flightRoute: '-',
      departureAirport: '-',
      arrivalAirport: '-',
      arrivalSchedule: '-',
      flightDuration: '-',
      passengerName: (booking['customer_name'] ?? '-').toString(),
      imageUrl: 'assets/images/Background.webp',
      createdAt: date,
      bookingId: (booking['id'] as num?)?.toInt(),
      paymentStatus: paymentStatus,
      paymentStatusLabel: paymentStatusLabel,
      totalPrice: numOrNull(billing?['total_price']),
      paidAmount: numOrNull(billing?['paid_amount']),
      remainingAmount: numOrNull(billing?['remaining_amount']),
      serverPaymentMethod: booking['payment_method']?.toString(),
      paidAt: booking['paid_at']?.toString(),
      openOnlinePayment: openOnline,
      canCancel: booking['can_cancel'] == true,
    );
  }

  bool _isAccommodationUpdated(TicketOrder ticket) {
    if (ticket.accommodationUpdatedAt == null) return false;
    final seen = AppStorage.instance.get('ticket_seen_acc_${ticket.id}');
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
      AppStorage.instance.set('ticket_seen_acc_${ticket.id}', DateTime.now().toIso8601String());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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

  Future<void> _handleDeleteTicket(TicketOrder ticket) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          'Batalkan Pesanan?',
          style: GoogleFonts.poppins(fontWeight: FontWeight.w700, fontSize: 17),
        ),
        content: Text(
          'Apakah Anda yakin ingin membatalkan/menghapus pesanan tiket ${ticket.packageName} (${ticket.id})?\n\nSesuai sistem backend, kuota kursi akan dilepaskan kembali.',
          style: GoogleFonts.poppins(fontSize: 13, height: 1.45, color: Colors.grey.shade700),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Kembali',
              style: GoogleFonts.poppins(fontWeight: FontWeight.w600, color: Colors.grey.shade600),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFC0392B),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text(
              'Ya, Batalkan',
              style: GoogleFonts.poppins(fontWeight: FontWeight.w600, color: Colors.white),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await TicketService.instance.cancelTicket(ticket.id);
      if (!mounted) return;

      setState(() {
        _selectedTicket = null;
        _openedFromTicketPage = false;
        _loadTickets();
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Pesanan ${ticket.id} berhasil dibatalkan.',
            style: GoogleFonts.poppins(fontSize: 13),
          ),
          backgroundColor: const Color(0xFFC0392B),
        ),
      );

      _switchTab(0);
    }
  }

  String _billingStatusLabel(TicketOrder ticket) {
    final label = (ticket.paymentStatusLabel ?? '').trim();
    final remaining = ticket.remainingAmount;
    if (ticket.paymentStatus == 'paid') {
      // status paid saja tidak cukup untuk mengklaim lunas tanpa sisa tagihan.
      if (remaining == null || remaining > 0) return 'Masih ada sisa tagihan';
      return label.isNotEmpty ? label : 'Lunas';
    }
    if (label.isNotEmpty && label != 'Lunas') return label;
    if (remaining != null && remaining > 0) {
      return (ticket.paidAmount ?? 0) > 0 ? 'Dibayar sebagian' : 'Belum dibayar';
    }
    return ticket.isPendingPayment ? 'Menunggu Pembayaran' : ticket.statusLabel;
  }

  Future<void> _openManualProof(TicketOrder ticket) async {
    final api = widget.api;
    final bookingId = ticket.bookingId;
    if (api == null || bookingId == null) return;
    await Navigator.of(context).push(
      SmoothPageRoute(
        page: PaymentProofPage(
          api: api,
          bookingId: bookingId,
          initialAmount: ticket.remainingAmount?.round(),
          onSubmitted: (_) {
            if (mounted) _loadTickets(syncOnline: false);
          },
        ),
      ),
    );
    if (!mounted) return;
    await _loadTickets();
  }

  Future<void> _openOnlineCheckout(
    TicketOrder ticket, {
    required String purpose,
    bool continueOpen = false,
  }) async {
    final api = widget.api;
    final bookingId = ticket.bookingId;
    if (api == null || bookingId == null) return;
    final existing = continueOpen ? ticket.openOnlinePayment : null;
    await Navigator.of(context).push(
      SmoothPageRoute(
        page: OnlinePaymentCheckoutPage(
          api: api,
          bookingId: bookingId,
          purpose: existing?.purpose ?? purpose,
          openPayment: existing,
        ),
      ),
    );
    if (!mounted) return;
    await _loadTickets();
  }

  void _showPaymentProofDialog(TicketOrder ticket) {
    final statusText = _billingStatusLabel(ticket);
    final method = (ticket.serverPaymentMethod ?? '').trim();
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Bukti Pembayaran',
                      style: GoogleFonts.poppins(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.grey.shade300),
                ),
                child: Column(
                  children: [
                    Icon(
                      ticket.isPendingPayment
                          ? Icons.hourglass_top_rounded
                          : Icons.receipt_long_rounded,
                      color: ticket.isPendingPayment
                          ? const Color(0xFFB45309)
                          : const Color(0xFF15803D),
                      size: 48,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      statusText,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(fontSize: 13.5, fontWeight: FontWeight.w700, color: _ink),
                    ),
                    const Divider(height: 24),
                    _buildProofRow('Order ID', ticket.id),
                    _buildProofRow('Paket', ticket.packageName),
                    _buildProofRow('Nama', ticket.passengerName),
                    _buildProofRow('Status', statusText),
                    _buildProofRow('Metode', method.isEmpty ? 'Belum tercatat' : method),
                    if (ticket.totalPrice != null)
                      _buildProofRow('Total Tagihan', 'Rp ${_formatRupiah(ticket.totalPrice!)}'),
                    if (ticket.paidAmount != null)
                      _buildProofRow('Sudah Dibayar', 'Rp ${_formatRupiah(ticket.paidAmount!)}'),
                    if (ticket.remainingAmount != null && ticket.remainingAmount! > 0)
                      _buildProofRow('Sisa Tagihan', 'Rp ${_formatRupiah(ticket.remainingAmount!)}'),
                    const SizedBox(height: 12),
                    Text(
                      'Pembayaran diverifikasi oleh admin. Unggah bukti transfer atau selesaikan pembayaran online dari Detail Pesanan.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(fontSize: 11.5, color: const Color(0xFF64748B), height: 1.45),
                    ),
                    if (ticket.isPendingPayment &&
                        widget.api != null &&
                        ticket.bookingId != null &&
                        _paymentInfo?.showBankOrQris == true) ...[
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          key: const Key('ticket-open-proof-dialog'),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _openManualProof(ticket);
                          },
                          icon: const Icon(Icons.upload_file_rounded, size: 16),
                          label: const Text('Unggah Bukti Pembayaran', style: TextStyle(fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFECC485),
                            foregroundColor: _ink,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatRupiah(double amount) {
    final str = amount.round().abs().toString();
    final buffer = StringBuffer();
    var count = 0;
    for (var i = str.length - 1; i >= 0; i--) {
      buffer.write(str[i]);
      count++;
      if (count % 3 == 0 && i > 0) buffer.write('.');
    }
    final formatted = buffer.toString().split('').reversed.join('');
    return amount < 0 ? '-$formatted' : formatted;
  }

  Widget _buildProofRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey.shade600),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _ink,
              ),
            ),
          ),
        ],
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
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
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
                            child: const Icon(Icons.arrow_back, color: _ink, size: 18),
                          ),
                        ),
                        Expanded(
                          child: Center(
                            child: Text(
                              _currentTab == 2
                                  ? 'Detail Order'
                                  : (_currentTab == 1 ? 'Riwayat Order' : 'Tiket Saya'),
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
                              _buildSegmentButton(0, 'Tiket Saya', Icons.confirmation_num_outlined),
                              _buildSegmentButton(1, 'Riwayat Order', Icons.format_list_bulleted_rounded),
                              _buildSegmentButton(2, 'Detail Order', Icons.description_outlined),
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
                    color: isSelected ? _ink : Colors.white.withValues(alpha: 0.8),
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
  Widget _buildTiketSayaTab() {
    if (_isLoading) {
      return _buildSkeletonTicketList();
    }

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
                Icon(Icons.airplane_ticket_outlined, size: 56, color: Colors.grey.shade400),
                const SizedBox(height: 12),
                Text(
                  'Belum Ada Tiket Aktif',
                  style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'Tiket perjalanan Anda yang akan datang akan tampil di sini.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey.shade600),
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
                Icon(Icons.history_rounded, size: 56, color: Colors.grey.shade400),
                const SizedBox(height: 12),
                Text(
                  'Belum Ada Riwayat Order',
                  style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'Pesanan perjalanan yang telah selesai akan diarsipkan di sini.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey.shade600),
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
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.swap_horiz_rounded, size: 14, color: Colors.white),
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
            _buildWhatsAppCommunityCard(ticket),
            const SizedBox(height: 16),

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
                Icon(Icons.inbox_outlined, size: 54, color: Colors.grey.shade400),
                const SizedBox(height: 12),
                Text(
                  'Belum Ada Pesanan',
                  style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.w700, color: _ink),
                ),
                const SizedBox(height: 6),
                Text(
                  'Belum ada tiket atau pesanan yang terdaftar.',
                  style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey.shade600),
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
                    child: const Icon(Icons.touch_app_rounded, color: Color(0xFF8B6B23), size: 18),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pilih Pesanan',
                          style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700, color: _ink),
                        ),
                        Text(
                          'Pilih salah satu pesanan untuk melihat detail rincian:',
                          style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey.shade600),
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
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
                            '${ticket.originCode} → ${ticket.destinationCode} • ${ticket.departureSchedule}',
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
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8F5E9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.check_circle_rounded, size: 12, color: Color(0xFF2E7D32)),
                          const SizedBox(width: 4),
                          Text(
                            'Dikonfirmasi',
                            style: GoogleFonts.poppins(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF2E7D32),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 20),
                      tooltip: 'Batalkan Pesanan',
                      onPressed: () => _handleDeleteTicket(ticket),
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
        border: Border.all(color: const Color(0xFF25D366).withValues(alpha: 0.6), width: 1.2),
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
          // Avatar stack jemaah
          Row(
            children: [
              SizedBox(
                width: 76,
                height: 26,
                child: Stack(
                  children: [
                    _buildMiniAvatar(0, 'A', const Color(0xFFD4E6F1), const Color(0xFF2471A3)),
                    _buildMiniAvatar(16, 'S', const Color(0xFFFCF3CF), const Color(0xFFB7950B)),
                    _buildMiniAvatar(32, 'R', const Color(0xFFD5F5E3), const Color(0xFF229954)),
                    _buildMiniAvatar(48, '+', const Color(0xFFF2D7D5), const Color(0xFF922B21)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '24 jemaah sudah bergabung',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.grey.shade600,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Tombol Gabung Grup WhatsApp
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton.icon(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Membuka Grup WhatsApp...', style: GoogleFonts.poppins(fontSize: 13)),
                    backgroundColor: const Color(0xFF25D366),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
              icon: const Icon(Icons.chat_rounded, color: Colors.white, size: 18),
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
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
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
                  Clipboard.setData(ClipboardData(text: 'https://${ticket.whatsappGroupUrl}'));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Tautan grup WhatsApp disalin!', style: GoogleFonts.poppins(fontSize: 13)),
                      backgroundColor: const Color(0xFF2E7D32),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.copy_rounded, size: 14, color: Colors.grey.shade600),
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

  Widget _buildMiniAvatar(double left, String initial, Color bg, Color fg) {
    return Positioned(
      left: left,
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
        ),
        alignment: Alignment.center,
        child: Text(
          initial,
          style: GoogleFonts.poppins(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: fg,
          ),
        ),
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
                            ticket.airlines.isNotEmpty ? ticket.airlines.join(', ') : ticket.airline,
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
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: ticket.airlinesConfirmed! ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              ticket.airlinesConfirmed! ? 'Sudah pasti' : 'Rencana (atau setaraf)',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: ticket.airlinesConfirmed! ? const Color(0xFF15803D) : const Color(0xFFB45309),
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
                      '${ticket.originCity} (${ticket.originCode}) → ${ticket.destinationCity} (${ticket.destinationCode})',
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
              _buildDetailRow('Keberangkatan', ticket.departureSchedule.split(' - ').first),
              const Divider(height: 20, thickness: 0.8),
              _buildDetailRow('Kepulangan', ticket.returnDateFormatted),
              const Divider(height: 20, thickness: 0.8),
              _buildDetailRow('Jumlah Peserta', '1 ${ticket.passengerType}'),
              const Divider(height: 20, thickness: 0.8),
              _buildDetailRow('Tipe Kamar', ticket.roomType),
              if (ticket.hotels.isNotEmpty) ...[
                const Divider(height: 20, thickness: 0.8),
                _buildDetailRow(
                  'Hotel',
                  ticket.hotels.map((h) => h.text).join(' · ') +
                      (ticket.hotelsConfirmed != null
                          ? (ticket.hotelsConfirmed! ? ' (Sudah pasti)' : ' (Rencana/setaraf)')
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
    final statusLabel = _billingStatusLabel(ticket);
    final method = (ticket.serverPaymentMethod ?? '').trim();
    final info = _paymentInfo;
    final online = info?.hasOnlinePayment == true;
    final manual = info?.showBankOrQris == true;
    final apiReady = widget.api != null && ticket.bookingId != null;
    final openPayment = ticket.openOnlinePayment;
    final hasOpenOnline = openPayment != null &&
        openPayment.isPending &&
        openPayment.orderId.isNotEmpty;
    final remaining = ticket.remainingAmount;
    final paid = ticket.paidAmount ?? 0;
    final isCancelled = ticket.isCancelled || ticket.status == 'cancelled';
    final paidUnknown = ticket.paymentStatus == 'paid' && remaining == null;
    final fullyPaid = ticket.paymentStatus == 'paid' &&
        remaining != null &&
        remaining <= 0;
    final showOnline = online && apiReady && !hasOpenOnline && !isCancelled && !fullyPaid && !paidUnknown;
    final showRemaining = showOnline &&
        remaining != null &&
        remaining > 0 &&
        (paid > 0 || ticket.paymentStatus == 'partially_paid');
    final showFull = showOnline && !showRemaining;
    final dpAvailable = (info?.downPayment?.amountPerPerson ?? 0) > 0;
    final showDp = showFull && dpAvailable && paid <= 0;
    final pendingManualUpload = ticket.isPendingPayment;
    final showManual = manual &&
        apiReady &&
        !isCancelled &&
        !fullyPaid &&
        ticket.paymentStatus != 'waiting_verification';
    final nothingAvailable = info != null && !online && !manual;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pembayaran',
          style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w700, color: _ink),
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
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Status', style: GoogleFonts.poppins(fontSize: 12, color: Colors.grey.shade600)),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF3CD),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        statusLabel,
                        key: const Key('ticket-payment-status'),
                        textAlign: TextAlign.right,
                        style: GoogleFonts.poppins(fontSize: 11, fontWeight: FontWeight.w700, color: const Color(0xFF856404)),
                      ),
                    ),
                  ),
                ],
              ),
              if (method.isNotEmpty) ...[
                const Divider(height: 20, thickness: 0.8),
                _buildDetailRow('Metode', method),
              ],
              if (ticket.totalPrice != null) ...[
                const Divider(height: 20, thickness: 0.8),
                _buildDetailRow('Total Tagihan', 'Rp ${_formatRupiah(ticket.totalPrice!)}'),
              ],
              if (ticket.paidAmount != null) ...[
                const Divider(height: 20, thickness: 0.8),
                _buildDetailRow('Sudah Dibayar', 'Rp ${_formatRupiah(ticket.paidAmount!)}'),
              ],
              if (ticket.remainingAmount != null) ...[
                const Divider(height: 20, thickness: 0.8),
                _buildDetailRow('Sisa Tagihan', 'Rp ${_formatRupiah(ticket.remainingAmount!)}'),
              ],
              if (openPayment != null && hasOpenOnline) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Pembayaran online menunggu',
                        style: GoogleFonts.poppins(fontSize: 12, fontWeight: FontWeight.w700, color: const Color(0xFF7C5A16)),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${openPayment.orderId} · ${openPayment.statusLabel.isNotEmpty ? openPayment.statusLabel : openPayment.status}',
                        key: const Key('ticket-online-open-info'),
                        style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFF7C5A16)),
                      ),
                      if (apiReady && openPayment.redirectUrl != null && openPayment.redirectUrl!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ElevatedButton(
                          key: const Key('ticket-online-continue'),
                          onPressed: () => _openOnlineCheckout(
                            ticket,
                            purpose: openPayment.purpose,
                            continueOpen: true,
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFDCAE68),
                            foregroundColor: _ink,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text('Lanjutkan Pembayaran', style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (_onlineSyncFailed) ...[
                const SizedBox(height: 12),
                Container(
                  key: const Key('ticket-online-unsynced'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Status pembayaran online belum dapat disinkronkan. Status terakhir dipertahankan.',
                        style: GoogleFonts.poppins(fontSize: 11.5, fontWeight: FontWeight.w600, color: const Color(0xFF7C5A16), height: 1.4),
                      ),
                      if (_onlineSyncNotice.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(_onlineSyncNotice, style: GoogleFonts.poppins(fontSize: 11, color: const Color(0xFF7C5A16))),
                        ),
                      TextButton(
                        key: const Key('ticket-online-retry-sync'),
                        onPressed: () => _loadTickets(syncOnline: true),
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        child: const Text('Cek Ulang'),
                      ),
                    ],
                  ),
                ),
              ],
              if (nothingAvailable) ...[
                const SizedBox(height: 12),
                Text(
                  'Pembayaran belum tersedia. Tagihan dan riwayat pesanan tetap dapat dibaca.',
                  key: const Key('ticket-payment-unavailable'),
                  style: GoogleFonts.poppins(fontSize: 11.5, color: const Color(0xFF64748B), height: 1.45),
                ),
              ],
              if (showRemaining) ...[
                const SizedBox(height: 12),
                ElevatedButton(
                  key: const Key('ticket-online-remaining'),
                  onPressed: () => _openOnlineCheckout(ticket, purpose: 'remaining'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDCAE68),
                    foregroundColor: _ink,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('Lunasi Sisa', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700)),
                ),
              ],
              if (showFull) ...[
                const SizedBox(height: 12),
                ElevatedButton(
                  key: const Key('ticket-online-full'),
                  onPressed: () => _openOnlineCheckout(ticket, purpose: 'full'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDCAE68),
                    foregroundColor: _ink,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('Bayar Online', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w700)),
                ),
              ],
              if (showDp) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  key: const Key('ticket-online-dp'),
                  onPressed: () => _openOnlineCheckout(ticket, purpose: 'dp'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _ink,
                    side: const BorderSide(color: Color(0xFFDCAE68)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('Bayar DP', style: GoogleFonts.poppins(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ],
              if (showManual) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const Key('ticket-open-proof'),
                  onPressed: () => _openManualProof(ticket),
                  icon: const Icon(Icons.upload_file_rounded, size: 17),
                  label: Text('Unggah Bukti Pembayaran', style: GoogleFonts.poppins(fontSize: 12.5, fontWeight: FontWeight.w600)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _ink,
                    side: const BorderSide(color: Color(0xFFDCAE68)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ],
              if (showManual && pendingManualUpload) ...[
                const SizedBox(height: 4),
                Text(
                  'Bukti transfer akan berstatus menunggu verifikasi admin (bukan langsung lunas).',
                  style: GoogleFonts.poppins(fontSize: 10.5, color: const Color(0xFF64748B)),
                ),
              ],
            ],
          ),
        ),
      ],
    );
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
                  'RH',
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
                      content: Text('Menghubungi ${ticket.tourLeaderName}...', style: GoogleFonts.poppins(fontSize: 13)),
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
                  child: const Icon(Icons.phone_outlined, color: _ink, size: 18),
                ),
              ),
              const SizedBox(width: 8),
              // Tombol WhatsApp
              InkWell(
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Membuka chat WhatsApp ${ticket.tourLeaderName}...', style: GoogleFonts.poppins(fontSize: 13)),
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
                  child: const Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFF25D366), size: 18),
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
          style: GoogleFonts.poppins(
            fontSize: 12,
            color: Colors.grey.shade600,
          ),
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
  Widget _buildTicketCard(TicketOrder ticket, {required bool isHistory, bool isDetailMode = false}) {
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
          onTap: isHistory
              ? () {
                  Navigator.of(context).push(
                    SmoothPageRoute(page: ETicketViewPage(ticket: ticket)),
                  );
                }
              : null,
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
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
                            ticket.airlines.isNotEmpty ? ticket.airlines.join(', ') : ticket.airline,
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFFD71921),
                            ),
                          ),
                          Text(
                            ticket.flightNumber,
                            style: GoogleFonts.poppins(fontSize: 11, color: Colors.grey.shade600),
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
                              style: GoogleFonts.poppins(fontSize: 10.5, fontWeight: FontWeight.w600),
                            ),
                            Text(
                              ticket.flightRoute,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.poppins(fontSize: 10, color: Colors.grey.shade600),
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
                          onTap: () {
                            Navigator.of(context).push(
                              SmoothPageRoute(page: ETicketViewPage(ticket: ticket)),
                            );
                          },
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
                        child: isDetailMode
                            ? _buildActionButton(
                                label: 'Hapus',
                                icon: Icons.delete_outline_rounded,
                                onTap: () => _handleDeleteTicket(ticket),
                              )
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
            const Icon(Icons.access_time_rounded, size: 12, color: Color(0xFF856404)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                'Menunggu Pembayaran',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(fontSize: 9.5, fontWeight: FontWeight.w600, color: const Color(0xFF856404)),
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
            const Icon(Icons.check_circle_rounded, size: 12, color: Color(0xFF155724)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                'Sudah Dibayar',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.poppins(fontSize: 9.5, fontWeight: FontWeight.w600, color: const Color(0xFF155724)),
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
        style: GoogleFonts.poppins(fontSize: 9.5, fontWeight: FontWeight.w600, color: const Color(0xFF383D41)),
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
              style: GoogleFonts.poppins(fontSize: 8.5, fontWeight: FontWeight.w600, color: _ink),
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
