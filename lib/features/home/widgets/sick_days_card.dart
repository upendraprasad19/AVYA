// Home while the user is on sick days (first month 3b, plan
// docs/plans/2026-12-29-first-month-3b-sick-days.md), without a gym (3c), or
// asked whether something still hurts (3d).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/no_gym_copy.dart';
import 'package:icanbefitter/core/copy/sick_days_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/no_gym/no_gym_service.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_service.dart';
import 'package:icanbefitter/core/utils/injury_vocab.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show subscriptionInfoProvider;
import 'package:icanbefitter/features/profile/services/sore_part.dart';
import 'package:icanbefitter/features/train/providers/workout_surface_invalidation.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/sick_days_provider.dart';
import 'days_away_card.dart';

/// Runs [change] and refreshes what shows a workout day. [providers] outlives
/// the card, which goes when the change is stored.
Future<void> changeSickDays(
  ProviderContainer providers,
  Future<void> Function() change,
) async {
  await change();
  invalidateWorkoutSurfaces(providers.invalidate, source: 'sick_days');
}

class SickDaysCard extends ConsumerWidget {
  const SickDaysCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> change(Future<void> Function() change) => changeSickDays(
        ProviderScope.containerOf(context, listen: false), change);

    final span = ref.watch(sickSpanProvider);
    if (span != null) {
      final service = SickDaysService.instance;
      final isPro = ref.watch(subscriptionInfoProvider.select((s) => s.isPro));
      final last = span.daysLeft == 0;
      final sick = DaysAwayCard(
        key: const ValueKey('sick-days'),
        eyebrow: SickDaysCopy.eyebrow,
        title: last
            ? SickDaysCopy.stillUnwell
            : SickDaysCopy.until(DaySwapRules.utcDate(span.last)),
        lines: [
          if (last) ...[
            SickDaysCopy.lastDay,
            SickDaysCopy.offer(service.next(isPro: isPro)),
          ],
        ],
        more: last
            ? (SickDaysCopy.moreDays, () => change(() => service.add(isPro: isPro)))
            : null,
        end: (SickDaysCopy.better, () => change(service.better)),
      );
      // Not asked again tomorrow: the gym workouts would just come back.
      final gym = _noGym(ref, change, onlyTheQuestion: true);
      return gym == null ? sick : Column(children: [sick, gym]);
    }

    final gym = _noGym(ref, change);
    final sore = _sore(context, ref);
    if (gym == null && sore == null) return const SizedBox.shrink();
    return Column(children: [?gym, ?sore]);
  }

  /// Once a week, about what the user said on Home hurts (first month 3d).
  Widget? _sore(BuildContext context, WidgetRef ref) {
    final part = ref.watch(sorePartProvider);
    if (part == null) return null;
    return DaysAwayCard(
      key: const ValueKey('sore-part'),
      eyebrow: SoreCopy.eyebrow,
      title: SoreCopy.question(InjuryVocab.chipLabel(part).toLowerCase()),
      lines: const [SoreCopy.fineLine],
      more: (SoreCopy.stillSore, () async => stillSore(part)),
      end: (
        SoreCopy.fine,
        () async {
          final messenger = ScaffoldMessenger.of(context);
          final done = await sorePartIsFine(
              ProviderScope.containerOf(context, listen: false), part);
          if (!done) {
            messenger
                .showSnackBar(wardMessage(SoreCopy.failed, tone: WardMessageTone.bad));
          }
        }
      ),
    );
  }

  Widget? _noGym(WidgetRef ref,
      Future<void> Function(Future<void> Function()) change,
      {bool onlyTheQuestion = false}) {
    final period = ref.watch(noGymProvider);
    if (period == null) return null;
    final service = NoGymService.instance;
    final last = period.asks && period.until == istTodayStr();
    if (onlyTheQuestion && !last) return null;
    return DaysAwayCard(
      key: const ValueKey('no-gym'),
      eyebrow: NoGymCopy.eyebrow,
      title: last
          ? NoGymCopy.stillNone
          : SickDaysCopy.until(DaySwapRules.utcDate(period.until)),
      lines: [last ? NoGymCopy.lastDay : NoGymCopy.meanwhile],
      more: last ? (NoGymCopy.moreDays, () => change(service.more)) : null,
      end: (NoGymCopy.haveGym, () => change(service.gymAgain)),
    );
  }
}
