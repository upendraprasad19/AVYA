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
