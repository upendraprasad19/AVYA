part of 'screen.dart';

extension _PaceDetailSheet on _ProfileScreenState {

  Future<void> _showPaceDetailSheet({
    required double currentKg,
    required double targetKg,
    required String pacePreference,
    // The ONE forecast, handed over by the tap gate.
    required GoalForecastView forecast,
  }) async {
    if (!mounted) return;
    final String? goalLine = forecast.sentence;
    // "Based on 0.5% ... per week" is true only of a date from the pace alone.
    final showBasis = forecastShowsPaceBasis(forecast.forecast.kind);
    unawaited(showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.card)),
      ),
      builder: (ctx) => ViewOnlyRoute(child: SafeArea(
        child: SheetFrame(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GOAL PROJECTION',
                  style: AppTypography.mono.copyWith(
                    color: AppColors.textMute,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Current: ${currentKg.toStringAsFixed(1)} kg → Target: ${targetKg.toStringAsFixed(1)} kg',
                  style: AppTypography.h3
                      .copyWith(fontSize: 14, color: AppColors.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  'Pace: ${pacePreference.toUpperCase()}',
                  style: AppTypography.monoXs.copyWith(
                    color: AppColors.accent,
                    letterSpacing: 2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                if (goalLine != null)
                  Text(
                    goalLine,
                    style: AppTypography.body.copyWith(color: AppColors.textDim),
                  ),
                if (showBasis) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Based on ${_paceRateLabel(pacePreference)} body-weight change per week and 7700 kcal ≈ 1 kg.',
                    style: AppTypography.bodySm.copyWith(color: AppColors.textGhost),
                  ),
                ],
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () {
                      // Read before the sheet goes.
                      final router = GoRouter.of(context);
                      Navigator.of(ctx).pop();
                      openEditProfile(router, Spot.pace);
                    },
                    child: Text(
                      'CHANGE PACE →',
                      style: AppTypography.monoXs.copyWith(
                        color: AppColors.accent,
                        letterSpacing: 2.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      )),
    ));
  }

  static String _paceRateLabel(String pace) {
    switch (pace) {
      case 'slow':
        return '0.25%';
      case 'aggressive':
        return '0.75%';
      case 'balanced':
      default:
        return '0.5%';
    }
  }

  Widget _targetChip(String value, String label) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: AppTypography.h3.copyWith(
              fontSize: 13,
              color: AppColors.accent,
              height: 1,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppTypography.monoXs.copyWith(
              color: AppColors.textMute,
              letterSpacing: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
