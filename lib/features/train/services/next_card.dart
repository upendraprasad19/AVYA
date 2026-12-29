// The words and times of the finish screen's next-workout card (first month
// 1d, plan docs/plans/2026-12-29-first-month-1d-next-card.md). Pure.

import 'package:icanbefitter/core/services/day_swap/day_swap_copy.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';

const _firstChoice = 4 * 60;
const _lastChoice = 22 * 60 + 45;

/// The workout times offered, `HH:MM`, 4:00 AM to 10:45 PM every 15 minutes.
final List<String> nextCardTimeChoices = [
  for (var m = _firstChoice; m <= _lastChoice; m += 15) clockOfMinute(m),
];

/// The choice nearest [clock] (a stored 6:40 reads as 6:45). The stored value
/// is not changed.
String nearestTimeChoice(String clock) {
  final quarter = ((minuteOfClock(clock) + 7) ~/ 15) * 15;
  return clockOfMinute(quarter.clamp(_firstChoice, _lastChoice));
}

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

String nextCardGoodbye(DateTime date, int days) => switch (days) {
      0 => 'See you later today.',
      1 => 'See you tomorrow.',
      _ => 'See you on ${_day(date, days)}.',
    };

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
