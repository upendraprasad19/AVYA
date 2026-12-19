// The numbers a DONE workout day shows (founder 2026-12-08, diagnose 60e11c):
// what was actually done, never the plan's. ONE rule for the Home Today card
// and the Train week list.
//
// - exercises: the number LOGGED that day; a done day with no log (a
//   one-tap completion) falls back to the plan's count.
// - minutes: the workout log's recorded time; null when none was recorded,
//   and the reader then prints no minutes at all (never "0 MIN").

class DoneDayNumbers {
  const DoneDayNumbers({required this.exerciseCount, required this.minutes});
  final int exerciseCount;
  final int? minutes;
}

/// [loggedCount] is the length of the day's workout card (receipt) exercise
/// list; [durationSeconds] the `wlog_<date>` row's stored duration.
DoneDayNumbers doneDayNumbers({
  required int plannedCount,
  required int loggedCount,
  required int? durationSeconds,
}) =>
    DoneDayNumbers(
      exerciseCount: doneDayExerciseCount(
          plannedCount: plannedCount, loggedCount: loggedCount),
      minutes: doneDayMinutes(durationSeconds),
    );

int doneDayExerciseCount({required int plannedCount, required int loggedCount}) =>
    loggedCount > 0 ? loggedCount : (plannedCount < 0 ? 0 : plannedCount);

/// Whole minutes, at least 1 for any recorded time; null for none.
int? doneDayMinutes(int? durationSeconds) {
  if (durationSeconds == null || durationSeconds <= 0) return null;
  final m = (durationSeconds / 60).round();
  return m < 1 ? 1 : m;
}
