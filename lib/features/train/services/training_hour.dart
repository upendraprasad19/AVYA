// The training hour in IST, the usual training hour, and the Home streak
// warning's rule. One function per rule (docs/architecture/athlete-state.md);
// plan docs/plans/athlete-state-as1c1.md, diagnose `c4d704`.
//
// Pure: no Flutter, no Hive. It imports the IST helpers only, so a plain
// `dart` process can load it (the zone probe under
// test/fixtures/training_hour_zone_probe.dart does).
import 'package:icanbefitter/core/utils/ist_date.dart';

/// The IST hour (0-23) of a stored `completed_at`, or null when it is not a
/// readable time.
///
/// An instant (text with `Z` or an offset) is shifted to IST. Text with NO
/// zone is read as written, on every device: it is the wall clock of the
/// device that wrote it (rows from before 2026-07-02 and the backfill
/// migrator's), and converting it through the CURRENT device zone would move
/// the hour when the user travels. A date-only string reads as hour 0. (One
/// edge is not "as written": a wall time inside a daylight-saving gap of the
/// READING device's zone parses to the next valid hour. India has none.)
int? istHourOfCompletion(Object? completedAt) {
  if (completedAt is! String || completedAt.isEmpty) return null;
  final parsed = DateTime.tryParse(completedAt);
  if (parsed == null) return null;
  return parsed.isUtc ? istDateOf(parsed).hour : parsed.hour;
}

/// How many of the newest completion hours the usual hour is read from.
const int kUsualHourSessions = 10;

/// Under this many hours there is no usual hour.
const int kUsualHourMinSessions = 3;

/// The IST hours of the rows of [logsNewestFirst] that have a readable
/// `completed_at`, in the given order.
///
/// Each readable hour is added, and the walk stops once [limit] hours are
/// held, so a [limit] under 1 still gives one hour (as the repository method
/// this replaced did). A row with no readable hour is passed over and does
/// not count against the limit.
List<int> recentCompletionHours(
  Iterable<Map<dynamic, dynamic>> logsNewestFirst, {
  int limit = kUsualHourSessions,
}) {
  final hours = <int>[];
  for (final log in logsNewestFirst) {
    final hour = istHourOfCompletion(log['completed_at']);
    if (hour == null) continue;
    hours.add(hour);
    if (hours.length >= limit) break;
  }
  return hours;
}

/// The usual training hour: the median of [hours], or null under
/// [kUsualHourMinSessions] values.
///
/// Sorted on a copy ([hours] is not changed). Odd count: the middle value.
/// Even count: the mean of the two middle values, rounded (18.5 is 19).
int? usualTrainingHour(List<int> hours) {
  if (hours.length < kUsualHourMinSessions) return null;
  final sorted = [...hours]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid]
      : ((sorted[mid - 1] + sorted[mid]) / 2).round();
}

/// The hour the streak warning assumes when there is no usual hour yet.
const int kStreakWarningDefaultHour = 19;

/// The warning shows this many hours after the usual training hour.
const int kStreakWarningLeadHours = 3;

/// The warning is an evening nudge: never before this hour.
const int kStreakWarningEarliestHour = 18;

/// The latest hour the warning can start from.
const int kStreakWarningLatestHour = 23;

/// From which IST hour the "train now" warning shows: 3 hours after the usual
/// training hour (19 when there is none), never before 18, never after 23.
int streakWarningFromHour(int? usualHour) =>
    ((usualHour ?? kStreakWarningDefaultHour) + kStreakWarningLeadHours)
        .clamp(kStreakWarningEarliestHour, kStreakWarningLatestHour)
        .toInt();

/// Whether the streak warning is due at [currentHour] (an IST hour).
///
/// Never without a streak, on a day that is not a workout day, or once
/// today's workout is done.
bool streakWarningDue({
  required int streakDays,
  required bool isWorkoutDayToday,
  required bool isTodayCompleted,
  required int? usualHour,
  required int currentHour,
}) {
  if (streakDays == 0) return false;
  if (!isWorkoutDayToday) return false;
  if (isTodayCompleted) return false;
  return currentHour >= streakWarningFromHour(usualHour);
}

/// The IST hour now (0-23): the clock of the streak warning's rule.
///
/// The app's wall clock ([nowWall], which follows the test clock) moved to
/// IST. The one clock read of the warning: its two readers (the Home notifier
/// and the banner) call this, so they cannot disagree, and neither holds a
/// clock expression of its own. Not `istNow()`: that helper is kept out of
/// `lib/` outside `ist_date.dart` (OI-494, its value is easy to shift twice).
int istHourNow() => istDateOf(nowWall()).hour;

/// The whole hours left in the day, as the warning shows them: 23 minus
/// [currentHour] (an IST hour), within 0 to 23.
int streakWarningHoursLeft(int currentHour) =>
    (23 - currentHour).clamp(0, 23).toInt();
