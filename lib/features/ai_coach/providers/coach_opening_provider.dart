import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart'
    show FreeAiState;
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart'
    show isSickRow;
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/weight_change.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/first_week_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/home/providers/missed_question_provider.dart';
import 'package:icanbefitter/features/home/providers/sick_days_provider.dart';
import 'package:icanbefitter/features/home/providers/welcome_back_provider.dart';
import 'package:icanbefitter/features/home/services/home_today_slot.dart';
import 'package:icanbefitter/features/profile/providers/own_logs_back.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/goal_change_stamp.dart';
import 'package:icanbefitter/features/profile/services/review_safety.dart';
import 'package:icanbefitter/features/train/providers/day_swap_provider.dart'
    show inProgressDateOf;
import 'package:icanbefitter/features/train/providers/phase_build_running_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart'
    show activeWorkoutProvider;
import 'package:icanbefitter/features/train/providers/week_offer_provider.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/finisher_show_context.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_estimate.dart';

import '../repositories/coach_interaction_repository.dart';
import '../services/coach_opening.dart';
import 'ai_coach_provider.dart';
import 'free_ai_provider.dart';

/// `userBox`: the IST day "Not now" was said to a missed workout in the chat.
const String _leftOnKey = 'coach_opening_left_on';

/// "Not now": the coach proposes nothing more today. Home's own question
/// about the missed workout stays as it is.
void leaveCoachOpening(WidgetRef ref) {
  HiveService.instance.userBox.put(_leftOnKey, istTodayStr());
  ref.invalidate(coachOpeningProvider);
}

/// What the coach says first in the chat right now, null when nothing. Every
/// fact comes from what Home itself reads (CLAUDE.md rule 25); the words and
/// the order are `coachOpeningOf`'s, the moment is `openingStands`'.
final coachOpeningProvider = Provider.autoDispose<CoachOpening?>((ref) {
  if (ref.watch(authUserIdTokenProvider) == '<anon>') return null;
  // What was said and done elsewhere must be here before the first word.
  if (!ref.watch(ownLogsBackProvider)) return null;
  final messages = ref.watch(chatHistoryProvider);
  final row = ref.watch(todayWorkoutProvider);
  final profile = ref.watch(userProfileProvider);
  final now = nowWall();
  final today = istDateStr(now);
  final hive = HiveService.instance;

  final log = hive.workoutBox.get('wlog_$today');
  if (!openingStands(
    turns: [
      for (final m in messages)
        if (!m.isWelcome && !m.isLoading && m.kind == null)
          (at: m.timestamp, user: m.isUser, text: m.text),
    ],
    talk: CoachInteractionRepository.instance.talkSince(
      now.subtract(kCoachQuietFor),
    ),
    now: now,
    finishedAt: workoutFinishedAt(row, log is Map ? log : null),
  )) {
    return null;
  }

  final building = ref.watch(phaseBuildRunningProvider);
  final isPro = ref.watch(subscriptionInfoProvider.select((s) => s.isPro));
  final homeSpeaks =
      profile.isEmpty ||
      homeTodaySlot(
            building: building,
            hasRow: row != null,
            phaseExpired: ref
                .read(workoutScheduleReadServiceProvider)
                .isPhaseExpired(),
            isPro: isPro,
          ) !=
          HomeTodaySlot.day ||
      ref.watch(weekOfferProvider) != null ||
      ref.watch(sickSpanProvider) != null ||
      isSickRow(row) ||
      ref.watch(welcomeBackProvider) != null ||
      ref.watch(firstWeekProvider)?.ask != null ||
      ref.watch(activeWorkoutProvider.select(inProgressDateOf)) != null ||
      UnfinishedWorkoutStore.read() != null ||
      UnfinishedWorkoutStore.missedDay() != null;

  final context = FinisherShowContextReader.tryRead();
  final missed = ref.watch(missedQuestionProvider);
  final foodTalk = reviewSafetyFlags(
    profile,
    deviceWeighIns(hive.healthBox.toMap()),
    todayKey: today,
    sinceKey: goalChangeDayKey(profile),
  ).isEmpty;
  final food = ref.watch(nutritionSummaryProvider);

  return coachOpeningOf(
    homeSpeaks: homeSpeaks,
    row: row,
    workout: workoutNameOf(row),
    rank: RankService.instance.getCurrentRank().entry.displayName,
    now: now,
    minutes: context == null ? null : homeShownMinutes(row, context),
    missed: missed == null || missed.target == null || missed.evening
        ? null
        : (day: missed.day, yesterday: !missed.older, workout: missed.workout),
    putAway: hive.userBox.get(_leftOnKey) == today,
    hasTrained: WorkoutReadService.instance.completedWorkoutDayCount() > 0,
    next: ref.watch(nextSessionProvider),
    protein: foodTalk && food.proteinTarget > 0
        ? (eaten: food.protein.round(), target: food.proteinTarget.round())
        : null,
    aiOpen: ref.watch(freeAiStateProvider) != FreeAiState.ended,
  );
});
