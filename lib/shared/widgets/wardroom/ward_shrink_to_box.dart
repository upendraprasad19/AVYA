import 'package:flutter/material.dart';

/// Content for a box of fixed size (a week chip, a badge tile). It is laid out
/// at the box's own inner width, so its lines break exactly where they did, and
/// only what is then taller than the box shrinks to it, as one piece (OI-715,
/// diagnose `7b2e5d`).
///
/// For a few short words or a number. A sentence never shrinks: give its box
/// the height it needs. Not inside an IntrinsicHeight or IntrinsicWidth: it
/// asks for its box's width with a LayoutBuilder.
class WardShrinkToBox extends StatelessWidget {
  const WardShrinkToBox({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(width: box.maxWidth, child: child),
      ),
    );
  }
}
