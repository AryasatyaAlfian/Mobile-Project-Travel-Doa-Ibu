import 'package:flutter/material.dart';

/// Tinggi pill navigation bar mengambang (Frame 739).
const double kFloatingNavHeight = 57;

/// Jarak pill navigation bar dari tepi bawah layar.
const double kFloatingNavMargin = 17;

/// Jarak aman minimum antara konten dan tepi atas navigation bar.
const double kFloatingNavGutter = 12;

/// Ruang tambahan di ujung daftar yang bisa di-scroll.
///
/// Kartu terakhir harus dapat berhenti dengan subtitle utuh di atas
/// navigation bar; tanpa ruang ini subtitle kartu terakhir terpotong tepi
/// viewport sampai pengguna scroll (defect D-2a).
const double kFloatingNavTailPadding = 28;

/// Total ruang vertikal yang ditempati navigation bar mengambang, termasuk
/// system inset bawah perangkat (gesture bar / navigation bar Android).
double floatingNavClearance(BuildContext context) =>
    kFloatingNavHeight +
    kFloatingNavMargin +
    MediaQuery.viewPaddingOf(context).bottom +
    kFloatingNavGutter;

/// Posisi tepi atas navigation bar di layar.
double floatingNavTop(Size screen, double viewPaddingBottom) =>
    screen.height -
    viewPaddingBottom -
    kFloatingNavMargin -
    kFloatingNavHeight;
