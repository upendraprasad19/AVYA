import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';

/// Status of a single day in Home's weekly calendar strip.
///
/// Moved here from `home_provider.dart` (OI-538 Landing 3a) so the AI coach's
/// snapshot can use the SAME training-day rule as the strip without importing
/// a Home file. `home_provider.dart` re-exports this file.
enum CalendarDayStatus {
  /// Workout is scheduled but not yet done.
  planned,

  /// Workout was completed.
  completed,

  /// Rest day — no workout scheduled.
  rest,

  /// Past day with a planned workout that was not completed.
  missed,

  /// No plan data for this date (outside plan range).
  none,
}

/// The ONE rule that decides how a schedule row is drawn on Home's week strip,
/// and therefore whether the app treats that day as a training day.
///
/// [row] is what `WorkoutScheduleService.getScheduleForDate` returns for the
/// date: null for no row AND for a `moved` / `dropped` row; a row completed
/// early for a later date comes back demoted to `planned`.
///
/// - status `completed` -> completed;
/// - else a non-rest type (`PlanEngineFlags.isRestDayConsideringLogged`) whose
///   status is not `rest`, on a past day that is not today -> missed, whatever
///   the status (`planned`, `pending`, `skipped`, a leftover `paused`): Train's
///   week list draws every past, not-done, non-rest day as missed
///   (`week_rows.dart`), and Landing 1 relied on that for leftover rows;
///   the one exception is a day whose workout can still be finished
///   ([stripDayOf] `heldDay`): it is not past yet;
/// - else a non-rest type with status `planned` -> planned;
/// - else type `rest` OR status `rest` -> rest (a rest hybrid, type `workout`
///   with status `rest`, lands here);
/// - else -> none (no row, or a future / today `pending` / `skipped` row).
CalendarDayStatus calendarDayStatusOf(
  Map<String, dynamic>? row, {
  required bool isPast,
  required bool isToday,
}) {
  final type = row?['type'] as String? ?? 'none';
  final statusStr = row?['status'] as String? ?? 'none';
  if (statusStr == 'completed') return CalendarDayStatus.completed;
  final isTrainingType = !PlanEngineFlags.isRestDayConsideringLogged(type);
  // A past training day that was not done = missed (any status but rest).
  if (isTrainingType && statusStr != 'rest' && isPast && !isToday) {
    return CalendarDayStatus.missed;
  }
  if (isTrainingType && statusStr == 'planned') return CalendarDayStatus.planned;
  if (type == 'rest' || statusStr == 'rest') return CalendarDayStatus.rest;
  return CalendarDayStatus.none;
}

/// A day the strip draws as a training day: done, planned or missed.
/// The coach's `current_plan_summary.weekly_sessions` keeps exactly these days.
bool isStripTrainingDay(CalendarDayStatus status) =>
    status == CalendarDayStatus.completed ||
    status == CalendarDayStatus.planned ||
    status == CalendarDayStatus.missed;

/// "N of M this week": M the days drawn as training days, N those drawn done.
/// The coach snapshot and the finish screen both count with this.
({int done, int planned}) weekTrainingCounts(
        Iterable<CalendarDayStatus> week) =>
    (
      done: week.where((s) => s == CalendarDayStatus.completed).length,
      planned: week.where(isStripTrainingDay).length,
    );

/// One day of Home's week strip: the IST day, the row it was drawn from and
/// its status.
typedef StripDay = ({
  DateTime date,
  Map<String, dynamic>? row,
  CalendarDayStatus status,
  bool isToday,
});

/// The seven days Home's strip draws, Monday to Sunday of [now]'s IST week
/// (OI-538 Landing 3b, N6). [rowFor] is the schedule read
/// (`WorkoutScheduleService.getScheduleForDate`); it is an argument so this
/// file imports no service. `CalendarWeekNotifier` maps these days to its
/// cells and the coach snapshot counts `this_week_workouts` from them, so the
/// two can never disagree on a day.
List<StripDay> stripWeek(
  Map<String, dynamic>? Function(DateTime date) rowFor,
  DateTime now, {
  String? heldDay,
}) {
  final weekStart = mondayOfIst(now);
  return [
    for (int i = 0; i < 7; i++)
      stripDayOf(rowFor, weekStart.add(Duration(days: i)), now,
          heldDay: heldDay),
  ];
}

/// One day of the strip: [date] is an IST midnight as [stripWeek] makes them
/// (`DateTime(y, m, d)`). The water target reads its day through this too, so
/// a day it calls a training day is one the strip draws as such. [heldDay]:
/// `UnfinishedWorkoutStore.heldDay()`, drawn as planned and not as missed
/// (either is a training day).
StripDay stripDayOf(
  Map<String, dynamic>? Function(DateTime date) rowFor,
  DateTime date,
  DateTime now, {
  String? heldDay,
}) {
  final todayDate = istMidnight(now);
  final row = rowFor(date);
  final isToday = date == todayDate;
  return (
    date: date,
    row: row,
    status: calendarDayStatusOf(row,
        isPast: date.isBefore(todayDate) &&
            dayKeyOf(date) != heldDay,
        isToday: isToday),
    isToday: isToday,
  );
}
