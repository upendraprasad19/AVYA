import 'package:flutter/material.dart';

import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

/// The heading over the search matches that belong to another category than the
/// chip (O16). One widget for the swap sheet and the add sheet, so the two
/// cannot word it differently.
class PickerOthersHeading extends StatelessWidget {
  const PickerOthersHeading({super.key, this.horizontalPadding = 22});

  final double horizontalPadding;

  static const words = 'IN OTHER CATEGORIES';

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            EdgeInsets.fromLTRB(horizontalPadding, 12, horizontalPadding, 6),
        child: Semantics(
          header: true,
          child: Text(
            words,
            style: AppTypography.mono.copyWith(
              color: AppColors.textMute,
              letterSpacing: 2,
            ),
          ),
        ),
      );
}
