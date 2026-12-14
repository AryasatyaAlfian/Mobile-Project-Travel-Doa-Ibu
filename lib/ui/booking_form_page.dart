import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/smooth_page_route.dart';
import '../main.dart';
import '../models/models.dart';
import '../models/ticket_order.dart';
import '../services/travel_api.dart';
import 'widgets/order_payment_dialog.dart';

const Color _bg = Color(0xFFFFF8EC);
const Color _gold = Color(0xFFECC485);
const Color _goldText = Color(0xFFB57F26);
const Color _selected = Color(0xFFFBEBD0);
const Color _ink = Color(0xFF121413);
const Color _muted = Color(0xFF72787D);
const Color _border = Color(0xFFEFE7DB);
const Color _fieldBorder = Color(0xFFE6E1D8);
const Color _danger = Color(0xFFD92D20);

class BookingFormPage extends StatefulWidget {
  const BookingFormPage({
    super.key,
    required this.package,
    required this.api,
    this.initialSelectedGroup,
    this.initialRoomType,
    this.initialRoomPrice,
  });

  final TravelPackage package;
  final TravelApi api;
  final DepartureGroupItem? initialSelectedGroup;
  final String? initialRoomType;
  final double? initialRoomPrice;

  @override
  State<BookingFormPage> createState() => _BookingFormPageState();
}

class _BookingFormPageState extends State<BookingFormPage> {
  /// Empat langkah nyata: 1 Data Diri, 2 Detail Pesanan, 3 Konfirmasi, 4 Pembayaran.
  int _currentStep = 1;

  // ---- Step 1: Data Diri ----
  final _nameController = TextEditingController();
  final _nikController = TextEditingController();
  final _passportController = TextEditingController();
  final _whatsappController = TextEditingController();
  final _emailController = TextEditingController();
  // Kota tidak pernah diisi otomatis; harus dari input pengguna atau profil sah.
  final _cityController = TextEditingController();
  DateTime? _birthDate;

  // ---- Step 2: Detail Pesanan ----
  DepartureGroupItem? _selectedGroup;
  DateTime? _preferredDate;
  String? _selectedRoom;
  double _roomPrice = 0.0;
  int _adultCount = 2;
  int _childCount = 0;
  late final List<Map<String, dynamic>> _roomOptions;

  // ---- Step 3: Konfirmasi ----
  bool _isDpSelected = false;
  bool _termsAccepted = false;
  Map<String, String> _fieldErrors = const {};
  String? _inlineError;
  bool _isSubmitting = false;

  // Data /payment-info untuk opsi DP. DP hanya sah bila server mengirim
  // down_payment.amount_per_person > 0.
  Map<String, dynamic>? _paymentInfo;
  bool _paymentInfoLoading = false;
  String? _paymentInfoError;

  // ---- Step 4: Pembayaran ----
  bool _bookingSubmitted = false;
  int? _bookingId;
  String? _bookingCode;
  Map<String, dynamic>? _bookingDetail;
  bool _loadingBookingDetail = false;
  String? _bookingDetailError;
  bool _paymentDialogOpen = false;

  // Rekonsiliasi bila POST /bookings terputus sebelum ID diterima.
  BookingRequest? _attemptedRequest;
  bool _uncertainSubmit = false;
  bool _reconciling = false;
  bool _reconcileDone = false;
  String? _reconcileError;
  List<Map<String, dynamic>> _reconcileCandidates = const [];

  static const Set<String> _step1FieldKeys = {
    'customer_name',
    'nik',
    'birth_date',
    'passport_number',
    'customer_whatsapp',
    'customer_email',
    'customer_city',
  };

  static const Set<String> _step2FieldKeys = {
    'package_category_id',
    'package_id',
    'departure_group_id',
    'preferred_date',
    'room_type',
    'participants',
  };

  static const Set<String> _knownFieldKeys = {
    'customer_name',
    'nik',
    'birth_date',
    'passport_number',
    'customer_whatsapp',
    'customer_email',
    'customer_city',
    'package_category_id',
    'package_id',
    'departure_group_id',
    'preferred_date',
    'room_type',
    'participants',
    'payment_type',
    'terms_accepted',
    'contact_preference',
  };

  @override
  void initState() {
    super.initState();

    // Opsi kamar hanya dari pricing backend. Tidak ada kategori/harga karangan.
    final pricing = widget.package.pricing;
    final List<Map<String, dynamic>> options = [];
    if (pricing != null && pricing.isNotEmpty) {
      for (final entry in pricing.entries) {
        if (entry.value is num && (entry.value as num) > 0) {
          final rawKey = entry.key.toLowerCase().trim();
          final String displayName = rawKey == 'quad'
              ? 'Quad'
              : (rawKey == 'triple'
                    ? 'Triple'
                    : (rawKey == 'double' ? 'Double' : entry.key));
          final double price = (entry.value as num).toDouble();
          final String capacity = rawKey == 'quad'
              ? '4 org / kamar'
              : (rawKey == 'triple'
                    ? '3 org / kamar'
                    : (rawKey == 'double' ? '2 org / kamar' : ''));
          options.add({
            'key': entry.key,
            'name': displayName,
            'label': displayName,
            'capacity': capacity,
            'price': price,
            'formatted': 'Rp ${_formatPriceCompact(price)}',
          });
        }
      }
    }
    _roomOptions = options;

    // Prefill hanya dari profil yang sah; kota tetap kosong bila profil tidak memuatnya.
    final user = TravelApi.currentUser;
    if (user != null) {
      _nameController.text = user.name;
      _emailController.text = user.email;
      if (user.phone != null && user.phone!.isNotEmpty) {
        _whatsappController.text = user.phone!;
      }
    }
    _prefillCityFromProfile();

    if (_roomOptions.isNotEmpty) {
      final match = widget.initialRoomType == null
          ? _roomOptions.first
          : _roomOptions.firstWhere(
              (o) =>
                  o['name'] == widget.initialRoomType ||
                  o['key'] == widget.initialRoomType,
              orElse: () => _roomOptions.first,
            );
      _selectedRoom = match['name'] as String;
      _roomPrice = (match['price'] as num).toDouble();
    } else {
      _selectedRoom = null;
      _roomPrice = widget.package.startingPrice ?? 0.0;
    }

    if (widget.initialSelectedGroup != null) {
      _selectedGroup = widget.initialSelectedGroup;
    } else if (widget.package.departureGroups.isNotEmpty) {
      final firstOpen = widget.package.departureGroups.indexWhere(
        (g) => !g.isFull,
      );
      _selectedGroup = firstOpen != -1
          ? widget.package.departureGroups[firstOpen]
          : widget.package.departureGroups.first;
    } else {
      _preferredDate = widget.package.departureDate;
    }
  }

  Future<void> _prefillCityFromProfile() async {
    if (widget.api.client.token?.isNotEmpty != true) return;
    try {
      final profile = await widget.api.getProfile();
      final raw = profile['city'] ?? profile['customer_city'];
      final city = raw?.toString().trim() ?? '';
      if (!mounted) return;
      if (city.isNotEmpty &&
          _cityController.text.trim().isEmpty &&
          _currentStep == 1) {
        _cityController.text = city;
      }
    } catch (_) {
      // Profil opsional; kota tetap harus diisi pengguna secara manual.
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nikController.dispose();
    _passportController.dispose();
    _whatsappController.dispose();
    _emailController.dispose();
    _cityController.dispose();
    super.dispose();
  }

  // ---- Perhitungan ----

  int get _totalParticipants => _adultCount + _childCount;

  /// Mengikuti urutan aturan BE: harga grup → harga kamar → harga mulai paket.
  double get _pricePerPerson {
    final groupPrice = _selectedGroup?.price;
    if (groupPrice != null && groupPrice > 0) return groupPrice;
    if (_selectedRoom != null && _roomPrice > 0) return _roomPrice;
    return widget.package.startingPrice ?? 0.0;
  }

  bool get _hasPrice => _pricePerPerson > 0;

  double get _totalPrice => _pricePerPerson * _totalParticipants;

  /// DP per orang hanya dari `/payment-info`; tidak ada 30% atau Rp10 juta tetap.
  int get _dpPerPerson {
    final dp = _paymentInfo?['down_payment'];
    if (dp is Map) {
      final value = dp['amount_per_person'];
      if (value is num && value > 0) return value.toInt();
    }
    return 0;
  }

  /// Pratinjau DP = min(total, DP per orang × jumlah peserta).
  double get _dpPreview {
    if (_dpPerPerson <= 0 || !_hasPrice) return 0;
    final raw = _dpPerPerson * _totalParticipants * 1.0;
    return raw > _totalPrice ? _totalPrice : raw;
  }

  /// Dua opsi hanya ditampilkan bila DP sah dan nilainya benar-benar berbeda
  /// dari pelunasan penuh.
  bool get _dpAvailable =>
      _paymentInfo != null &&
      _dpPerPerson > 0 &&
      _hasPrice &&
      _dpPreview > 0 &&
      _dpPreview < _totalPrice;

  bool get _isDpEffective => _dpAvailable && _isDpSelected;

  // ---- Navigasi ----

  void _goToStep(int step) {
    setState(() {
      _inlineError = null;
      _currentStep = step;
    });
    if (step == 3) {
      _ensurePaymentInfo();
    }
  }

  void _handleBack() {
    if (_currentStep == 4) {
      if (_bookingSubmitted) {
        _leaveToTickets();
      } else {
        _goToStep(3);
      }
      return;
    }
    if (_currentStep > 1) {
      _goToStep(_currentStep - 1);
    } else {
      Navigator.of(context).pop();
    }
  }

  void _leaveToTickets() {
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      SmoothPageRoute(
        page: MainScreen(
          api: widget.api,
          initialIndex: 1,
          initialTicketId: _bookingCode,
        ),
      ),
      (route) => false,
    );
  }

  // ---- Validasi ----

  String _normalizeWhatsapp(String raw) {
    var wa = raw.replaceAll(RegExp(r'[\s\-\.\(\)]'), '');
    if (wa.startsWith('+62')) {
      final rest = wa.substring(3);
      if (rest.startsWith('8')) {
        wa = '0$rest';
      } else if (rest.startsWith('0')) {
        wa = rest;
      }
    } else if (wa.startsWith('62')) {
      final rest = wa.substring(2);
      if (rest.startsWith('8')) {
        wa = '0$rest';
      } else if (rest.startsWith('0')) {
        wa = rest;
      }
    }
    return wa;
  }

  Map<String, String> _validateStep1() {
    final errors = <String, String>{};
    if (_nameController.text.trim().isEmpty) {
      errors['customer_name'] = 'Nama Lengkap wajib diisi.';
    }

    final nik = _nikController.text.trim();
    if (nik.isNotEmpty && !RegExp(r'^[0-9]{16}$').hasMatch(nik)) {
      errors['nik'] = 'NIK harus 16 digit angka.';
    }

    final passport = _passportController.text.trim();
    if (passport.isNotEmpty) {
      if (!RegExp(r'^[A-Za-z0-9]+$').hasMatch(passport)) {
        errors['passport_number'] = 'Nomor paspor hanya boleh huruf dan angka.';
      } else if (passport.length > 20) {
        errors['passport_number'] = 'Nomor paspor maksimal 20 karakter.';
      }
    }

    if (_birthDate != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final birth = DateTime(
        _birthDate!.year,
        _birthDate!.month,
        _birthDate!.day,
      );
      if (!birth.isBefore(today)) {
        errors['birth_date'] = 'Tanggal lahir harus sebelum hari ini.';
      }
    }

    final rawWa = _whatsappController.text.trim();
    if (rawWa.isEmpty) {
      errors['customer_whatsapp'] = 'Nomor WhatsApp wajib diisi.';
    } else {
      final wa = _normalizeWhatsapp(rawWa);
      if (wa != rawWa) {
        _whatsappController.text = wa;
      }
      if (!RegExp(r'^08[0-9]{8,11}$').hasMatch(wa)) {
        errors['customer_whatsapp'] =
            'Format WhatsApp tidak valid (contoh: 08123456789).';
      }
    }

    final email = _emailController.text.trim();
    if (email.isEmpty) {
      errors['customer_email'] = 'Alamat email wajib diisi.';
    } else if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      errors['customer_email'] = 'Email tidak valid.';
    }

    if (_cityController.text.trim().isEmpty) {
      errors['customer_city'] = 'Kota domisili wajib diisi.';
    }
    return errors;
  }

  Map<String, String> _validateStep2() {
    final errors = <String, String>{};
    if (widget.package.category?.id == null) {
      errors['package_category_id'] =
          'Kategori paket belum tersedia. Muat ulang detail paket.';
    }
    if (widget.package.departureGroups.isNotEmpty && _selectedGroup == null) {
      errors['departure_group_id'] = 'Pilih jadwal keberangkatan.';
    } else if (_selectedGroup != null) {
      if (_selectedGroup!.isFull) {
        errors['departure_group_id'] =
            'Jadwal rombongan yang dipilih sudah penuh.';
      } else if (_selectedGroup!.remainingQuota != null &&
          _totalParticipants > _selectedGroup!.remainingQuota!) {
        errors['participants'] =
            'Sisa kuota hanya ${_selectedGroup!.remainingQuota} peserta.';
      }
    }
    if (widget.package.departureGroups.isEmpty && _preferredDate != null) {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final picked = DateTime(
        _preferredDate!.year,
        _preferredDate!.month,
        _preferredDate!.day,
      );
      if (!picked.isAfter(today)) {
        errors['preferred_date'] =
            'Tanggal keberangkatan harus setelah hari ini.';
      }
    }
    if (_totalParticipants < 1) {
      errors['participants'] = 'Jumlah jemaah minimal 1 orang.';
    }
    if (_roomOptions.isNotEmpty && _selectedRoom == null) {
      errors['room_type'] = 'Pilih tipe kamar.';
    }
    return errors;
  }

  Map<String, String> _validateForSubmit() {
    final errors = <String, String>{..._validateStep1(), ..._validateStep2()};
    if (!_termsAccepted) {
      errors['terms_accepted'] = 'Anda harus menyetujui Syarat & Ketentuan.';
    }
    // Bila payment-info tidak tersedia, hanya opsi lunas yang dikirim.
    // Tidak ada validasi tambahan yang mengarang nilai DP.
    return errors;
  }

  void _replaceErrors(
    Map<String, String> fresh,
    Set<String> scope, {
    String? banner,
  }) {
    final next = Map<String, String>.from(_fieldErrors);
    next.removeWhere((key, _) => scope.contains(key));
    next.addAll(fresh);
    setState(() {
      _fieldErrors = next;
      _inlineError = banner;
    });
  }

  void _clearFieldError(String field) {
    if (_fieldErrors.containsKey(field)) {
      setState(() {
        _fieldErrors = Map<String, String>.from(_fieldErrors)..remove(field);
      });
    }
  }

  void _onStep1Next() {
    final errors = _validateStep1();
    if (errors.isNotEmpty) {
      _replaceErrors(errors, _step1FieldKeys);
      return;
    }
    _replaceErrors(const {}, _step1FieldKeys);
    _goToStep(2);
  }

  void _onStep2Next() {
    final errors = _validateStep2();
    if (errors.isNotEmpty) {
      _replaceErrors(errors, _step2FieldKeys);
      return;
    }
    _replaceErrors(const {}, _step2FieldKeys);
    _goToStep(3);
  }

  // ---- Info pembayaran (hanya untuk opsi DP) ----

  Future<void> _ensurePaymentInfo() async {
    if (_paymentInfoLoading || _paymentInfo != null) return;
    setState(() {
      _paymentInfoLoading = true;
      _paymentInfoError = null;
    });
    try {
      final info = await widget.api.paymentInfo();
      if (!mounted) return;
      setState(() {
        _paymentInfo = info;
        _paymentInfoLoading = false;
        _paymentInfoError = null;
        if (!_dpAvailable) _isDpSelected = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _paymentInfoLoading = false;
        _paymentInfoError = e.message.isNotEmpty
            ? e.message
            : 'Informasi pembayaran gagal dimuat.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _paymentInfoLoading = false;
        _paymentInfoError = 'Informasi pembayaran gagal dimuat.';
      });
    }
  }

  Future<void> _retryPaymentInfo() async {
    setState(() {
      _paymentInfo = null;
      _paymentInfoLoading = false;
      _paymentInfoError = null;
    });
    await _ensurePaymentInfo();
  }

  // ---- Submit satu POST /bookings ----

  Future<void> _submitBooking() async {
    if (_isSubmitting || _bookingSubmitted) return;

    final errors = _validateForSubmit();
    if (errors.isNotEmpty) {
      final next = Map<String, String>.from(_fieldErrors)..addAll(errors);
      setState(() {
        _fieldErrors = next;
        _inlineError = 'Periksa kembali data pesanan Anda.';
      });
      return;
    }

    final categoryId = widget.package.category?.id;
    if (categoryId == null) {
      setState(() {
        _fieldErrors = {
          ..._fieldErrors,
          'package_category_id':
              'Kategori paket belum tersedia. Muat ulang detail paket.',
        };
        _inlineError = 'Periksa kembali data pesanan Anda.';
      });
      return;
    }

    if (widget.api.client.token?.isNotEmpty != true) {
      setState(() {
        _inlineError =
            'Sesi Anda belum aktif. Silakan masuk terlebih dahulu agar pesanan tersimpan di akun Anda.';
      });
      return;
    }

    final request = BookingRequest(
      packageCategoryId: categoryId,
      packageId: widget.package.id,
      departureGroupId: _selectedGroup?.id,
      roomType: _selectedRoom,
      paymentType: _isDpEffective ? 'dp' : 'full',
      nik: _nikController.text.trim(),
      passportNumber: _passportController.text.trim().toUpperCase(),
      birthDate: _birthDate,
      customerName: _nameController.text.trim(),
      customerWhatsapp: _normalizeWhatsapp(_whatsappController.text.trim()),
      customerEmail: _emailController.text.trim(),
      customerCity: _cityController.text.trim(),
      participants: _totalParticipants,
      preferredDate: _selectedGroup == null ? _preferredDate : null,
      specialRequests: null,
      contactPreference: 'whatsapp',
      termsAccepted: _termsAccepted,
    );
    _attemptedRequest = request;

    setState(() {
      _isSubmitting = true;
      _inlineError = null;
      _uncertainSubmit = false;
      _reconciling = false;
      _reconcileDone = false;
      _reconcileError = null;
      _reconcileCandidates = const [];
    });

    try {
      final result = await widget.api.submitBooking(request);
      final booking =
          (result['data'] as Map?)?.cast<String, dynamic>() ??
          const <String, dynamic>{};
      final rawId = booking['id'];
      final id = rawId is num ? rawId.toInt() : int.tryParse('$rawId');
      if (id == null) {
        // Respons 2xx tanpa ID: jangan POST ulang; rekonsiliasi lewat GET.
        throw ApiException(
          'Respons pemesanan dari server tidak memuat ID pesanan.',
        );
      }
      final code = booking['booking_code']?.toString();
      if (!mounted) return;
      setState(() {
        _bookingSubmitted = true;
        _bookingId = id;
        _bookingCode = (code != null && code.isNotEmpty) ? code : null;
        _bookingDetail = null;
        _bookingDetailError = null;
        _isSubmitting = false;
        _fieldErrors = const {};
        _inlineError = null;
        _currentStep = 4;
      });
      _loadBookingDetail();
    } on ApiException catch (e) {
      _handleSubmitError(e);
    } catch (_) {
      _handleUncertainSubmitFailure();
    } finally {
      if (mounted && !_bookingSubmitted && _isSubmitting) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _handleSubmitError(ApiException e) {
    if (!mounted) return;
    if (e.statusCode == 422) {
      final mapped = <String, String>{};
      final unmapped = <String>[];
      e.errors.forEach((field, messages) {
        final message = messages.isNotEmpty ? messages.first : '';
        if (message.isEmpty) return;
        if (_knownFieldKeys.contains(field)) {
          mapped[field] = message;
        } else {
          unmapped.add(message);
        }
      });
      setState(() {
        _isSubmitting = false;
        _fieldErrors = {..._fieldErrors, ...mapped};
        _inlineError = unmapped.isNotEmpty
            ? unmapped.join(' ')
            : (mapped.isNotEmpty
                  ? 'Periksa kembali data pesanan Anda.'
                  : (e.message.isNotEmpty
                        ? e.message
                        : 'Periksa kembali data pesanan Anda.'));
      });
      return;
    }

    if (e.statusCode == null) {
      // Koneksi putus/timeout: status pesanan belum pasti. Jangan POST ulang
      // otomatis; periksa daftar pesanan milik akun ini.
      _handleUncertainSubmitFailure();
      return;
    }

    String message;
    switch (e.statusCode) {
      case 401:
        message =
            'Sesi Anda telah berakhir. Silakan masuk kembali untuk melanjutkan pemesanan.';
        break;
      case 403:
        message = 'Akun Anda tidak berhak membuat pesanan ini.';
        break;
      case 429:
        message = 'Terlalu banyak percobaan. Tunggu sebentar lalu coba lagi.';
        break;
      case 503:
        message = 'Layanan pemesanan tidak dapat dihubungi. Coba lagi.';
        break;
      default:
        message = e.message.isNotEmpty
            ? e.message
            : 'Pesanan gagal diproses. Coba lagi.';
    }
    setState(() {
      _isSubmitting = false;
      _inlineError = message;
    });
  }

  void _handleUncertainSubmitFailure() {
    if (!mounted) return;
    setState(() {
      _isSubmitting = false;
      _uncertainSubmit = true;
      _inlineError =
          'Koneksi terputus sebelum server mengonfirmasi pesanan. Kami memeriksa daftar pesanan Anda agar tidak membuat pesanan ganda.';
    });
    _reconcileWithServer();
  }

  bool _matchesAttemptedBooking(Map<String, dynamic> row) {
    final request = _attemptedRequest;
    if (request == null) return false;
    final status = (row['status'] ?? '').toString().toLowerCase();
    if (status == 'cancelled') return false;

    final name = row['customer_name'];
    final wa = row['customer_whatsapp'];
    final participants = (row['participants'] as num?)?.toInt();
    if (name == null || wa == null || participants == null) return false;

    String norm(String value) => value.trim().toLowerCase();
    if (participants != request.participants) return false;
    if (norm('$name') != norm(request.customerName)) return false;
    final digits = '$wa'.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits != request.customerWhatsapp) return false;

    final room = row['room_type'];
    if (request.roomType != null &&
        room != null &&
        norm('$room') != norm(request.roomType!)) {
      return false;
    }
    final paymentType = row['payment_type'];
    if (paymentType != null &&
        norm('$paymentType') != norm(request.paymentType)) {
      return false;
    }
    return true;
  }

  Future<void> _reconcileWithServer() async {
    if (_reconciling) return;
    setState(() {
      _reconciling = true;
      _reconcileError = null;
      _reconcileDone = false;
    });
    try {
      final rows = await widget.api.myBookings();
      final candidates = rows.where(_matchesAttemptedBooking).toList();
      if (!mounted) return;
      setState(() {
        _reconciling = false;
        _reconcileDone = true;
        _reconcileCandidates = candidates;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _reconciling = false;
        _reconcileDone = true;
        _reconcileError =
            'Daftar pesanan belum dapat diperiksa. Coba muat ulang pemeriksaan atau buka Tiket Saya.';
      });
    }
  }

  void _adoptCandidate(Map<String, dynamic> row) {
    final id = (row['id'] as num?)?.toInt();
    if (id == null) return;
    final code = row['booking_code']?.toString();
    setState(() {
      _bookingSubmitted = true;
      _bookingId = id;
      _bookingCode = (code != null && code.isNotEmpty) ? code : null;
      _bookingDetail = null;
      _bookingDetailError = null;
      _uncertainSubmit = false;
      _reconcileCandidates = const [];
      _inlineError = null;
      _currentStep = 4;
    });
    _loadBookingDetail();
  }

  // ---- Detail pesanan dari server (GET /me/bookings/{id}) ----

  Future<void> _loadBookingDetail() async {
    final id = _bookingId;
    if (id == null) return;
    setState(() {
      _loadingBookingDetail = true;
      _bookingDetailError = null;
    });
    try {
      final response = await widget.api.client.get('/me/bookings/$id');
      final raw = response['data'];
      final data = raw is Map
          ? Map<String, dynamic>.from(raw)
          : Map<String, dynamic>.from(response);
      if (data['id'] == null &&
          data['booking_code'] == null &&
          data['billing'] == null) {
        throw ApiException('Detail pesanan dari server tidak lengkap.');
      }
      if (!mounted) return;
      setState(() {
        _bookingDetail = data;
        if (_bookingCode == null || _bookingCode!.isEmpty) {
          final code = data['booking_code']?.toString();
          if (code != null && code.isNotEmpty) _bookingCode = code;
        }
        _loadingBookingDetail = false;
        _bookingDetailError = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingBookingDetail = false;
        _bookingDetailError = e.message.isNotEmpty
            ? e.message
            : 'Detail pesanan gagal dimuat.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingBookingDetail = false;
        _bookingDetailError = 'Detail pesanan gagal dimuat.';
      });
    }
  }

  TicketOrder _ticketFromDetail(Map<String, dynamic> detail) {
    final billing =
        (detail['billing'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final departure =
        (detail['departure_group'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final ticket =
        (detail['ticket'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final packageName =
        (detail['package_name'] ??
                (detail['package'] as Map?)?['name'] ??
                widget.package.name)
            .toString();
    final rawDate = departure['departure_date'] ?? detail['preferred_date'];
    final date = rawDate == null ? null : DateTime.tryParse('$rawDate');
    return TicketOrder(
      id: (_bookingCode ?? detail['booking_code'] ?? '${detail['id'] ?? ''}')
          .toString(),
      route: packageName,
      packageName: packageName,
      status: (detail['status'] ?? 'new').toString(),
      airline: widget.package.airline ?? 'Belum tersedia',
      flightNumber: '-',
      departureSchedule: date == null
          ? '-'
          : '${date.day}/${date.month}/${date.year}',
      flightRoute: '-',
      departureAirport: '-',
      arrivalAirport: '-',
      arrivalSchedule: '-',
      flightDuration: '-',
      passengerName: (detail['customer_name'] ?? _nameController.text)
          .toString(),
      imageUrl: widget.package.image ?? '',
      backendBookingId:
          (detail['id'] as num?)?.toInt() ??
          (detail['id'] is String ? int.tryParse('${detail['id']}') : null) ??
          _bookingId,
      canCancel: detail['can_cancel'] as bool? ?? false,
      backendStatusLabel: detail['status_label'] as String?,
      statusGroup: detail['status_group'] as String?,
      paymentStatus: billing['payment_status'] as String?,
      paymentStatusLabel: billing['payment_status_label'] as String?,
      amountDue: (billing['remaining_amount'] as num?)?.toDouble(),
      paidAmount: (billing['paid_amount'] as num?)?.toDouble(),
      participantCount: (detail['participants'] as num?)?.toInt(),
      roomTypeValue: detail['room_type'] as String?,
      returnDate: departure['return_date'] as String?,
      paymentMethodName: detail['payment_method'] as String?,
      whatsappGroupUrlValue: departure['whatsapp_group_url'] as String?,
      tourLeaderNameValue: departure['tour_leader_name'] as String?,
      serverTicketNumber: ticket['ticket_number'] as String?,
      createdAt: date,
    );
  }

  Future<void> _openPaymentDialog() async {
    if (_paymentDialogOpen) return;
    final detail = _bookingDetail;
    if (detail == null) return;
    setState(() => _paymentDialogOpen = true);
    try {
      final ticket = _ticketFromDetail(detail);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => OrderPaymentDialog(
          api: widget.api,
          ticket: ticket,
          onUpdated: _loadBookingDetail,
        ),
      );
    } finally {
      if (mounted) setState(() => _paymentDialogOpen = false);
    }
  }

  void _confirmLeavePayment() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Batalkan Pembayaran?',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        content: Text(
          'Pesanan ${_bookingCode ?? ''} tetap tersimpan dan dapat dibayar kapan saja dari Tiket Saya. Anda tidak akan membuat pesanan baru.',
          style: const TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Kembali'),
          ),
          TextButton(
            key: const ValueKey('pay_later_button'),
            onPressed: () {
              Navigator.pop(dialogContext);
              _leaveToTickets();
            },
            child: const Text(
              'Bayar Nanti',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  // ---- Build ----

  @override
  Widget build(BuildContext context) {
    final bookingCreated = _bookingSubmitted && _currentStep == 4;
    return PopScope(
      canPop: !bookingCreated,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && bookingCreated) {
          _leaveToTickets();
        }
      },
      child: Scaffold(
        backgroundColor: _bg,
        appBar: AppBar(
          backgroundColor: _bg,
          surfaceTintColor: _bg,
          elevation: 0,
          centerTitle: true,
          leadingWidth: 64,
          leading: Padding(
            padding: const EdgeInsets.only(left: 20),
            child: Center(
              child: Material(
                color: Colors.white,
                shape: const CircleBorder(),
                child: InkWell(
                  key: const ValueKey('booking_back_button'),
                  customBorder: const CircleBorder(),
                  onTap: _handleBack,
                  child: const SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(Icons.arrow_back, size: 20, color: _ink),
                  ),
                ),
              ),
            ),
          ),
          title: const Text(
            'Selesaikan Pesananmu',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              const SizedBox(height: 4),
              _buildStepperHeader(),
              if (_inlineError != null) _buildInlineError(),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, animation) =>
                      FadeTransition(opacity: animation, child: child),
                  child: KeyedSubtree(
                    key: ValueKey<int>(_currentStep),
                    child: _buildStepBody(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepBody() {
    switch (_currentStep) {
      case 1:
        return _buildStep1DataDiri();
      case 2:
        return _buildStep2DetailPesanan();
      case 3:
        return _buildStep3Konfirmasi();
      default:
        return _buildStep4Pembayaran();
    }
  }

  Widget _buildInlineError() {
    return Container(
      key: const ValueKey('booking_inline_error'),
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFDE8E8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF8B4B4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(Icons.error_outline, size: 18, color: _danger),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _inlineError!,
              style: const TextStyle(
                fontSize: 12,
                height: 1.4,
                color: Color(0xFF991B1B),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- Stepper ----

  Widget _buildStepperHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: _buildStepCircle(stepNumber: 1, label: 'Data Diri')),
          _buildStepDivider(completed: _currentStep > 1),
          Expanded(
            child: _buildStepCircle(stepNumber: 2, label: 'Detail Pesanan'),
          ),
          _buildStepDivider(completed: _currentStep > 2),
          Expanded(child: _buildStepCircle(stepNumber: 3, label: 'Konfirmasi')),
          _buildStepDivider(completed: _currentStep > 3),
          Expanded(child: _buildStepCircle(stepNumber: 4, label: 'Pembayaran')),
        ],
      ),
    );
  }

  Widget _buildStepCircle({required int stepNumber, required String label}) {
    final isCompleted = _currentStep > stepNumber;
    final isActive = _currentStep == stepNumber;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 38,
          height: 38,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (isActive)
                Container(
                  width: 38,
                  height: 38,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: _selected,
                  ),
                ),
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (isActive || isCompleted) ? _gold : Colors.white,
                  border: Border.all(
                    color: (isActive || isCompleted)
                        ? _gold
                        : const Color(0xFFDCE3EA),
                    width: 1.4,
                  ),
                ),
                child: Center(
                  child: isCompleted
                      ? const Icon(Icons.check, size: 15, color: _ink)
                      : Text(
                          '$stepNumber',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: isActive ? _ink : _muted,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: (isActive || isCompleted)
                  ? FontWeight.w700
                  : FontWeight.w500,
              color: (isActive || isCompleted) ? _ink : _muted,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStepDivider({required bool completed}) {
    return SizedBox(
      width: 10,
      child: Padding(
        padding: const EdgeInsets.only(top: 18.5),
        child: Container(
          height: 1.2,
          color: completed ? _gold : const Color(0xFFDCE3EA),
        ),
      ),
    );
  }

  // ---- Step 1: Data Diri ----

  Widget _buildStep1DataDiri() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        _buildInputField(
          label: 'Nama Lengkap (sesuai paspor)',
          hint: 'nama sesuai KTP/paspor',
          icon: Icons.person_outline,
          controller: _nameController,
          fieldKey: 'booking_name',
          requiredField: true,
          errorText: _fieldErrors['customer_name'],
          onChanged: (_) => _clearFieldError('customer_name'),
        ),
        const SizedBox(height: 16),
        _buildInputField(
          label: 'NIK',
          hint: 'masukkan 16 digit NIK',
          icon: Icons.badge_outlined,
          controller: _nikController,
          fieldKey: 'booking_nik',
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          errorText: _fieldErrors['nik'],
          onChanged: (_) => _clearFieldError('nik'),
        ),
        const SizedBox(height: 16),
        _buildBirthDateField(),
        const SizedBox(height: 16),
        _buildInputField(
          label: 'Nomor Paspor',
          hint: 'Contoh: C1234567',
          icon: Icons.contact_mail_outlined,
          controller: _passportController,
          fieldKey: 'booking_passport',
          errorText: _fieldErrors['passport_number'],
          onChanged: (_) => _clearFieldError('passport_number'),
        ),
        const SizedBox(height: 16),
        _buildInputField(
          label: 'Nomor WhatsApp',
          hint: '+62 8XXX XXXX XXX',
          icon: Icons.phone_outlined,
          controller: _whatsappController,
          fieldKey: 'booking_whatsapp',
          keyboardType: TextInputType.phone,
          requiredField: true,
          errorText: _fieldErrors['customer_whatsapp'],
          onChanged: (_) => _clearFieldError('customer_whatsapp'),
        ),
        const SizedBox(height: 16),
        _buildInputField(
          label: 'Email',
          hint: 'nama@gmail.com',
          icon: Icons.mail_outline,
          controller: _emailController,
          fieldKey: 'booking_email',
          keyboardType: TextInputType.emailAddress,
          requiredField: true,
          errorText: _fieldErrors['customer_email'],
          onChanged: (_) => _clearFieldError('customer_email'),
        ),
        const SizedBox(height: 16),
        _buildInputField(
          label: 'Kota Domisili',
          hint: 'Contoh: Bandung',
          icon: Icons.location_city_outlined,
          controller: _cityController,
          fieldKey: 'booking_city',
          requiredField: true,
          errorText: _fieldErrors['customer_city'],
          onChanged: (_) => _clearFieldError('customer_city'),
        ),
        const SizedBox(height: 28),
        ElevatedButton(
          onPressed: _onStep1Next,
          style: ElevatedButton.styleFrom(
            backgroundColor: _gold,
            foregroundColor: _ink,
            elevation: 0,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(100),
            ),
          ),
          child: const Text(
            'Lanjut ke Detail Pesanan',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  Widget _buildBirthDateField() {
    final error = _fieldErrors['birth_date'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Tanggal Lahir',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: _ink,
          ),
        ),
        const SizedBox(height: 8),
        InkWell(
          key: const ValueKey('booking_birth_date'),
          onTap: () async {
            final now = DateTime.now();
            final yesterday = now.subtract(const Duration(days: 1));
            final picked = await showDatePicker(
              context: context,
              initialDate: _birthDate ?? DateTime(1995, 1, 1),
              firstDate: DateTime(1920),
              lastDate: yesterday,
              builder: (context, child) {
                return Theme(
                  data: ThemeData.light().copyWith(
                    colorScheme: const ColorScheme.light(
                      primary: _gold,
                      onPrimary: _ink,
                      surface: Colors.white,
                      onSurface: _ink,
                    ),
                  ),
                  child: child!,
                );
              },
            );
            if (picked != null && mounted) {
              setState(() {
                _birthDate = picked;
                _fieldErrors = Map<String, String>.from(_fieldErrors)
                  ..remove('birth_date');
              });
            }
          },
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: error != null ? _danger : _fieldBorder),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 20,
                  color: _muted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _birthDate != null
                        ? _formatDateDisplay(_birthDate)
                        : 'DD/MM/YYYY',
                    style: TextStyle(
                      fontSize: 14,
                      color: _birthDate != null
                          ? _ink
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down, color: _muted),
              ],
            ),
          ),
        ),
        if (error != null) ...[
          const SizedBox(height: 6),
          Text(
            error,
            style: const TextStyle(
              fontSize: 11.5,
              color: _danger,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildInputField({
    required String label,
    required String hint,
    required IconData icon,
    required TextEditingController controller,
    required String fieldKey,
    TextInputType keyboardType = TextInputType.text,
    bool requiredField = false,
    String? errorText,
    ValueChanged<String>? onChanged,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: _ink,
                ),
              ),
              if (requiredField)
                const TextSpan(
                  text: ' *',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: _danger,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          key: ValueKey(fieldKey),
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          style: const TextStyle(fontSize: 14, color: _ink),
          onChanged: onChanged,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
            prefixIcon: Icon(icon, color: _muted, size: 20),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(
                color: errorText != null ? _danger : _fieldBorder,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(
                color: Color(0xFFE8B972),
                width: 1.5,
              ),
            ),
          ),
        ),
        if (errorText != null) ...[
          const SizedBox(height: 6),
          Text(
            errorText,
            style: const TextStyle(
              fontSize: 11.5,
              color: _danger,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }

  // ---- Step 2: Detail Pesanan ----

  Widget _buildFieldError(String field) {
    final message = _fieldErrors[field];
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        message,
        style: const TextStyle(
          fontSize: 11.5,
          color: _danger,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildStep2DetailPesanan() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      children: [
        _buildPackageCard(),
        if (_fieldErrors.containsKey('package_category_id'))
          _buildFieldError('package_category_id'),
        if (_fieldErrors.containsKey('package_id'))
          _buildFieldError('package_id'),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Jadwal Keberangkatan',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: _ink,
              ),
            ),
            InkWell(
              key: const ValueKey('booking_calendar'),
              onTap: _showDepartureCalendarSheet,
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: Text(
                  'Lihat Kalender',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: _goldText,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _buildStep2ScheduleOptions(),
        if (_fieldErrors.containsKey('departure_group_id'))
          _buildFieldError('departure_group_id'),
        if (_fieldErrors.containsKey('preferred_date'))
          _buildFieldError('preferred_date'),
        const SizedBox(height: 20),
        if (_roomOptions.isNotEmpty) ...[
          const Text(
            'Tipe Kamar',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: _ink,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: _roomOptions.map((opt) {
              final optName = opt['name'] as String;
              final optKey = '${opt['key']}'.toLowerCase();
              final isSelected =
                  _selectedRoom == optName || _selectedRoom == opt['key'];
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: InkWell(
                    key: ValueKey('booking_room_$optKey'),
                    onTap: () {
                      setState(() {
                        _selectedRoom = optName;
                        _roomPrice = (opt['price'] as num).toDouble();
                        _fieldErrors = Map<String, String>.from(_fieldErrors)
                          ..remove('room_type');
                      });
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected ? _selected : Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isSelected ? _gold : _fieldBorder,
                          width: isSelected ? 1.5 : 1.0,
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            opt['label'] as String,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: isSelected
                                  ? _ink
                                  : const Color(0xFF4A4A4A),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            opt['formatted'] as String,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: _goldText,
                            ),
                          ),
                          if ((opt['capacity'] as String).isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              opt['capacity'] as String,
                              style: const TextStyle(
                                fontSize: 10,
                                color: _muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          if (_fieldErrors.containsKey('room_type'))
            _buildFieldError('room_type'),
          const SizedBox(height: 20),
        ] else ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Harga Paket',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: _ink,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Sesuai program paket',
                      style: TextStyle(fontSize: 11, color: _muted),
                    ),
                  ],
                ),
                Text(
                  widget.package.startingPrice != null
                      ? widget.package.formattedPrice
                      : 'Hubungi Kami',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: _goldText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        const Text(
          'Jumlah Jemaah',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: _ink,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _border),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Dewasa',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: _ink,
                        ),
                      ),
                      Text(
                        'Usia 12 tahun ke atas',
                        style: TextStyle(fontSize: 11, color: _muted),
                      ),
                    ],
                  ),
                  _buildCounter(
                    value: _adultCount,
                    minValue: 1,
                    keyPrefix: 'adult',
                    onChanged: (val) => setState(() => _adultCount = val),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(color: Color(0xFFF1F5F9), height: 1),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Anak',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: _ink,
                        ),
                      ),
                      Text(
                        'Usia 2 – 11 tahun',
                        style: TextStyle(fontSize: 11, color: _muted),
                      ),
                    ],
                  ),
                  _buildCounter(
                    value: _childCount,
                    minValue: 0,
                    keyPrefix: 'child',
                    onChanged: (val) => setState(() => _childCount = val),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_fieldErrors.containsKey('participants'))
          _buildFieldError('participants'),
        const SizedBox(height: 20),
        const Text(
          'Rincian Harga',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: _ink,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _border),
          ),
          child: _buildPriceDetails(),
        ),
        const SizedBox(height: 28),
        ElevatedButton(
          onPressed: _onStep2Next,
          style: ElevatedButton.styleFrom(
            backgroundColor: _gold,
            foregroundColor: _ink,
            elevation: 0,
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(100),
            ),
          ),
          child: const Text(
            'Lanjut ke Konfirmasi Pesanan',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  Widget _buildPackageCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child:
                widget.package.image != null && widget.package.image!.isNotEmpty
                ? Image.network(
                    widget.package.image!,
                    width: 60,
                    height: 60,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      width: 60,
                      height: 60,
                      color: const Color(0xFFEFE8DE),
                      child: const Icon(Icons.image, color: Colors.grey),
                    ),
                  )
                : Image.asset(
                    'assets/images/mecca.jpg',
                    width: 60,
                    height: 60,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Container(
                      width: 60,
                      height: 60,
                      color: const Color(0xFFEFE8DE),
                      child: const Icon(Icons.image, color: Colors.grey),
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.package.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: _ink,
                  ),
                ),
                if (widget.package.duration != null ||
                    widget.package.airline != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (widget.package.duration != null &&
                          widget.package.duration!.isNotEmpty)
                        widget.package.duration!,
                      if (widget.package.airline != null &&
                          widget.package.airline!.isNotEmpty)
                        widget.package.airline!,
                    ].join(' · '),
                    style: const TextStyle(fontSize: 12, color: _muted),
                  ),
                ],
              ],
            ),
          ),
          TextButton(
            key: const ValueKey('booking_change_package'),
            onPressed: _confirmChangePackage,
            child: const Text(
              'Ubah',
              style: TextStyle(
                color: _goldText,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _confirmChangePackage() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(
          'Ubah Paket?',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        content: const Text(
          'Kembali ke detail paket untuk memilih paket lain? Isian checkout saat ini akan hilang.',
          style: TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              Navigator.of(context).pop();
            },
            child: const Text(
              'Ya, Kembali',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPriceDetails() {
    if (!_hasPrice) {
      return const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Harga paket belum ditetapkan.',
            style: TextStyle(fontSize: 13, color: _muted),
          ),
          SizedBox(height: 4),
          Text(
            'Tagihan akan dikonfirmasi admin setelah pesanan tercatat.',
            style: TextStyle(fontSize: 12, color: _muted),
          ),
        ],
      );
    }
    final roomLabel = _selectedRoom != null ? '$_selectedRoom ' : '';
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Paket $roomLabel× $_totalParticipants jemaah',
                style: const TextStyle(fontSize: 13, color: Color(0xFF555B60)),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Rp ${_formatRupiah(_totalPrice)}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _ink,
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Rp ${_formatRupiah(_pricePerPerson)} / orang × $_totalParticipants',
              style: const TextStyle(fontSize: 11, color: _muted),
            ),
          ),
        ),
        const Divider(color: Color(0xFFF1F5F9), height: 1),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Total Pembayaran',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: _ink,
              ),
            ),
            Text(
              'Rp ${_formatRupiah(_totalPrice)}',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w900,
                color: _ink,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStep2ScheduleOptions() {
    final groups = widget.package.departureGroups;
    if (groups.isNotEmpty) {
      final visibleGroups = groups.take(3).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: visibleGroups.map((grp) {
              final isSelected = _selectedGroup?.id == grp.id;
              final isFull = grp.isFull;
              final dateStr = grp.departureDate != null
                  ? '${grp.departureDate!.day} ${_monthName(grp.departureDate!.month)} ${grp.departureDate!.year}'
                  : grp.name;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: InkWell(
                    key: ValueKey('booking_group_${grp.id}'),
                    onTap: isFull
                        ? null
                        : () {
                            setState(() {
                              _selectedGroup = grp;
                              _fieldErrors =
                                  Map<String, String>.from(_fieldErrors)
                                    ..remove('departure_group_id')
                                    ..remove('participants');
                            });
                          },
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 12,
                        horizontal: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isFull
                            ? const Color(0xFFF1F1F1)
                            : (isSelected ? _selected : Colors.white),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isFull
                              ? const Color(0xFFE0E0E0)
                              : (isSelected ? _gold : _fieldBorder),
                          width: isSelected ? 1.5 : 1.0,
                        ),
                      ),
                      child: Column(
                        children: [
                          Text(
                            dateStr,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isFull ? const Color(0xFFA0A6AC) : _ink,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isFull
                                ? 'Penuh'
                                : (grp.remainingQuota != null
                                      ? 'Sisa ${grp.remainingQuota} kursi'
                                      : 'Tersedia'),
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isFull
                                  ? const Color(0xFFEF4444)
                                  : const Color(0xFF10B981),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          if (_selectedGroup != null &&
              (_selectedGroup!.airlines.isNotEmpty ||
                  _selectedGroup!.hotels.isNotEmpty)) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_selectedGroup!.airlines.isNotEmpty) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              const Icon(
                                Icons.flight_takeoff_rounded,
                                size: 16,
                                color: Color(0xFF1E40AF),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _selectedGroup!.airlines.join(', '),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: _ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _selectedGroup!.airlinesConfirmed
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            _selectedGroup!.airlinesConfirmed
                                ? 'Sudah pasti'
                                : 'Rencana (atau setaraf)',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: _selectedGroup!.airlinesConfirmed
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFFB45309),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_selectedGroup!.hotels.isNotEmpty)
                      const Divider(height: 14),
                  ],
                  if (_selectedGroup!.hotels.isNotEmpty) ...[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              const Icon(
                                Icons.apartment_rounded,
                                size: 16,
                                color: _goldText,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _selectedGroup!.hotels
                                      .map((h) => h.text)
                                      .join(' · '),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: _ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: _selectedGroup!.hotelsConfirmed
                                ? const Color(0xFFDCFCE7)
                                : const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            _selectedGroup!.hotelsConfirmed
                                ? 'Sudah pasti'
                                : 'Rencana (atau setaraf)',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: _selectedGroup!.hotelsConfirmed
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFFB45309),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    }

    // Tanpa grup: pilihan tanggal fleksibel, tanpa tanggal karangan.
    return InkWell(
      key: const ValueKey('booking_preferred_date'),
      onTap: () async {
        final now = DateTime.now();
        final picked = await showDatePicker(
          context: context,
          initialDate: _preferredDate ?? now.add(const Duration(days: 30)),
          firstDate: now.add(const Duration(days: 1)),
          lastDate: now.add(const Duration(days: 365 * 2)),
        );
        if (picked != null && mounted) {
          setState(() {
            _preferredDate = picked;
            _fieldErrors = Map<String, String>.from(_fieldErrors)
              ..remove('preferred_date');
          });
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _fieldBorder),
        ),
        child: Row(
          children: [
            const Icon(Icons.calendar_today_outlined, size: 20, color: _muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Rencana tanggal (dikonfirmasi admin)',
                    style: TextStyle(fontSize: 11, color: _muted),
                  ),
                  Text(
                    _preferredDate != null
                        ? _formatDateDisplay(_preferredDate)
                        : 'Pilih Tanggal',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: _ink,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.keyboard_arrow_down, color: _muted),
          ],
        ),
      ),
    );
  }

  Future<void> _showDepartureCalendarSheet() async {
    final groups = widget.package.departureGroups;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Kalender Keberangkatan',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 12),
                if (groups.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Belum ada jadwal rombongan. Pilih tanggal rencana di formulir.',
                      style: TextStyle(fontSize: 12, color: _muted),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(sheetContext).size.height * 0.5,
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: groups.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final grp = groups[index];
                        final selected = _selectedGroup?.id == grp.id;
                        final full = grp.isFull;
                        final dateLabel = grp.departureDate != null
                            ? '${grp.departureDate!.day} ${_monthName(grp.departureDate!.month)} ${grp.departureDate!.year}'
                            : grp.name;
                        return ListTile(
                          key: ValueKey('calendar_group_${grp.id}'),
                          enabled: !full,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(
                              color: selected ? _gold : _fieldBorder,
                            ),
                          ),
                          tileColor: selected ? _selected : Colors.white,
                          title: Text(
                            grp.name.isNotEmpty ? grp.name : dateLabel,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          subtitle: Text(
                            '$dateLabel · ${full ? 'Penuh' : (grp.remainingQuota != null ? 'Sisa ${grp.remainingQuota} kursi' : 'Tersedia')}',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          trailing: full
                              ? const Text(
                                  'Penuh',
                                  style: TextStyle(
                                    color: Color(0xFFD92D20),
                                    fontWeight: FontWeight.w700,
                                    fontSize: 11.5,
                                  ),
                                )
                              : (selected
                                    ? const Icon(
                                        Icons.check_circle,
                                        color: _goldText,
                                      )
                                    : null),
                          onTap: full
                              ? null
                              : () {
                                  setState(() {
                                    _selectedGroup = grp;
                                    _fieldErrors =
                                        Map<String, String>.from(_fieldErrors)
                                          ..remove('departure_group_id')
                                          ..remove('participants')
                                          ..remove('preferred_date');
                                  });
                                  Navigator.of(sheetContext).pop();
                                },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCounter({
    required int value,
    required int minValue,
    required String keyPrefix,
    required ValueChanged<int> onChanged,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          key: ValueKey('${keyPrefix}_minus'),
          onTap: value > minValue ? () => onChanged(value - 1) : null,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: value > minValue ? _gold : const Color(0xFFF1F5F9),
            ),
            child: Icon(
              Icons.remove,
              size: 16,
              color: value > minValue ? _ink : const Color(0xFF94A3B8),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Text(
            '$value',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: _ink,
            ),
          ),
        ),
        GestureDetector(
          key: ValueKey('${keyPrefix}_plus'),
          onTap: () => onChanged(value + 1),
          child: Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: _gold,
            ),
            child: const Icon(Icons.add, size: 16, color: _ink),
          ),
        ),
      ],
    );
  }

  // ---- Step 3: Konfirmasi ----

  Widget _buildStep3Konfirmasi() {
    final group = _selectedGroup;
    final scheduleParts = <String>[];
    if (group != null) {
      final groupDate = _dateLabel(group.departureDate);
      if (groupDate != null) scheduleParts.add(groupDate);
      if (group.name.isNotEmpty) scheduleParts.add(group.name);
    }
    final scheduleValue = group != null
        ? (scheduleParts.isEmpty ? 'Belum dipilih' : scheduleParts.join(' · '))
        : (_preferredDate != null
              ? _formatDateDisplay(_preferredDate)
              : 'Belum dipilih');
    final jemaahValue =
        '$_adultCount dewasa${_childCount > 0 ? ', $_childCount anak' : ''}';
    final costValue = _hasPrice
        ? 'Rp ${_formatRupiah(_totalPrice)}'
        : 'Dikonfirmasi admin';

    final packageError =
        _fieldErrors['package_category_id'] ?? _fieldErrors['package_id'];
    final scheduleError =
        _fieldErrors['departure_group_id'] ?? _fieldErrors['preferred_date'];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        const Text(
          'Ringkasan Pemesanan',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: _ink,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Pembayaran dilakukan pada langkah berikutnya setelah pesanan tercatat di server.',
          style: TextStyle(fontSize: 12, height: 1.45, color: _muted),
        ),
        const SizedBox(height: 14),
        _buildSummaryCard(
          title: 'Data Pemesan',
          editKey: const ValueKey('edit_pemesan'),
          onEdit: () => _goToStep(1),
          rows: [
            _buildSummaryRow(
              'Nama',
              _nameController.text.trim().isEmpty
                  ? 'Belum diisi'
                  : _nameController.text.trim(),
            ),
            _buildSummaryRow(
              'NIK',
              _maskIdentity(_nikController.text),
              errorText: _fieldErrors['nik'],
            ),
            _buildSummaryRow(
              'Tanggal Lahir',
              _birthDate != null
                  ? _formatDateDisplay(_birthDate)
                  : 'Belum diisi',
              errorText: _fieldErrors['birth_date'],
            ),
            _buildSummaryRow(
              'Paspor',
              _maskIdentity(_passportController.text),
              errorText: _fieldErrors['passport_number'],
            ),
            _buildSummaryRow(
              'WhatsApp',
              _normalizeWhatsapp(_whatsappController.text.trim()).isEmpty
                  ? 'Belum diisi'
                  : _normalizeWhatsapp(_whatsappController.text.trim()),
              errorText: _fieldErrors['customer_whatsapp'],
            ),
            _buildSummaryRow(
              'Email',
              _emailController.text.trim().isEmpty
                  ? 'Belum diisi'
                  : _emailController.text.trim(),
              errorText: _fieldErrors['customer_email'],
            ),
            _buildSummaryRow(
              'Kota Domisili',
              _cityController.text.trim().isEmpty
                  ? 'Belum diisi'
                  : _cityController.text.trim(),
              errorText: _fieldErrors['customer_city'],
            ),
            if (_fieldErrors.containsKey('customer_name'))
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _fieldErrors['customer_name']!,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: _danger,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _buildSummaryCard(
          title: 'Detail Paket & Jadwal',
          editKey: const ValueKey('edit_pesanan'),
          onEdit: () => _goToStep(2),
          rows: [
            _buildSummaryRow(
              'Paket',
              widget.package.name,
              errorText: packageError,
            ),
            _buildSummaryRow('Jadwal', scheduleValue, errorText: scheduleError),
            _buildSummaryRow(
              'Tipe Kamar',
              _selectedRoom ?? 'Belum dipilih',
              errorText: _fieldErrors['room_type'],
            ),
            _buildSummaryRow(
              'Jemaah',
              jemaahValue,
              errorText: _fieldErrors['participants'],
            ),
            _buildSummaryRow('Total', costValue),
          ],
        ),
        const SizedBox(height: 12),
        _buildPaymentPreferenceCard(),
        if (_fieldErrors.containsKey('payment_type'))
          _buildFieldError('payment_type'),
        const SizedBox(height: 12),
        _buildTermsCard(),
        if (_fieldErrors.containsKey('contact_preference'))
          _buildFieldError('contact_preference'),
        const SizedBox(height: 20),
        if (_uncertainSubmit)
          _buildReconcileCard()
        else
          ElevatedButton(
            key: const ValueKey('confirm_booking_button'),
            onPressed: _isSubmitting ? null : _submitBooking,
            style: ElevatedButton.styleFrom(
              backgroundColor: _gold,
              foregroundColor: _ink,
              disabledBackgroundColor: _gold.withValues(alpha: 0.6),
              elevation: 0,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(100),
              ),
            ),
            child: _isSubmitting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: _ink,
                    ),
                  )
                : const Text(
                    'Konfirmasi & Lanjut ke Pembayaran',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
          ),
      ],
    );
  }

  Widget _buildSummaryCard({
    required String title,
    required Key editKey,
    required VoidCallback onEdit,
    required List<Widget> rows,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
              ),
              InkWell(
                key: editKey,
                onTap: onEdit,
                borderRadius: BorderRadius.circular(8),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text(
                    'Ubah',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _goldText,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ...rows,
        ],
      ),
    );
  }

  Widget _buildSummaryRow(String label, String value, {String? errorText}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 104,
                child: Text(
                  label,
                  style: const TextStyle(fontSize: 12, color: _muted),
                ),
              ),
              Expanded(
                child: Text(
                  value,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _ink,
                  ),
                ),
              ),
            ],
          ),
          if (errorText != null && errorText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 104),
              child: Text(
                errorText,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: _danger,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPaymentPreferenceCard() {
    final amountLabel = _hasPrice
        ? 'Rp ${_formatRupiah(_isDpEffective ? _dpPreview : _totalPrice)}'
        : 'Tagihan dikonfirmasi admin';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Pilihan Pembayaran',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Pilihan ini disimpan sebagai preferensi pesanan. Pembayaran belum dilakukan pada langkah ini.',
            style: TextStyle(fontSize: 11.5, height: 1.4, color: _muted),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _gold,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    amountLabel,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: _ink,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _isDpEffective ? 'Perkiraan DP' : 'Bayar Lunas',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF4A3B22),
                  ),
                ),
                const SizedBox(height: 10),
                if (_paymentInfoLoading)
                  const Row(
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _ink,
                        ),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Memuat pilihan DP dari server...',
                          style: TextStyle(fontSize: 11.5, color: _ink),
                        ),
                      ),
                    ],
                  )
                else if (_paymentInfoError != null)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Pilihan DP tidak dapat dimuat: $_paymentInfoError',
                          style: const TextStyle(fontSize: 11.5, color: _ink),
                        ),
                      ),
                      TextButton(
                        onPressed: _retryPaymentInfo,
                        child: const Text(
                          'Coba Lagi',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                      ),
                    ],
                  )
                else if (_dpAvailable)
                  Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5DFBC),
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            key: const ValueKey('payment_dp'),
                            onTap: () {
                              setState(() {
                                _isDpSelected = true;
                                _fieldErrors = Map<String, String>.from(
                                  _fieldErrors,
                                )..remove('payment_type');
                              });
                            },
                            behavior: HitTestBehavior.opaque,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 9,
                                horizontal: 6,
                              ),
                              decoration: BoxDecoration(
                                color: _isDpEffective
                                    ? Colors.white
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(100),
                              ),
                              alignment: Alignment.center,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  'Bayar DP · Rp ${_formatRupiah(_dpPreview)}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: _isDpEffective
                                        ? _ink
                                        : const Color(0xFF4A3B22),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: GestureDetector(
                            key: const ValueKey('payment_full'),
                            onTap: () {
                              setState(() {
                                _isDpSelected = false;
                                _fieldErrors = Map<String, String>.from(
                                  _fieldErrors,
                                )..remove('payment_type');
                              });
                            },
                            behavior: HitTestBehavior.opaque,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 9,
                                horizontal: 6,
                              ),
                              decoration: BoxDecoration(
                                color: !_isDpEffective
                                    ? Colors.white
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(100),
                              ),
                              alignment: Alignment.center,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  'Bayar Lunas',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: !_isDpEffective
                                        ? _ink
                                        : const Color(0xFF4A3B22),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  const Text(
                    'Pembayaran DP belum tersedia dari pengaturan admin. Pesanan dikirim sebagai bayar lunas.',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.4,
                      color: Color(0xFF4A3B22),
                    ),
                  ),
                if (_isDpEffective && _hasPrice) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Sekarang Rp ${_formatRupiah(_dpPreview)} · total paket Rp ${_formatRupiah(_totalPrice)} · sisa yang diperkirakan Rp ${_formatRupiah(_totalPrice - _dpPreview)}',
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: Color(0xFF4A3B22),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTermsCard() {
    final error = _fieldErrors['terms_accepted'];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: error != null ? _danger : _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                key: const ValueKey('terms_checkbox'),
                onTap: () {
                  setState(() {
                    _termsAccepted = !_termsAccepted;
                    _fieldErrors = Map<String, String>.from(_fieldErrors)
                      ..remove('terms_accepted');
                  });
                },
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    _termsAccepted
                        ? Icons.check_box
                        : Icons.check_box_outline_blank,
                    size: 22,
                    color: _termsAccepted ? _goldText : _muted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      'Saya menyetujui ',
                      style: TextStyle(fontSize: 12, color: _ink),
                    ),
                    GestureDetector(
                      key: const ValueKey('terms_link'),
                      onTap: _showTermsDialog,
                      child: const Text(
                        'Syarat & Ketentuan',
                        style: TextStyle(
                          fontSize: 12,
                          color: _goldText,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                    const Text(
                      ' dan Kebijakan Privasi.',
                      style: TextStyle(fontSize: 12, color: _ink),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 30),
              child: Text(
                error,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: _danger,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _showTermsDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Syarat dan Ketentuan',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        content: const SingleChildScrollView(
          child: Text(
            '1. Ketentuan Pendaftaran\nCalon jemaah wajib mengisi data diri dengan benar sesuai identitas paspor/KTP.\n\n2. Pembayaran & Pembatalan\nPembayaran dilakukan pada langkah berikutnya melalui metode resmi yang tersedia di server. Pembatalan mengikuti ketentuan paket serta kebijakan maskapai dan hotel.\n\n3. Kebijakan Privasi\nData identitas hanya digunakan untuk pengurusan visa, reservasi tiket, dan administrasi resmi ibadah.',
            style: TextStyle(fontSize: 12.5, height: 1.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  Widget _buildReconcileCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE8B972)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.sync_problem_outlined, size: 20, color: _goldText),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Status pesanan belum pasti. Kami tidak mengirim ulang pesanan secara otomatis agar tidak terjadi pesanan ganda.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: _ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_reconciling)
            const Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Memeriksa pesanan Anda di server...',
                    style: TextStyle(fontSize: 12, color: _muted),
                  ),
                ),
              ],
            )
          else ...[
            if (_reconcileError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _reconcileError!,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: _danger,
                  ),
                ),
              )
            else if (_reconcileCandidates.isEmpty && _reconcileDone)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Kami belum menemukan pesanan yang cocok di akun Anda. Periksa Tiket Saya sebelum mencoba lagi.',
                  style: TextStyle(fontSize: 12, height: 1.4, color: _ink),
                ),
              )
            else if (_reconcileCandidates.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _reconcileCandidates.length == 1
                      ? 'Kami menemukan satu pesanan yang cocok:'
                      : 'Pilih pesanan yang Anda buat:',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _ink,
                  ),
                ),
              ),
              ..._reconcileCandidates.map((row) {
                final id = (row['id'] as num?)?.toInt();
                final code = row['booking_code']?.toString() ?? '';
                final pkg = row['package_name']?.toString() ?? '';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      key: ValueKey('reconcile_${id ?? code}'),
                      onPressed: id == null ? null : () => _adoptCandidate(row),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _ink,
                        side: const BorderSide(color: _gold),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        '${code.isNotEmpty ? code : '#$id'}${pkg.isNotEmpty ? ' · $pkg' : ''}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton(
                  key: const ValueKey('reconcile_retry'),
                  onPressed: _reconciling ? null : _reconcileWithServer,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _ink,
                    side: const BorderSide(color: _gold),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(100),
                    ),
                  ),
                  child: const Text(
                    'Periksa Ulang',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  key: const ValueKey('reconcile_open_tickets'),
                  onPressed: _leaveToTickets,
                  child: const Text(
                    'Buka Tiket Saya',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _goldText,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ---- Step 4: Pembayaran ----

  Widget _buildStep4Pembayaran() {
    final detail = _bookingDetail;
    final code = _bookingCode ?? '';

    if (detail == null) {
      if (_loadingBookingDetail) {
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: _gold),
              SizedBox(height: 12),
              Text(
                'Memuat detail pesanan...',
                style: TextStyle(fontSize: 12.5, color: _muted),
              ),
            ],
          ),
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          _buildBookingCodeChip(code),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFF8B4B4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _bookingDetailError ?? 'Detail pesanan belum dapat dimuat.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: _danger,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Pesanan sudah tercatat di server. Memuat ulang detail tidak akan membuat pesanan baru.',
                  style: TextStyle(fontSize: 11.5, height: 1.4, color: _muted),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const ValueKey('retry_booking_detail'),
                  onPressed: _loadBookingDetail,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _ink,
                    side: const BorderSide(color: _gold),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(100),
                    ),
                  ),
                  child: const Text(
                    'Coba Lagi',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final billing =
        (detail['billing'] as Map?)?.cast<String, dynamic>() ??
        const <String, dynamic>{};
    final paymentStatus =
        (billing['payment_status'] ?? detail['payment_status'] ?? '')
            .toString();
    final paymentStatusLabel =
        (billing['payment_status_label'] ?? detail['status_label'] ?? '')
            .toString();
    final totalPrice = (billing['total_price'] as num?)?.toDouble();
    final remaining = (billing['remaining_amount'] as num?)?.toDouble();
    final paidAmount = (billing['paid_amount'] as num?)?.toDouble() ?? 0.0;
    final openOnline = (billing['open_online_payment'] as Map?)
        ?.cast<String, dynamic>();
    final preference =
        (detail['payment_type'] ?? (_isDpEffective ? 'dp' : 'full')).toString();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
      children: [
        Center(child: _buildBookingCodeChip(code)),
        const SizedBox(height: 12),
        Center(
          child: _buildPaymentStatusIndicator(
            paymentStatus: paymentStatus,
            paymentStatusLabel: paymentStatusLabel,
            openOnline: openOnline,
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Tagihan Anda',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: _ink,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: _gold,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: double.infinity,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    remaining != null
                        ? 'Rp ${_formatRupiah(remaining)}'
                        : (totalPrice != null
                              ? 'Rp ${_formatRupiah(totalPrice)}'
                              : 'Tagihan belum ditetapkan'),
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                      color: _ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              if (remaining != null && totalPrice != null && paidAmount > 0)
                Text(
                  'Sisa dari total Rp ${_formatRupiah(totalPrice)} · sudah dibayar Rp ${_formatRupiah(paidAmount)}',
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: Color(0xFF4A3B22),
                  ),
                )
              else if (totalPrice == null)
                const Text(
                  'Nominal dikonfirmasi admin setelah pesanan tercatat.',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: Color(0xFF4A3B22),
                  ),
                )
              else
                const Text(
                  'Nominal tagihan dihitung oleh server dari paket dan jumlah peserta.',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: Color(0xFF4A3B22),
                  ),
                ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(100),
                ),
                child: Text(
                  preference == 'dp'
                      ? 'Preferensi: Bayar DP'
                      : 'Preferensi: Bayar Lunas',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Metode Pembayaran',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: _ink,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFBF8F3),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.payments_outlined,
                  size: 22,
                  color: _goldText,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pilih metode di layar pembayaran',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Tekan "Bayar Sekarang" untuk memilih Virtual Account, QRIS, kartu, atau transfer manual yang tersedia di server. Status dan nominal mengikuti data server.',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.45,
                        color: _muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                key: const ValueKey('leave_payment_button'),
                onPressed: _confirmLeavePayment,
                style: OutlinedButton.styleFrom(
                  foregroundColor: _ink,
                  side: const BorderSide(color: _gold),
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Batalkan',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton(
                key: const ValueKey('pay_now_button'),
                onPressed: _paymentDialogOpen ? null : _openPaymentDialog,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: _ink,
                  elevation: 0,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Bayar Sekarang',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBookingCodeChip(String code) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: _border),
      ),
      child: Text(
        code.isNotEmpty ? 'Kode Pesanan: $code' : 'Kode pesanan belum tersedia',
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: _ink,
        ),
      ),
    );
  }

  Widget _buildPaymentStatusIndicator({
    required String paymentStatus,
    required String paymentStatusLabel,
    required Map<String, dynamic>? openOnline,
  }) {
    final now = DateTime.now();
    DateTime? expiresAt;
    DateTime? createdAt;
    if (openOnline != null) {
      expiresAt = DateTime.tryParse('${openOnline['expires_at'] ?? ''}');
      createdAt = DateTime.tryParse('${openOnline['created_at'] ?? ''}');
    }
    final isPaid = paymentStatus == 'paid';
    final waitingVerification = paymentStatus == 'waiting_verification';
    final isPartiallyPaid = paymentStatus == 'partially_paid';
    final hasTimer =
        openOnline != null &&
        expiresAt != null &&
        expiresAt.isAfter(now) &&
        !isPaid &&
        !waitingVerification;

    String label;
    String big;
    String caption;
    IconData? icon;
    double? progress;

    if (hasTimer) {
      label = 'Sisa Waktu';
      big = _formatRemaining(expiresAt.difference(now));
      caption = 'Bayar sebelum ${_formatDeadline(expiresAt)}';
      if (createdAt != null && expiresAt.isAfter(createdAt)) {
        final totalSeconds = expiresAt.difference(createdAt).inSeconds;
        final remainSeconds = expiresAt.difference(now).inSeconds;
        if (totalSeconds > 0) {
          progress = (remainSeconds / totalSeconds).clamp(0.0, 1.0);
        }
      }
    } else if (isPaid) {
      label = 'Pembayaran';
      big = 'Lunas';
      caption = paymentStatusLabel.isNotEmpty
          ? paymentStatusLabel
          : 'Pembayaran terverifikasi';
      icon = Icons.check_circle_outline;
    } else if (waitingVerification) {
      label = 'Status';
      big = 'Menunggu';
      caption = 'Verifikasi pembayaran';
      icon = Icons.hourglass_top_rounded;
    } else if (isPartiallyPaid) {
      label = 'Pembayaran';
      big = 'Sebagian';
      caption = paymentStatusLabel.isNotEmpty
          ? paymentStatusLabel
          : 'Sudah ada pembayaran terverifikasi';
      icon = Icons.account_balance_wallet_outlined;
    } else if (openOnline != null &&
        expiresAt != null &&
        !expiresAt.isAfter(now)) {
      label = 'Status';
      big = 'Cek Status';
      caption = 'Batas waktu transaksi berakhir';
      icon = Icons.schedule_rounded;
    } else {
      label = 'Status';
      big = 'Pilih Metode';
      caption = paymentStatusLabel.isNotEmpty
          ? paymentStatusLabel
          : 'Belum ada transaksi aktif';
      icon = Icons.payments_outlined;
    }

    return SizedBox(
      width: 164,
      height: 164,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 150,
            height: 150,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(color: const Color(0xFFF1E3C8), width: 6),
            ),
          ),
          if (hasTimer)
            SizedBox(
              width: 150,
              height: 150,
              child: CircularProgressIndicator(
                value: progress,
                strokeWidth: 6,
                backgroundColor: Colors.transparent,
                valueColor: const AlwaysStoppedAnimation<Color>(_gold),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null)
                  Icon(icon, size: 26, color: _goldText)
                else
                  Text(
                    label,
                    style: const TextStyle(fontSize: 11, color: _muted),
                  ),
                const SizedBox(height: 4),
                SizedBox(
                  width: 120,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      big,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: _ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                SizedBox(
                  width: 118,
                  child: Text(
                    caption,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 9.5, color: _muted),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- Format & helper tampilan ----

  String _formatDateDisplay(DateTime? date) {
    if (date == null) return '';
    final dd = date.day.toString().padLeft(2, '0');
    final mm = date.month.toString().padLeft(2, '0');
    final yyyy = date.year.toString().padLeft(4, '0');
    return '$dd/$mm/$yyyy';
  }

  String? _dateLabel(DateTime? date) {
    if (date == null) return null;
    return '${date.day} ${_monthName(date.month)} ${date.year}';
  }

  String _maskIdentity(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return 'Belum diisi';
    const visibleTail = 4;
    if (trimmed.length <= visibleTail) return '•' * trimmed.length;
    final maskedCount = trimmed.length - visibleTail;
    return '${'•' * maskedCount}${trimmed.substring(maskedCount)}';
  }

  String _formatRemaining(Duration duration) {
    final safe = duration.isNegative ? Duration.zero : duration;
    final days = safe.inDays;
    final hours = safe.inHours % 24;
    final minutes = safe.inMinutes % 60;
    final hh = hours.toString().padLeft(2, '0');
    final mm = minutes.toString().padLeft(2, '0');
    if (days > 0) return '$days hari $hh:$mm';
    return '${safe.inHours.toString().padLeft(2, '0')}:$mm';
  }

  String _formatDeadline(DateTime expiresAt) {
    final local = expiresAt.toLocal();
    final now = DateTime.now();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final sameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    return sameDay ? '$hh.$mm WIB' : '${local.day}/${local.month} $hh.$mm WIB';
  }

  String _formatPriceCompact(double amount) {
    if (amount >= 1000000) {
      final jt = amount / 1000000;
      if (jt == jt.roundToDouble()) {
        return '${jt.toInt()} jt';
      } else {
        return '${jt.toStringAsFixed(1).replaceAll('.', ',')} jt';
      }
    }
    return _formatRupiah(amount);
  }

  String _formatRupiah(double amount) {
    final intVal = amount.toInt();
    final str = intVal.toString();
    final buffer = StringBuffer();
    int count = 0;
    for (int i = str.length - 1; i >= 0; i--) {
      buffer.write(str[i]);
      count++;
      if (count % 3 == 0 && i > 0) {
        buffer.write('.');
      }
    }
    return buffer.toString().split('').reversed.join('');
  }

  String _monthName(int month) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    return (month >= 1 && month <= 12) ? months[month - 1] : '';
  }
}
