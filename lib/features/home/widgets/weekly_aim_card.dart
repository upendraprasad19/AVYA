// This week's aim on Home, taken in the Sunday recap (first month 5).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/week_recap_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/profile/providers/week_recap_provider.dart';
import 'package:icanbefitter/features/profile/services/week_recap.dart';
import 'package:icanbefitter/features/profile/widgets/weekly_aim_pips.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

class WeeklyAimCard extends ConsumerWidget {
  const WeeklyAimCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aim = ref.watch(homeAimProvider);
    if (aim == null) return const SizedBox.shrink();
    final r = aim.result;
    return Padding(
      key: const ValueKey('weekly-aim'),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenPadding, 0, AppSpacing.screenPadding, 10),
      child: WardCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(WeekRecapCopy.homeEyebrow,
                style: AppTypography.mono
                    .copyWith(color: AppColors.accent, letterSpacing: 2)),
            const SizedBox(height: 4),
            WardTwoEnds(
              start: Text(aimTitle(r.aim), style: AppTypography.h3),
              end: Text('${r.have}/${r.aim.goal}',
                  style: AppTypography.h3.copyWith(
                      color: r.met ? AppColors.ok : AppColors.textPrimary)),
            ),
            const SizedBox(height: 10),
            WeeklyAimPips(have: r.have, goal: r.aim.goal),
            if (aim.line case final line?) ...[
              const SizedBox(height: 8),
              Text(line,
                  style: AppTypography.bodySm
                      .copyWith(color: AppColors.textDim)),
            ],
          ],
        ),
      ),
    );
  }
}
