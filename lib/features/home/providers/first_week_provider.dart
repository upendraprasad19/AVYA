// What Home shows of a new account's first week (first month 4).

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/services/first_week_store.dart';
import 'package:icanbefitter/core/services/nutrition_read_service.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/calendar_day_status.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart'
    show userProfileProvider;
import 'package:icanbefitter/features/profile/services/workout_reminder_reach.dart';
import 'package:icanbefitter/features/train/providers/day_swap_provider.dart';
import 'package:icanbefitter/features/train/providers/phase_build_running_provider.dart';

import '../services/first_week.dart';

typedef FirstWeek = ({
  /// Null when the list is not shown (any more).
  FirstWeekList? list,
  FirstWeekAsk? ask,

  /// The next planned workout, today's included.
  String? workoutDay,
  String? workout,

  /// What is true and not marked yet.
  Set<String> marks,
});

typedef FirstWeekList = ({bool time, bool workout, bool meal, bool coach});

final _storeRevision = Provider<int>((ref) {
  final revision = FirstWeekStore.instance.revision;
  void onChange() => ref.invalidateSelf();
  revision.addListener(onChange);
  ref.onDispose(() => revision.removeListener(onChange));
  return revision.value;
});

/// Signed up on a build with the first week, however long ago.
final hadFirstWeekProvider = Provider<bool>((ref) {
  if (ref.watch(authUserIdTokenProvider) == '<anon>') return false;
  ref.watch(_storeRevision);
  return FirstWeekStore.enabled &&
      FirstWeekStore.instance.marks.containsKey(FirstWeekMark.started);
});

/// The usual workout time on the Today card, `6:00 PM`: where the time question
/// says it shows. Only for whoever was asked it, so nobody else's card changes.
final shownWorkoutTimeProvider = Provider<String?>((ref) {
  if (!ref.watch(hadFirstWeekProvider)) return null;
  final time = clockOf(ref.watch(userProfileProvider)['preferred_workout_time']);
  return time == null ? null : clockWords(time);
});

final firstWeekProvider = Provider<FirstWeek?>((ref) {
  if (!ref.watch(hadFirstWeekProvider)) return null;
  ref.watch(_storeRevision);
  final todayRow = ref.watch(todayWorkoutProvider);
  final today = istTodayStr();
  final marks = FirstWeekStore.instance.marks;
  if (!inFirstWeek(marks, today)) return null;
  final profile = ref.watch(userProfileProvider);
  if (profile.isEmpty) return null;
  ref.watch(nutritionSummaryProvider);

  final hasTime = clockOf(profile['preferred_workout_time']) != null;
  final trained = marks.containsKey(FirstWeekMark.workout) ||
      WorkoutReadService.instance.completedWorkoutDayCount() > 0;
  final meal = marks.containsKey(FirstWeekMark.meal) ||
      NutritionReadService.instance.hasAnyLoggedRow();
  final coach = marks.containsKey(FirstWeekMark.coach);
  final list = (time: hasTime, workout: trained, meal: meal, coach: coach);

  String? day, name;
  if (calendarDayStatusOf(todayRow, isPast: false, isToday: true) ==
          CalendarDayStatus.planned &&
      !isSickRow(todayRow)) {
    final own = todayRow?['workout_name'];
    day = today;
    name = own is String && own.trim().isNotEmpty ? own.trim() : 'Workout';
  } else if (ref.watch(nextSessionProvider) case final next?) {
    day = istDateStr(next.date);
    name = next.name;
  }

  // Today's row is not to be believed while a phase is being built (OI-646).
  final building = ref.watch(phaseBuildRunningProvider);
  // Within the week: a swap across two is refused.
  final canMove = day != null &&
      day != today &&
      DaySwapRules.isRescueHost(ref
          .read(workoutScheduleReadServiceProvider)
          .getScheduleForDate(istMidnight(nowWall()))) &&
      ref
              .read(daySwapControllerProvider)
              .preview(day, today, origin: DaySwapOrigin.firstDay)
              .refusal ==
          null;
  final now = {
    if (hasTime) FirstWeekMark.timeSet,
    // Trained: the question does not come any more.
    if (hasTime || trained) FirstWeekMark.timeAsked,
    if (!kIsWeb && notificationsAllowed()) FirstWeekMark.pushOn,
    if (trained) FirstWeekMark.workout,
    if (meal) FirstWeekMark.meal,
    if (hasTime && trained && meal && coach) FirstWeekMark.allDone,
  };
  return (
    list: firstWeekListShown(marks, today) ? list : null,
    ask: building
        ? null
        : firstWeekAsk(
            marks: marks,
            today: today,
            hasTime: hasTime,
            trained: trained,
            firstWorkout: day,
            canMove: canMove),
    workoutDay: day,
    workout: name,
    marks: now.difference(marks.keys.toSet()),
  );
});
