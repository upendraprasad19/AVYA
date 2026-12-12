import 'package:flutter/material.dart';

import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

/// The line a chip sheet shows when the chip hides search matches:
/// `N MORE IN OTHER CATEGORIES · SHOW ALL`. One widget for the swap sheet and
/// the add sheet, so the two cannot word it differently. [onShowAll] sets the
/// sheet's chip to All.
class PickerChipHint extends StatelessWidget {
  const PickerChipHint({
    super.key,
    required this.hiddenByChip,
    required this.onShowAll,
    this.horizontalPadding = 22,
  });

  final int hiddenByChip;
  final VoidCallback onShowAll;
  final double horizontalPadding;

  static const hintKey = ValueKey('picker-chip-hint');

  @override
  Widget build(BuildContext context) {
    final base = AppTypography.mono.copyWith(
      color: AppColors.textMute,
      letterSpacing: 2,
    );
    return GestureDetector(
      key: hintKey,
      behavior: HitTestBehavior.opaque,
      onTap: onShowAll,
      child: Padding(
        padding: EdgeInsets.fromLTRB(horizontalPadding, 12, horizontalPadding, 6),
        child: Text.rich(
          TextSpan(
            style: base,
            children: [
              TextSpan(text: '$hiddenByChip MORE IN OTHER CATEGORIES · '),
              TextSpan(
                text: 'SHOW ALL',
                style: base.copyWith(color: AppColors.accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
