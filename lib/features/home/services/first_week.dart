// What a new account's first week shows (first month 4, plan
// docs/plans/2026-12-29-first-month-4-first-week.md). Pure: IST dates as
// `YYYY-MM-DD`.

import 'package:icanbefitter/core/services/first_week_store.dart';

/// A question Home asks once in a sheet.
enum FirstWeekAsk { startToday, time }

/// The list goes the day after its last step.
bool firstWeekListShown(Map<String, String> marks, String today) {
  final done = marks[FirstWeekMark.allDone];
  return inFirstWeek(marks, today) &&
      (done == null || done.compareTo(today) >= 0);
}

/// The question that is open. [firstWorkout] is the day of the next planned
/// workout, [canMove] whether it can move to today.
FirstWeekAsk? firstWeekAsk({
  required Map<String, String> marks,
  required String today,
  required bool hasTime,
  required bool trained,
  required String? firstWorkout,
  required bool canMove,
}) {
  if (!inFirstWeek(marks, today) || trained || firstWorkout == null) return null;
  // Only on the day of the sign-up, and before the time.
  final timeOpen = !marks.containsKey(FirstWeekMark.timeAsked);
  if (marks[FirstWeekMark.started] == today &&
      timeOpen &&
      !marks.containsKey(FirstWeekMark.restAsked) &&
      canMove) {
    return FirstWeekAsk.startToday;
  }
  return timeOpen && !hasTime ? FirstWeekAsk.time : null;
}
