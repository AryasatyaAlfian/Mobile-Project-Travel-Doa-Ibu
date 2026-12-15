import 'package:flutter/material.dart';

import '../../models/assistant_models.dart';

/// Warna status semantik asisten. `escalated` memakai amber (perlu tindak
/// lanjut manusia) dan `refused` memakai merah (permintaan ditolak).
Color assistantStatusColor(AssistantStatus status) {
  switch (status) {
    case AssistantStatus.answered:
      return const Color(0xFF15803D);
    case AssistantStatus.unknown:
      return const Color(0xFF1D4ED8);
    case AssistantStatus.outOfScope:
      return const Color(0xFF64748B);
    case AssistantStatus.unavailable:
      return const Color(0xFF64748B);
    case AssistantStatus.escalated:
      return const Color(0xFFB45309);
    case AssistantStatus.refused:
      return const Color(0xFFB3261E);
  }
}

/// Token visual AI Assistant Sprint 4, diambil dari SVG/PNG Figma S1-S7
/// (Lampiran D PRD Sprint 4). Nama token sengaja eksplisit supaya perubahan
/// desain berikutnya tidak perlu menebak warna.
class AssistantTokens {
  AssistantTokens._();

  // Warna
  static const Color bg = Color(0xFFFFF8EC);
  static const Color gold = Color(0xFFECC485);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color ink = Color(0xFF121413);
  static const Color border = Color(0xFFE7E7E7);
  static const Color secondary = Color(0xFFA7A39B);
  static const Color dateText = Color(0xFF6F7170);
  static const Color online = Color(0xFF2E9E50);
  static const Color sparkle = Color(0xFF8A6A3A);
  static const Color checkCircle = Color(0xFFFBEBD0);

  // Geometri internal frame 402 x 874 (panel 370 lebar, 16 margin luar).
  static const double headerHeight = 74;
  static const double headerAvatar = 44;
  static const double bubbleRadius = 18;
  static const double bubbleTail = 6;
  static const double bubbleMaxWidth = 284;
  static const double bubbleHPad = 14;
  static const double bubbleVPad = 12;
  static const double msgAvatar = 26;
  static const double msgAvatarGap = 10;
  static const double inputHeight = 46;
  static const double sendSize = 46;
  static const double chipHeight = 32;
  static const double chipRadius = 16;

  // Teks
  static const double titleSize = 16;
  static const double statusSize = 12;
  static const double bodySize = 13.5;
  static const double chipTextSize = 13.5;
  static const double smallTextSize = 11.5;

  // Copy (reference_spec.json)
  static const String headerTitle = 'Asisten AI Doa Ibu';
  static const String dateSeparator = 'Hari ini';
  static const String suggestionsLabel = 'Pertanyaan yang sering ditanyakan';
  static const String placeholder = 'Tulis pertanyaan Anda...';
  static const String typingLabel = 'Asisten AI sedang mengetik...';
  static const String packageCta = 'Lihat Paket Umrah';

  static const String avatarAsset = 'assets/images/assistant_avatar.jpg';

  /// Gaya teks isi bubble. Line-height 1.4 menghasilkan 19 px pada 13.5,
  /// sama dengan jarak baris terukur di SVG (19 px).
  static const TextStyle bodyStyle = TextStyle(
    fontSize: bodySize,
    height: 1.4,
    color: ink,
  );

  static const TextStyle chipStyle = TextStyle(
    fontSize: chipTextSize,
    height: 1.35,
    color: ink,
  );

  /// Empat sudut bubble: sudut "ekor" (dekat avatar / pengirim) lebih rapat.
  static BorderRadius bubbleCorners({required bool fromUser}) => BorderRadius.only(
        topLeft: Radius.circular(fromUser ? bubbleRadius : bubbleTail),
        topRight: Radius.circular(fromUser ? bubbleTail : bubbleRadius),
        bottomLeft: const Radius.circular(bubbleRadius),
        bottomRight: const Radius.circular(bubbleRadius),
      );
}
