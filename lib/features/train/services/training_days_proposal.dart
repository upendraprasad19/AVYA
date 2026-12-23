// AS5b-2 landing B (plan docs/plans/athlete-state-as5b2-training-days.md, D1
// and D2): T1, train on the weekdays you really train. PURE: when the card is
// raised, which weeks it is about, and the next exchange of two days on the
// way there. The writes: training_days_mover.dart.

import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';

import 'training_pattern.dart';

/// Reads the schedule row of an IST date.
typedef ScheduleRowOf = Map<String, dynamic>? Function(String date);

/// What the card proposes. Weekdays are ISO (1 = Monday), ascending.
typedef TrainingDaysProposal = ({
  /// The days the sessions move to: the user's usual ones.
  List<int> days,

  /// The days of the first week that differs, as its rows say.
  List<int> before,

  /// The Monday the first week starts on (an IST date).
  String fromMonday,

  /// The weeks the pattern was read from.
  int weeks,

  /// A coming week has another number of sessions and stays as it is.
  bool leavesWeeks,
});

/// The whole weeks from [fromMonday] to [planEnd] (IST dates).
List<List<String>> _weeks(String fromMonday, String planEnd) => [
  for (
    var m = fromMonday;
    DaySwapRules.addDays(m, 6).compareTo(planEnd) <= 0;
    m = DaySwapRules.addDays(m, 7)
  )
    DaySwapRules.weekDates(m),
];

/// Which days of the week [dates] hold a session, Monday first; null when the
/// week cannot be moved: a row is missing, or is neither planned nor rest.
List<bool>? sessionsOf(List<String> dates, ScheduleRowOf rowOf) {
  final out = <bool>[];
  for (final d in dates) {
    final row = rowOf(d);
    if (row == null || !DaySwapRules.movableStatuses.contains(row['status'])) {
      return null;
    }
    out.add(!DaySwapRules.isRest(row));
  }
  return out;
}

List<int> _isoDays(List<bool> sessions) => [
  for (var i = 0; i < 7; i++)
    if (sessions[i]) i + 1,
];

/// The weeks from [fromMonday] to [planEnd] that an accept moves: whole, every
/// row planned or rest, with [count] sessions.
List<List<String>> movableWeeks({
  required String fromMonday,
  required String planEnd,
  required int count,
  required ScheduleRowOf rowOf,
}) => [
  for (final w in _weeks(fromMonday, planEnd))
    if (sessionsOf(w, rowOf) case final s?)
      if (_isoDays(s).length == count) w,
];

/// The next two weekdays (0 = Monday) to exchange so that the k-th session
/// stands on the k-th of [days] (ISO, ascending), or null when it does. The
/// last session that must go later, else the first that must go earlier: its
/// target is then a rest day, the order of the sessions never changes, and a
/// run that stops anywhere can be taken up again from the rows alone.
({int from, int to})? nextExchange(List<bool> sessions, List<int> days) {
  final at = _isoDays(sessions);
  if (at.length != days.length) return null;
  for (var k = at.length - 1; k >= 0; k--) {
    if (at[k] < days[k]) return (from: at[k] - 1, to: days[k] - 1);
  }
  for (var k = 0; k < at.length; k++) {
    if (at[k] > days[k]) return (from: at[k] - 1, to: days[k] - 1);
  }
  return null;
}

/// The card's content, or null when nothing is to be proposed.
///
/// The fact is usable and names as many days as the plan has; every day gained
/// was trained on at least three of four times, every day given up at most one
/// of four (a changing week must not flip the card back and forth); and at
/// least one week from next Monday can be moved and differs. What the plan
/// uses is read from the rows, never from a stored choice.
TrainingDaysProposal? trainingDaysProposal({
  required TrainingPattern pattern,
  required int daysPerWeek,
  required String today,
  required String? planEnd,
  required ScheduleRowOf rowOf,
}) {
  final days = pattern.usualWeekdays;
  if (planEnd == null ||
      !pattern.confidence.usable ||
      days.length != daysPerWeek) {
    return null;
  }
  final from = DaySwapRules.addDays(DaySwapRules.mondayOf(today), 7);
  List<int>? before;
  for (final w in movableWeeks(
    fromMonday: from,
    planEnd: planEnd,
    count: days.length,
    rowOf: rowOf,
  )) {
    final s = sessionsOf(w, rowOf)!;
    if (nextExchange(s, days) == null) continue;
    before = _isoDays(s);
    break;
  }
  if (before == null) return null;

  for (var d = DateTime.monday; d <= DateTime.sunday; d++) {
    final gained = days.contains(d) && !before.contains(d);
    final lost = before.contains(d) && !days.contains(d);
    final done = 4 * (pattern.byWeekday[d] ?? 0);
    final times = pattern.occurrences[d] ?? 0;
    if (gained && done < 3 * times || lost && done > times) return null;
  }
  return (
    days: days,
    before: before,
    fromMonday: from,
    weeks: (pattern.spanDays / 7).ceil(),
    leavesWeeks: _weeks(from, planEnd).any((w) {
      final s = sessionsOf(w, rowOf);
      return s != null && _isoDays(s).length != days.length;
    }),
  );
}
