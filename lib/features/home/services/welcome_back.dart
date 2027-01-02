// When Home greets somebody who missed two or more workouts in a row, and what
// it offers (plan docs/plans/2026-12-30-welcome-back.md). Pure: IST dates as
// `YYYY-MM-DD`; a run is `SwapService.missedRun`, the newest day first.

import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';

const int kWelcomeBackFrom = 2;

/// Once per break: put away on or after its first missed day, it stays away
/// until a workout is trained and two more are missed.
bool welcomeBackStands(List<String> run, {required String? doneOn}) =>
    run.length >= kWelcomeBackFrom &&
    (doneOn == null || doneOn.compareTo(run.last) < 0);

/// The first missed workout of this week, the only week that may still change.
String? firstMissedThisWeek(List<String> run, String today) {
  final monday = DaySwapRules.mondayOf(today);
  final week = run.where((d) => DaySwapRules.mondayOf(d) == monday);
  return week.isEmpty ? null : week.last;
}

/// The missed day "What got in the way?" is about: the last one, never a Sunday
/// (the question has no Sundays). Null when its week was [answered].
String? missedDayToAsk(
  List<String> run, {
  required bool Function(String day) answered,
}) {
  for (final day in run) {
    if (DaySwapRules.utcDate(day).weekday == DateTime.sunday) continue;
    return answered(day) ? null : day;
  }
  return null;
}
