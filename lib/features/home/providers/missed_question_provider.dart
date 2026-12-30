// What Home's missed-workout card shows (first month 3a).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/missed_question_store.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/services/welcome_back_store.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show userProfileProvider;
import 'package:icanbefitter/features/train/providers/day_swap_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart'
    show activeWorkoutProvider;
import 'package:icanbefitter/features/train/providers/phase_build_running_provider.dart';

import '../services/missed_question.dart';
import 'welcome_back_provider.dart';

typedef MissedQuestion = ({
  /// The missed day and its workout.
  String day,
  String workout,

  /// Asked on the missed day itself.
  bool evening,

  /// Before yesterday: opened from the welcome-back card.
  bool older,

  /// Trains before noon; null until known, which the card asks first.
  bool? morningPerson,

  /// The usual time as `HH:MM`, null when none is saved.
  String? usual,

  /// The rest day the workout can move to (tomorrow, or today when asked the
  /// day after); null when that day is not free.
  String? target,

  /// The next workout, and in how many days.
  DateTime? next,
  int? nextInDays,

  MissedQuestionRecord? record,
});

final _storeRevision = Provider<int>((ref) {
  final revision = MissedQuestionStore.instance.revision;
  void onChange() => ref.invalidateSelf();
  revision.addListener(onChange);
  ref.onDispose(() => revision.removeListener(onChange));
  return revision.value;
});

final missedQuestionProvider = Provider<MissedQuestion?>((ref) {
  if (ref.watch(authUserIdTokenProvider) == '<anon>') return null;
  ref.watch(_storeRevision);
  ref.watch(todayWorkoutProvider);
  final profile = ref.watch(userProfileProvider);
  final inProgress = ref.watch(activeWorkoutProvider.select(inProgressDateOf));
  // Today's row is not to be believed while a phase is being built (OI-646).
  if (ref.watch(phaseBuildRunningProvider)) return null;
  if (profile.isEmpty || !MissedQuestionStore.enabled) return null;
  // Home says already that this one is unfinished, or was not saved.
  if (inProgress != null ||
      UnfinishedWorkoutStore.read() != null ||
      UnfinishedWorkoutStore.missedDay() != null) {
    return null;
  }

  ref.watch(welcomeBackRevisionProvider);
  if (ref.watch(welcomeBackProvider) != null) return null;

  final now = nowWall();
  final today = istDateStr(now);
  final store = MissedQuestionStore.instance;
  final welcome = WelcomeBackStore.instance;
  // That card was put away today: only the day whose question was opened from
  // it, and this evening's, are asked about.
  final putAway = WelcomeBackStore.enabled && welcome.doneOn == today;
  var opened = putAway ? welcome.ask : null;
  var record = store.week(DaySwapRules.mondayOf(opened ?? today));
  if (opened != null &&
      (record?.missedOn != opened || record?.outcome != null)) {
    opened = null;
    record = store.week(DaySwapRules.mondayOf(today));
  }
  if (record?.outcome != null) return null;
  final usual = clockOf(profile['preferred_workout_time']);
  final morningPerson = morningPersonOf(profile, record, store.partOfDay);
  final swaps = ref.read(swapServiceProvider);
  final asked = opened == null
      ? missedQuestionDay(
          today: today,
          minute: istMinuteOf(now),
          morningPerson: morningPerson,
          asked: record?.missedOn,
          missed: (day) =>
              !(putAway && day != today) && swaps.missedOn(day),
        )
      : swaps.missedOn(opened)
          ? (day: opened, evening: opened == today)
          : null;
  if (asked == null) return null;

  final schedule = ref.read(workoutScheduleReadServiceProvider);
  final midnight = istMidnight(now);
  DateTime ahead(int days) =>
      DateTime(midnight.year, midnight.month, midnight.day + days);
  final from = asked.evening ? 1 : 0;
  final target = DaySwapRules.addDays(today, from);
  final free = DaySwapRules.isRescueHost(
          schedule.getScheduleForDate(ahead(from))) &&
      ref
              .read(daySwapControllerProvider)
              .preview(asked.day, target, origin: DaySwapOrigin.missedCard)
              .refusal ==
          null;
  int? nextInDays;
  for (var i = from; i < from + 14 && nextInDays == null; i++) {
    final row = schedule.getScheduleForDate(ahead(i));
    final status =
        calendarDayStatusOf(row, isPast: false, isToday: i == 0);
    if (status == CalendarDayStatus.planned && !isSickRow(row)) nextInDays = i;
  }
  return (
    day: asked.day,
    workout: workoutNameOf(
        schedule.getScheduleForDate(DateTime.parse(asked.day))),
    evening: asked.evening,
    older: !asked.evening && asked.day != DaySwapRules.addDays(today, -1),
    morningPerson: morningPerson,
    usual: usual,
    target: free ? target : null,
    next: nextInDays == null ? null : ahead(nextInDays),
    nextInDays: nextInDays,
    record: record,
  );
});
