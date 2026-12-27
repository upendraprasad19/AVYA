import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/copy/unfinished_workout_copy.dart';
import 'package:icanbefitter/core/copy/wardroom_copy.dart';
import 'package:icanbefitter/core/services/day_rollover_service.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/active_workout_persistence.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import 'home_notice_card.dart';

/// Home: the workout that is not finished, with RESUME and DISCARD; or, once,
/// that one ran out.
class UnfinishedWorkoutSlot extends ConsumerStatefulWidget {
  const UnfinishedWorkoutSlot({super.key});

  @override
  ConsumerState<UnfinishedWorkoutSlot> createState() =>
      _UnfinishedWorkoutSlotState();
}

class _UnfinishedWorkoutSlotState extends ConsumerState<UnfinishedWorkoutSlot> {
  @override
  void initState() {
    super.initState();
    // The restoring screen's CONTINUE reaches Home without a rollover. The
    // check may leave a missed line behind, which no provider announces.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      DayRolloverObserver.instance.checkUnfinishedWorkout(ref);
      setState(() {});
    });
  }

  Future<void> _discard() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        Widget action(String label, Color color, bool value) => TextButton(
              onPressed: () => Navigator.of(ctx).pop(value),
              child: Text(label,
                  style: AppTypography.mono.copyWith(
                      fontSize: 11, color: color, letterSpacing: 2)),
            );
        return AlertDialog(
          backgroundColor: AppColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.card),
            side: const BorderSide(color: AppColors.line2),
          ),
          title: Text(WardroomCopy.unfinishedDiscardTitle,
              style: AppTypography.h2.copyWith(fontSize: 18)),
          content: Text(WardroomCopy.unfinishedDiscardBody,
              style: AppTypography.bodySm.copyWith(color: AppColors.textDim)),
          actions: [
            action(WardroomCopy.unfinishedKeep, AppColors.textDim, false),
            action(WardroomCopy.unfinishedDiscard, AppColors.bad, true),
          ],
        );
      },
    );
    if (sure != true || !mounted) return;
    unawaited(ActiveWorkoutPersistence.clearState());
    ref.read(activeWorkoutProvider.notifier).cancelWorkout();
  }

  @override
  Widget build(BuildContext context) {
    // Only what is shown: the workout's timer changes the state every second.
    final open = ref.watch(activeWorkoutProvider.select((s) =>
        s.hasInProgressSession && s.hasSaveableSet
            ? (name: s.workoutDay!.name, sets: workingSetCounts(s).saved)
            : null));
    if (open == null) {
      final missed = UnfinishedWorkoutStore.missedDay();
      if (missed == null) return const SizedBox.shrink();
      void close() => setState(UnfinishedWorkoutStore.clearMissed);
      return HomeNoticeCard(
        keyPrefix: 'missed-workout',
        title: WardroomCopy.missedWorkoutTitle,
        line: missedWorkoutLine(missed, today: istTodayStr()),
        onOpen: close,
        onDismiss: close,
      );
    }
    return Container(
      key: const ValueKey('unfinished-workout'),
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.screenPadding, 0, AppSpacing.screenPadding, 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(AppRadius.cardM),
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.33)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(WardroomCopy.unfinishedTitle,
              style: AppTypography.mono
                  .copyWith(color: AppColors.accent, letterSpacing: 2)),
          const SizedBox(height: 4),
          Text(
            WardroomCopy.unfinishedLineTemplate
                .replaceAll('{workout}', open.name)
                .replaceAll('{sets}', countLabel(open.sets, 'set')),
            style: AppTypography.body.copyWith(color: AppColors.textPrimary),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: WardButton(
                  key: const ValueKey('unfinished-workout-discard'),
                  label: WardroomCopy.unfinishedDiscard,
                  variant: WardButtonVariant.ghost,
                  size: WardButtonSize.small,
                  onPressed: _discard,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: WardButton(
                  key: const ValueKey('unfinished-workout-resume'),
                  label: WardroomCopy.unfinishedResume,
                  size: WardButtonSize.small,
                  onPressed: () => context.go('/train/active-workout'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
