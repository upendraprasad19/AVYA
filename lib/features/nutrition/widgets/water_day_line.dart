import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/services/water_target_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';

import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show todayStepsProvider;

import '../providers/nutrition_provider.dart';

/// Why today's water target is what it is, under the water bar of the hydration
/// card and the LOG WATER sheet: the plan's day, and many steps. Nothing when
/// neither has a say, or with the user's own target.
class WaterDayLine extends ConsumerWidget {
  const WaterDayLine({super.key, this.textAlign});

  final TextAlign? textAlign;

  static const String training = 'Training day: '
      '${WaterTargetService.trainingDayMl} ml more than a rest day.';

  /// [target]: today's. The ceiling can leave a training day less than its 500.
  static String rest(int target) {
    final less = min(WaterTargetService.trainingDayMl,
        WaterTargetService.ceilingMl - target);
    return 'Rest day: $less ml less than a training day.';
  }

  static String steps(int count, int ml) =>
      '${CaptainsLogCopy.grouped(count)} steps today: $ml ml more.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(waterTodayProvider);
    final day = today.training;
    if (day == null && today.stepsMl == 0) return const SizedBox.shrink();
    final words = [
      if (day != null) day ? training : rest(today.ml),
      if (today.stepsMl > 0)
        steps(ref.watch(todayStepsProvider), today.stepsMl),
    ].join('\n');
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        words,
        key: const Key('water_day_line'),
        textAlign: textAlign,
        style: AppTypography.bodySm.copyWith(color: AppColors.textDim),
      ),
    );
  }
}
