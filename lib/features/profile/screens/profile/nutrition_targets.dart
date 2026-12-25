part of 'screen.dart';

extension _NutritionTargets on _ProfileScreenState {

  Widget _buildNutritionTargetsInner(Map<String, double> targets) {
    // The line is the ONE forecast sentence (null: no subtitle). The chevron
    // says "a tap opens the pace sheet", so it shows only for a forecast the
    // sheet explains.
    final view = ref.watch(goalForecastProvider);
    final projectionLine = view?.sentence;
    final showChevron =
        view != null && forecastOpensPaceSheet(view.forecast.kind);
    // Theme C · Test #8 — inner-only: caller wraps with `_buildFlushCard`
    // and threads the projection-tap onTap via `_nutritionTargetsOnTap`.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'MY TARGETS',
              style: AppTypography.mono.copyWith(
                color: AppColors.textMute,
                letterSpacing: 2,
              ),
            ),
            const SizedBox(width: 12),
            _targetChip('${targets['tdee']?.round()} kcal', 'TDEE'),
            const SizedBox(width: 8),
            _targetChip('${targets['calories']?.round()} kcal', 'TARGET'),
            const SizedBox(width: 8),
            _targetChip('${targets['protein']?.round()}g', 'PROTEIN'),
          ],
        ),
        if (projectionLine != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  projectionLine,
                  style: AppTypography.bodySm.copyWith(
                    color: AppColors.textDim,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (showChevron) ...[
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right,
                    size: 14, color: AppColors.textMute),
              ],
            ],
          ),
        ],
      ],
    );
  }
}
