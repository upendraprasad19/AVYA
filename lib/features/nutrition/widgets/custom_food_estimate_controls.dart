import 'package:flutter/material.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';

/// The "ESTIMATE WITH AI" button of the custom food sheet and the two inline
/// lines under it (programme step 6c, plan `docs/plans/custom-food-ai-estimate.md`):
/// the note after a fill and the notice after a failure or a skipped fill. Pure
/// display: the sheet owns the state and the call. Messages are inline, never a
/// SnackBar: the sheet is a modal bottom sheet with no Scaffold of its own, so a
/// snackbar would be drawn on the page behind it.
class CustomFoodEstimateControls extends StatelessWidget {
  const CustomFoodEstimateControls({
    super.key,
    required this.enabled,
    required this.busy,
    required this.onTap,
    this.note,
    this.notice,
  });

  /// The button can be tapped (a name, a usable weight, a blank value left).
  final bool enabled;

  /// A call is running: the label reads ESTIMATING... and the button is inert.
  final bool busy;
  final VoidCallback onTap;
  final String? note;
  final String? notice;

  @override
  Widget build(BuildContext context) {
    final active = enabled && !busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          enabled: active,
          label: busy ? 'Estimating' : 'Estimate with AI',
          excludeSemantics: true,
          child: InkWell(
            key: const Key('custom_food_estimate'),
            onTap: active ? onTap : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border.all(
                    color: active ? AppColors.accent : AppColors.line2),
                borderRadius: BorderRadius.circular(AppRadius.sharp),
              ),
              child: Text(
                busy ? 'ESTIMATING...' : 'ESTIMATE WITH AI',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.mono.copyWith(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                  color: active ? AppColors.accent : AppColors.textDim,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          "Uses one of today's AI text logs.",
          key: const Key('custom_food_estimate_cost'),
          style: AppTypography.bodySm
              .copyWith(fontSize: 12, color: AppColors.textDim),
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              note!,
              key: const Key('custom_food_estimate_note'),
              style: AppTypography.bodySm
                  .copyWith(fontSize: 12, color: AppColors.ok),
            ),
          ),
        if (notice != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              notice!,
              key: const Key('custom_food_estimate_notice'),
              style: AppTypography.bodySm
                  .copyWith(fontSize: 12, color: AppColors.warn),
            ),
          ),
      ],
    );
  }
}
