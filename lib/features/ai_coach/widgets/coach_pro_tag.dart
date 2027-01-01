import 'package:flutter/material.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';

/// The word PRO in a small gold frame. In a build that sells nothing it is
/// grey beside something a free account has not got ([quiet]).
class CoachProTag extends StatelessWidget {
  const CoachProTag({super.key, this.width, this.height, this.quiet = false});

  final double? width;
  final double? height;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final ink = quiet ? AppColors.textDim : AppColors.accent;
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        color: Color.alphaBlend(ink.withValues(alpha: 0.16), AppColors.bg),
        borderRadius: BorderRadius.circular(AppRadius.sharp),
        border: Border.all(color: ink.withValues(alpha: 0.45)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          PurchaseCopy.proInfo,
          style: AppTypography.monoXs.copyWith(
            color: ink,
            letterSpacing: 1,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}
