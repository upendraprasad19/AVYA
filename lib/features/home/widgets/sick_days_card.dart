// Home while the user is on sick days (first month 3b, plan
// docs/plans/2026-12-29-first-month-3b-sick-days.md).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/sick_days_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show subscriptionInfoProvider;
import 'package:icanbefitter/features/train/providers/workout_surface_invalidation.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/sick_days_provider.dart';

/// Runs [change] and refreshes what shows a workout day. [providers] outlives
/// the card, which goes when the change is stored.
Future<void> changeSickDays(
  ProviderContainer providers,
  Future<void> Function() change,
) async {
  await change();
  invalidateWorkoutSurfaces(providers.invalidate, source: 'sick_days');
}

class SickDaysCard extends ConsumerStatefulWidget {
  const SickDaysCard({super.key});

  @override
  ConsumerState<SickDaysCard> createState() => _SickDaysCardState();
}

class _SickDaysCardState extends ConsumerState<SickDaysCard> {
  bool _busy = false;

  Future<void> _do(Future<void> Function() change) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await changeSickDays(
        ProviderScope.containerOf(context, listen: false),
        change,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final span = ref.watch(sickSpanProvider);
    if (span == null) return const SizedBox.shrink();
    final service = SickDaysService.instance;
    final isPro = ref.watch(subscriptionInfoProvider.select((s) => s.isPro));
    final last = span.daysLeft == 0;
    final dim = AppTypography.body.copyWith(color: AppColors.textDim);
    return Container(
      key: const ValueKey('sick-days'),
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.screenPadding,
        0,
        AppSpacing.screenPadding,
        12,
      ),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.cardM),
        border: Border.all(color: AppColors.info.withValues(alpha: 0.33)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            SickDaysCopy.eyebrow,
            style: AppTypography.mono.copyWith(
              color: AppColors.info,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            last
                ? SickDaysCopy.stillUnwell
                : SickDaysCopy.until(DaySwapRules.utcDate(span.last)),
            style: AppTypography.h3,
          ),
          if (last) ...[
            const SizedBox(height: 4),
            Text(SickDaysCopy.lastDay, style: dim),
            const SizedBox(height: 4),
            Text(SickDaysCopy.offer(service.next(isPro: isPro)), style: dim),
            const SizedBox(height: 10),
            WardButton(
              label: SickDaysCopy.moreDays,
              variant: WardButtonVariant.ghost,
              onPressed: _busy
                  ? null
                  : () => _do(() => service.add(isPro: isPro)),
            ),
          ],
          const SizedBox(height: 10),
          WardButton(
            label: SickDaysCopy.better,
            variant: WardButtonVariant.outline,
            onPressed: _busy ? null : () => _do(service.better),
          ),
        ],
      ),
    );
  }
}
