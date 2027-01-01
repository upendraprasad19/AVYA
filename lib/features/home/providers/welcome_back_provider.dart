// What Home's welcome-back card shows (plan
// docs/plans/2026-12-30-welcome-back.md).

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/services/welcome_back_store.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show userProfileProvider;
import 'package:icanbefitter/features/train/providers/day_swap_provider.dart';
import 'package:icanbefitter/features/train/providers/phase_build_running_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart'
    show activeWorkoutProvider;

import '../services/missed_question.dart';
import '../services/rest_day_line.dart';
import '../services/welcome_back.dart';
import 'first_week_provider.dart';
import 'sick_days_provider.dart';

typedef WelcomeBack = ({
  /// Today's workout, null on a rest day.
  String? today,

  /// The next one, for a rest day.
  NextSession? next,

  /// The missed workout that may be done today instead.
  ({String day, String workout})? move,

  /// The day "What got in the way?" is about, null when there is none to ask.
  String? ask,

  /// There was a streak to lose, and none now.
  bool streakOver,
});

int _follow(Ref ref, ValueNotifier<int> revision) {
  void onChange() => ref.invalidateSelf();
  revision.addListener(onChange);
  ref.onDispose(() => revision.removeListener(onChange));
  return revision.value;
}

/// Rebuild with every change of [WelcomeBackStore] and [MissedQuestionStore],
/// a server's reply included.
final welcomeBackRevisionProvider =
    Provider<int>((ref) => _follow(ref, WelcomeBackStore.instance.revision));
final missedQuestionRevisionProvider =
    Provider<int>((ref) => _follow(ref, MissedQuestionStore.instance.revision));

String workoutNameOf(Map<String, dynamic>? row) {
  final name = row?['workout_name'];
  return name is String && name.trim().isNotEmpty ? name.trim() : 'Workout';
}

final welcomeBackProvider = Provider<WelcomeBack?>((ref) {
  if (ref.watch(authUserIdTokenProvider) == '<anon>') return null;
  ref.watch(welcomeBackRevisionProvider);
  ref.watch(missedQuestionRevisionProvider);
  final todayRow = ref.watch(todayWorkoutProvider);
  final profile = ref.watch(userProfileProvider);
  final inProgress = ref.watch(activeWorkoutProvider.select(inProgressDateOf));
  // Today's row is not to be believed while a phase is being built (OI-646).
  if (ref.watch(phaseBuildRunningProvider)) return null;
  if (profile.isEmpty || !WelcomeBackStore.enabled) return null;
  // Home speaks of these first.
  if (inProgress != null ||
      UnfinishedWorkoutStore.read() != null ||
      UnfinishedWorkoutStore.missedDay() != null ||
      ref.watch(sickSpanProvider) != null ||
      ref.watch(noGymProvider) != null) {
    return null;
  }
  // Neither, or no row at all: the plan is over, which has a card of its own.
  final restDay = DaySwapRules.isRest(todayRow);
  if (!restDay && !DaySwapRules.isWorkoutHost(todayRow)) return null;
  final today = istTodayStr();
  final swaps = ref.read(swapServiceProvider);
  final run = swaps.missedRun();
  if (!welcomeBackStands(run, doneOn: WelcomeBackStore.instance.doneOn)) {
    return null;
  }
  // The list of the first week points to the first workout already.
  final firstWeek = ref.watch(firstWeekProvider);
  if (firstWeek != null &&
      (firstWeek.ask != null || firstWeek.list?.workout == false)) {
    return null;
  }

  final schedule = ref.read(workoutScheduleReadServiceProvider);
  final first = firstMissedThisWeek(run, today);
  final canMove = first != null &&
      ref
              .read(daySwapControllerProvider)
              .preview(first, today, origin: DaySwapOrigin.welcomeBack)
              .refusal ==
          null;

  final store = MissedQuestionStore.instance;
  final record = store.week(DaySwapRules.mondayOf(today));
  // From 8 PM a message asks a morning person about today.
  final evening = missedQuestionDay(
    today: today,
    minute: istMinuteOf(nowWall()),
    morningPerson: morningPersonOf(profile, record, store.partOfDay),
    asked: record?.missedOn,
    missed: (day) => day == today && swaps.missedOn(day),
  );
  final String? ask = !MissedQuestionStore.enabled
      ? null
      : evening != null && record?.outcome == null
          ? evening.day
          : missedDayToAsk(run, answered: (day) {
              final week = store.week(DaySwapRules.mondayOf(day));
              return week?.answer != null || week?.outcome != null;
            });

  return (
    today: restDay ? null : workoutNameOf(todayRow),
    next: restDay ? ref.watch(nextSessionProvider) : null,
    move: canMove
        ? (
            day: first,
            workout: workoutNameOf(
                schedule.getScheduleForDate(DateTime.parse(first)))
          )
        : null,
    ask: ask,
    streakOver: ref.watch(streakProvider) == 0 &&
        WorkoutReadService.instance.completedWorkoutDayCount() > 0,
  );
});
