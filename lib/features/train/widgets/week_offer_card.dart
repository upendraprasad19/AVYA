// The "one more week, free" card (first month 1e), on the finish screen and on
// Home.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/app_events_service.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/workout_schedule_write_service.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show userProfileProvider;
import 'package:icanbefitter/features/profile/services/workout_reminder_reach.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/next_card_provider.dart';
import '../providers/train_provider.dart' show selectedWeekProvider;
import '../providers/week_offer_provider.dart';
import '../providers/workout_surface_invalidation.dart';
import '../services/next_card.dart';
import 'keep_training_phase1_action.dart';

class WeekOfferCard extends ConsumerStatefulWidget {
  const WeekOfferCard(
      {super.key,
      required this.surface,
      this.onDone,
      this.margin = EdgeInsets.zero});

  final WeekSurface surface;

  /// The booked state's "Back to Home"; null shows no button.
  final VoidCallback? onDone;
  final EdgeInsets margin;

  @override
  ConsumerState<WeekOfferCard> createState() => _WeekOfferCardState();
}

class _WeekOfferCardState extends ConsumerState<WeekOfferCard> {
  bool _writing = false;

  @override
  Widget build(BuildContext context) {
    final monday = ref.watch(weekOfferProvider);
    final booked = ref.watch(weekBookedShownProvider(widget.surface));
    if (!booked && monday == null) return const SizedBox.shrink();
    final next = booked ? ref.watch(nextCardProvider) : null;
    final promise = next == null
        ? null
        : reminderPromise(next.days,
            workoutReminderReaching(ref.watch(userProfileProvider)));
    final onDone = widget.onDone;
    return Padding(
      padding: widget.margin,
      child: WardCard(
        variant: WardCardVariant.hero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              booked ? 'YOUR PLAN' : 'WHAT COMES NEXT',
              style: AppTypography.mono
                  .copyWith(color: AppColors.accent, letterSpacing: 2.5),
            ),
            const SizedBox(height: 6),
            Text(booked ? 'Your extra week is booked' : 'One more week, free',
                style: AppTypography.h2),
            const SizedBox(height: 4),
            if (!booked)
              Text(
                'Your strongest week again at the same weights, from '
                '${moveDayLabel(monday!)}.',
                style: AppTypography.body.copyWith(color: AppColors.textDim),
              )
            else if (next != null) ...[
              Text(nextCardTitle(next.name, next.date, next.days),
                  style: AppTypography.body),
              if (next.focus.isNotEmpty)
                Text(next.focus,
                    style:
                        AppTypography.body.copyWith(color: AppColors.textDim)),
              if (promise != null)
                Text(promise,
                    style:
                        AppTypography.body.copyWith(color: AppColors.textDim)),
            ],
            if (!booked) ...[
              const SizedBox(height: 12),
              WardButton(
                  label: 'KEEP TRAINING',
                  onPressed: _writing ? null : () => _keep(monday!)),
            ] else if (onDone != null) ...[
              const SizedBox(height: 12),
              WardButton(label: 'BACK TO HOME', onPressed: onDone),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _keep(DateTime monday) async {
    if (_writing) return;
    // The write also pushes the plan to the cloud: seconds on a slow network.
    setState(() => _writing = true);
    // Kept past the card: the user may leave while the week is written.
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final surface = widget.surface;
    HoldWeekOutcome outcome;
    try {
      outcome = await runFreeTierRepeatWrite(ref);
    } catch (e) {
      unawaited(ErrorTelemetry.logEvent('week_offer_write_failed',
          message: e.runtimeType.toString()));
      outcome = HoldWeekOutcome.failed;
    }
    if (mounted) {
      setState(() => _writing = false);
    } else {
      _writing = false;
    }
    switch (outcome) {
      case HoldWeekOutcome.written:
      case HoldWeekOutcome.alreadyHolding:
        if (outcome == HoldWeekOutcome.written) {
          AppEventsService.instance.log('phase_1_cycle_repeat_started');
        }
        container.read(weekBookedProvider(surface).notifier).mark(monday);
        invalidateWorkoutSurfaces(container.invalidate, source: 'week_offer');
        container.invalidate(selectedWeekProvider);
      case HoldWeekOutcome.inFlight:
        break; // the write already running reports its own outcome
      case HoldWeekOutcome.noPlan:
      case HoldWeekOutcome.failed:
        messenger.showSnackBar(wardMessage(
          "Couldn't schedule again. Please try again.",
          tone: WardMessageTone.bad,
        ));
    }
  }
}
