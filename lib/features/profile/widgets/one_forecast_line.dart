// AS1b3 (OI-711): the ONE forecast sentence as a line with an icon, drawn
// where the Weekly Report's weight card drew its projection callout. Built
// only with `enable_one_forecast` ON (`WeightProjectionLine` returns it).
// Plan docs/plans/athlete-state-as1b3.md, Design 3 (S4).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

import '../providers/goal_forecast_provider.dart';

/// How a forecast kind is drawn: the icon, its colour, the text colour and
/// the text weight.
typedef ForecastLineLook = ({
  IconData icon,
  Color iconColor,
  Color textColor,
  FontWeight weight,
});

/// The look of each kind, or null for `none` (nothing is drawn).
///
/// `reached`, the two Maintain kinds and the two plain dates keep the looks
/// the projection callout gave their sentences. `behind` and `notMoving` are
/// neutral: a green arrow beside "later than your chosen pace" or "no clear
/// movement" would say the opposite of the sentence.
ForecastLineLook? forecastLineLook(ForecastKind kind) => switch (kind) {
      ForecastKind.none => null,
      ForecastKind.reached => (
          icon: Icons.check_circle,
          iconColor: AppColors.green,
          textColor: AppColors.ok,
          weight: FontWeight.w600,
        ),
      ForecastKind.maintainOnTarget => (
          icon: Icons.check_circle,
          iconColor: AppColors.green,
          textColor: AppColors.ok,
          weight: FontWeight.w500,
        ),
      ForecastKind.maintainOffTarget => (
          icon: Icons.warning_amber,
          iconColor: AppColors.orange,
          textColor: AppColors.warn,
          weight: FontWeight.w500,
        ),
      ForecastKind.planOnly || ForecastKind.onTrack => (
          icon: Icons.trending_down,
          iconColor: AppColors.green,
          textColor: AppColors.ok,
          weight: FontWeight.w500,
        ),
      ForecastKind.behind || ForecastKind.notMoving => (
          icon: Icons.trending_flat,
          iconColor: AppColors.textDim,
          textColor: AppColors.textDim,
          weight: FontWeight.w500,
        ),
    };

/// The forecast sentence of the signed-in user, or nothing.
class OneForecastLine extends ConsumerWidget {
  const OneForecastLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(goalForecastProvider);
    final sentence = view?.sentence;
    final look = view == null ? null : forecastLineLook(view.forecast.kind);
    if (sentence == null || look == null) return const SizedBox();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        key: const Key('one_forecast_line'),
        children: [
          Icon(look.icon, size: 14, color: look.iconColor),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              sentence,
              style: AppTypography.bodySm
                  .copyWith(fontWeight: look.weight, color: look.textColor),
            ),
          ),
        ],
      ),
    );
  }
}
