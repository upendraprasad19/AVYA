// The words of the finish screen's next-workout card (first month
// 1d, plan docs/plans/2026-12-29-first-month-1d-next-card.md). Pure.

import 'package:icanbefitter/core/services/day_card_recorder.dart'
    show kDayCardDays;
import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';

const _weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday', //
];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Calendar days from [today] to [date] (a clock change never loses one).
int daysAhead(DateTime today, DateTime date) =>
    DateTime.utc(date.year, date.month, date.day)
        .difference(DateTime.utc(today.year, today.month, today.day))
        .inDays;

/// From a week away a bare weekday is ambiguous: the date is added.
String _day(DateTime date, int days) {
  final weekday = _weekdays[date.weekday - 1];
  return days >= 7 ? '$weekday ${date.day} ${_months[date.month - 1]}' : weekday;
}

String nextCardEyebrow(int days) => switch (days) {
      0 => 'NEXT, TODAY',
      1 => 'NEXT, TOMORROW',
      _ => 'NEXT, IN $days DAYS',
    };

String nextCardTitle(String name, DateTime date, int days) =>
    '$name, ${_day(date, days)}';

/// [remindAt] is the minute of the server's reminder that day, null when none
/// can arrive: nothing is promised then, nor for a workout of today (the
/// reminder may be gone already).
String nextCardGoodbye(DateTime date, int days, {int? remindAt}) {
  final day = switch (days) {
    0 => 'See you later today.',
    1 => 'See you tomorrow.',
    _ => 'See you on ${_day(date, days)}.',
  };
  final promise = reminderPromise(days, remindAt);
  return promise == null ? day : '$day $promise';
}

/// None beyond the day cards either: the early message goes by them.
String? reminderPromise(int days, int? remindAt) =>
    days < 1 || days >= kDayCardDays || remindAt == null
        ? null
        : "I'll remind you at ${clockWords(clockOfMinute(remindAt))}.";

/// `Friday 8 Jan`.
String moveDayLabel(DateTime date) =>
    '${_weekdays[date.weekday - 1]} ${date.day} ${_months[date.month - 1]}';

/// The line under the Move day question: which week's rest days, and what the
/// move costs. [currentWeekStart] is the Monday of today's week.
String moveDayCostLine(DayAllowance a, {required String currentWeekStart}) {
  final next = DaySwapRules.addDays(currentWeekStart, 7);
  final (which, free) = a.weekStart == currentWeekStart
      ? ('this week', 'your 1 free move')
      : a.weekStart == next
          ? ('next week', "next week's free move")
          : ('for ${DaySwapCopy.weekRange(a.weekStart)}', "that week's free move");
  final cost = a.limit == 1
      ? free
      : '1 of your ${DaySwapCopy.swaps(a.limit)} '
          '${DaySwapCopy.weekPhrase(a.weekStart, currentWeekStart)}';
  return 'These are your rest days $which. It uses $cost.';
}
