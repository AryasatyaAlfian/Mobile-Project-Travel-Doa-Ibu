import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../models/admin_tracking_models.dart';

/// Marker cluster grup pada overview admin.
///
/// Seluruh area marker (96×82) bersifat opaque: tap di luar lingkaran angka
/// tetap diteruskan ke [onTap]. Sebelumnya GestureDetector memakai
/// `HitTestBehavior.deferToChild` sehingga tap pada area transparan marker
/// tidak pernah sampai ke handler (F-02).
class AdminGroupClusterMarker extends StatelessWidget {
  const AdminGroupClusterMarker({
    super.key,
    required this.group,
    required this.onTap,
  });

  final AdminDepartureGroupTrack group;
  final VoidCallback onTap;

  static const Color _ink = Color(0xFF1F1F1F);
  static const Color _sosRed = Color(0xFFD32F2F);

  @override
  Widget build(BuildContext context) {
    Color bubbleColor = const Color(0xFF7E57C2);
    bool showExclamation = false;
    String badgeText = '';

    if (group.sosCount > 0) {
      bubbleColor = _sosRed;
      showExclamation = true;
    } else if (group.outOfRadiusCount > 0) {
      bubbleColor = const Color(0xFFE5B869);
      badgeText = '${group.outOfRadiusCount}';
    }

    return Semantics(
      button: true,
      label: 'Grup ${group.code}, ${group.totalJemaah} jemaah',
      child: GestureDetector(
        key: Key('admin-group-marker-${group.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.expand(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: bubbleColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: bubbleColor.withValues(alpha: 0.35),
                          blurRadius: 10,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        '${group.totalJemaah}',
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  if (showExclamation)
                    Positioned(
                      top: -3,
                      right: -3,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: const BoxDecoration(
                          color: _sosRed,
                          shape: BoxShape.circle,
                        ),
                        child: const Center(
                          child: Text(
                            '!',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    )
                  else if (badgeText.isNotEmpty)
                    Positioned(
                      top: -3,
                      right: -3,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: const BoxDecoration(
                          color: Color(0xFFE65100),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Text(
                            badgeText,
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 4)],
                ),
                child: Text(
                  group.code,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Marker satu jemaah di peta admin. Area tap penuh 50×50 dan opaque.
class AdminMemberMarker extends StatelessWidget {
  const AdminMemberMarker({
    super.key,
    required this.member,
    required this.selected,
    required this.onTap,
  });

  final AdminTrackingMember member;
  final bool selected;
  final VoidCallback onTap;

  static const Color _sosRed = Color(0xFFD32F2F);

  @override
  Widget build(BuildContext context) {
    Color badgeColor = Colors.grey.shade400;
    if (member.hasActiveSos) {
      badgeColor = _sosRed;
    } else if (member.isOutOfRadius) {
      badgeColor = const Color(0xFFE65100);
    }

    return Semantics(
      button: true,
      label: 'Anggota ${member.name}',
      child: GestureDetector(
        key: Key('admin-member-marker-${member.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.expand(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: selected ? 34 : 28,
                height: selected ? 34 : 28,
                decoration: BoxDecoration(
                  color: badgeColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: selected ? 2.5 : 1.5),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: badgeColor.withValues(alpha: 0.5),
                            blurRadius: 10,
                            spreadRadius: 2,
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: Text(
                    member.initials,
                    style: TextStyle(
                      fontSize: selected ? 11 : 9.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              if (member.hasActiveSos)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  decoration: BoxDecoration(
                    color: _sosRed,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'SOS',
                    style: TextStyle(
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Marker muthawwif (dekoratif, tanpa aksi tap).
class AdminMuthawwifMarker extends StatelessWidget {
  const AdminMuthawwifMarker({super.key, required this.group});

  final AdminDepartureGroupTrack group;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFF4CAF50),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.shield_rounded, size: 10, color: Colors.white),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  group.muthawwifDisplayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 2),
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: const Color(0xFFE8F5E9),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF4CAF50), width: 2),
          ),
          child: Center(
            child: Text(
              group.muthawwifInitials,
              style: GoogleFonts.poppins(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: const Color(0xFF2E7D32),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
