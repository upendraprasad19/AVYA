import 'package:flutter/material.dart';

import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/theme/colors.dart';

/// Marks the place a tap can ask for: it scrolls itself into view, then a soft
/// tint comes up behind it, stays a moment and fades. It changes no layout.
class LandingAnchor extends StatefulWidget {
  const LandingAnchor({super.key, required this.spot, required this.child});

  final String spot;
  final Widget child;

  @override
  State<LandingAnchor> createState() => _LandingAnchorState();
}

/// Up quickly, held, then gone slowly. It ends where it starts: nothing drawn.
final Animatable<double> _strength = TweenSequence<double>([
  TweenSequenceItem(tween: Tween(begin: 0, end: 1), weight: 12),
  TweenSequenceItem(tween: ConstantTween(1), weight: 42),
  TweenSequenceItem(
      tween: Tween<double>(begin: 1, end: 0)
          .chain(CurveTween(curve: Curves.easeOut)),
      weight: 46),
]);

class _LandingAnchorState extends State<LandingAnchor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glow = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2400), value: 1);

  @override
  void initState() {
    super.initState();
    LandingRequest.instance.addListener(_look);
    _look();
  }

  @override
  void dispose() {
    LandingRequest.instance.removeListener(_look);
    _glow.dispose();
    super.dispose();
  }

  void _look() {
    if (!LandingRequest.instance.take(widget.spot, context)) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) async {
        if (!mounted) return;
        // Tinted once the screen has stopped: a mark that moves reads as a
        // drawing fault.
        await Scrollable.ensureVisible(context,
            alignment: 0.15, duration: const Duration(milliseconds: 300));
        if (mounted) await _glow.forward(from: 0);
      })
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
      foregroundPainter: LandingTintPainter(_glow), child: widget.child);
}

/// The tint behind a landed spot, a little wider than the spot itself.
class LandingTintPainter extends CustomPainter {
  LandingTintPainter(this.glow) : super(repaint: glow);

  final Animation<double> glow;

  /// 0 when nothing is drawn.
  double get strength => _strength.transform(glow.value);

  @override
  void paint(Canvas canvas, Size size) {
    if (strength == 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          (Offset.zero & size).inflate(8), const Radius.circular(12)),
      Paint()..color = AppColors.accent.withValues(alpha: 0.16 * strength),
    );
  }

  @override
  bool shouldRepaint(LandingTintPainter old) => old.glow != glow;
}
