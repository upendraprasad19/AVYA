import 'package:flutter/material.dart';

/// Two parts of one line, one at each end: a label and its number, a title and
/// its action. When they do not fit side by side (a narrow phone with large
/// system text) [end] goes BELOW [start] instead of past the screen's edge
/// (OI-715, diagnose `7b2e5d`).
///
/// A `Row` with a `Spacer` between two texts cannot do that: neither text ever
/// shrinks, and a release build cuts the second one without a word. Use this
/// wherever a line is "left text, right text". Each part gets the whole width
/// when it stands alone, so a long sentence wraps there.
///
/// Needs a bounded width, like the `Spacer` row it replaces.
class WardTwoEnds extends StatelessWidget {
  const WardTwoEnds({
    super.key,
    required this.start,
    required this.end,
    this.gap = 8,
    this.lineGap = 4,
  });

  final Widget start;
  final Widget end;

  /// The least room between the two on one line.
  final double gap;

  /// The room between the two lines when they do not fit on one.
  final double lineGap;

  @override
  Widget build(BuildContext context) {
    // A Wrap and not an OverflowBar: inside an IntrinsicHeight (the workout
    // cards) an OverflowBar measures its texts at their longest word, reports
    // one line where it draws two, and the card comes out too short.
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: gap,
        runSpacing: lineGap,
        children: [start, end],
      ),
    );
  }
}
