import 'package:flutter/material.dart';

import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/theme/colors.dart';

/// Marks the place a tap can ask for: it scrolls itself into view and shows an
/// outline that fades. It changes no layout.
class LandingAnchor extends StatefulWidget {
  const LandingAnchor({super.key, required this.spot, required this.child});

  final String spot;
  final Widget child;

  @override
  State<LandingAnchor> createState() => _LandingAnchorState();
}

class _LandingAnchorState extends State<LandingAnchor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glow = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1800), value: 1);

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
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        Scrollable.ensureVisible(context,
            alignment: 0.15, duration: const Duration(milliseconds: 300));
        _glow.forward(from: 0);
      })
      ..ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _glow,
        builder: (context, child) => DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: _glow.value == 1
              ? const BoxDecoration()
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    width: 1.5,
                    color: AppColors.accent.withValues(
                        alpha: 1 - Curves.easeInQuad.transform(_glow.value)),
                  ),
                ),
          child: child,
        ),
        child: widget.child,
      );
}
