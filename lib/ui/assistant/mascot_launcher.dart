import 'package:flutter/material.dart';

/// Launcher maskot di beranda jemaah.
///
/// Maskot memakai aset asli `mascot_floating_reference.png` (957 x 808, rasio
/// 1.184) yang dipasang pada ukuran frame 92 x 78 sesuai Lampiran D PRD.
/// Gerak mengambang 4 px vertikal, periode 3.6 s (default PRD 3-5 px / 3-4 s),
/// berhenti saat aplikasi tidak di foreground atau saat reduce-motion aktif.
class MascotLauncher extends StatefulWidget {
  const MascotLauncher({
    super.key,
    required this.onOpen,
    this.size = const Size(92, 78),
    this.semanticLabel = 'Buka Asisten AI',
  });

  final VoidCallback onOpen;
  final Size size;
  final String semanticLabel;

  @override
  State<MascotLauncher> createState() => _MascotLauncherState();
}

class _MascotLauncherState extends State<MascotLauncher>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const Duration _period = Duration(milliseconds: 3600);
  static const double _lift = 4;

  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: _period,
  );

  bool _reduceMotion = false;
  bool _foreground = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = _isForeground();
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    _sync();
  }

  /// Binding widget test tidak punya lifecycle state; tanpa sinyal foreground
  /// eksplisit maskot dibiarkan diam supaya tidak ada ticker abadi di test.
  bool _isForeground() =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _sync() {
    if (!mounted) return;
    final shouldAnimate = _foreground && !_reduceMotion;
    if (shouldAnimate) {
      if (!_float.isAnimating) _float.repeat(reverse: true);
    } else if (_float.isAnimating) {
      _float.stop();
    }
    if (!shouldAnimate && _float.value != 0) _float.value = 0;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = SizedBox.fromSize(
      size: widget.size,
      child: Image.asset(
        'assets/images/mascot_launcher.png',
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        semanticLabel: widget.semanticLabel,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        child: AnimatedBuilder(
          animation: _float,
          builder: (context, child) => Transform.translate(
            offset: Offset(
              0,
              -_lift * Curves.easeInOut.transform(_float.value),
            ),
            child: child,
          ),
          child: image,
        ),
      ),
    );
  }
}
