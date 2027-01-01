// OI-538 Landing 4e-ii-a2-i: a GOLDEN of Nutrition History's monthly weight
// change (monthlyRows -> weightFor), captured on main 00c72aec3 BEFORE the rule
// moved to lib/core/utils/weight_change.dart. Every branch of weightFor and
// weighIns is here: an anchor several months back ("since <month>"), the anchor
// in the month right before (no note), a year-qualified note, a folded year row,
// same-day duplicates (the last wins), a date longer than ten characters, an
// unparseable and a non-calendar date (dropped), one weigh-in with no anchor
// (null), none inside (null), two inside with no anchor ("within").
// The refactor must keep these bytes.
//
// Run: TZ=Asia/Kolkata flutter test test/features/nutrition/weight_change_golden_test.dart
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart';

const DayTarget _t =
    (calories: 2000, protein: 100, carbs: 250, fat: 60, assumed: false);

List<JudgedDay> _days(String from, String to) {
  final start = parseDayKey(from)!;
  final n = parseDayKey(to)!.difference(start).inDays + 1;
  return judgeDays([
    for (var i = 0; i < n; i++)
      NutritionDay(
          date: dayKeyOf(start.add(Duration(days: i))),
          logged: true,
          calories: 2000,
          protein: 100),
  ], (_) => _t, to);
}

String _row(MonthRow r) =>
    '${r.key}|${r.label}|${r.weightChange?.toStringAsFixed(6)}|${r.weightNote}'
    '|${weightChangeText(r.weightChange)}';

List<String> _rows(List<MonthRow> rows) => [
      for (final r in rows) ...[
        _row(r),
        for (final m in r.months) '  ${_row(m)}',
      ],
    ];

void main() {
  test('weight change over 14 months, every branch (golden)', () {
    final rows = monthlyRows(_days('2025-03-01', '2026-04-30'), const [
      ('2024-12-10', 90.0), // before every month: the folded year's anchor
      ('2025-03-05', 85.0),
      ('2025-03-05T10:00:00', 84.0), // same day, longer key: the last wins
      ('garbage-date', 70.0), // dropped
      ('2025-02-30', 60.0), // not a calendar day: dropped
      ('2025-06-10', 83.0),
      ('2025-11-15', 82.0), // anchor Jun: "since Jun"
      ('2025-12-03', 81.5), // anchor in the month right before: no note
      ('2026-02-10', 80.0), // anchor Dec 2025: year-qualified note
      ('2026-03-02', 79.0),
      ('2026-03-20', 78.6),
    ], '2026-04-30');
    expect(_rows(rows), _golden14);
  });

  test('first weigh-ins: one inside and no anchor is null, two inside is "within"',
      () {
    final rows = monthlyRows(_days('2026-01-01', '2026-03-31'), const [
      ('2026-01-20', 80.0), // Jan: one inside, no anchor
      ('2026-03-03', 79.2),
      ('2026-03-28', 78.9),
    ], '2026-03-31');
    expect(_rows(rows), _goldenFirst);
  });

  test('two inside and no anchor: "within <month>"', () {
    final rows = monthlyRows(_days('2026-02-01', '2026-03-31'), const [
      ('2026-03-03', 79.2),
      ('2026-03-28', 78.9),
    ], '2026-03-31');
    expect(_rows(rows), _goldenWithin);
  });

  test('a folded year row with no anchor reads "within <year label>"; a January '
      'row whose anchor is in December has no note (the year wraps)', () {
    final rows = monthlyRows(_days('2025-01-01', '2026-02-28'), const [
      ('2025-02-10', 88.0), // first weigh-in: the folded 2025 row has no anchor
      ('2025-07-15', 86.5),
      ('2025-12-20', 85.0),
      ('2026-01-12', 84.2), // anchor 2025-12-20: the month right before
    ], '2026-02-28');
    expect(_rows(rows), _goldenYearWithin);
  });

  test('no weigh-ins at all', () {
    final rows = monthlyRows(_days('2026-02-01', '2026-03-31'), const [], '2026-03-31');
    expect(_rows(rows), _goldenNone);
  });
}

// Captured on main 00c72aec3 (before the refactor) and checked by hand against
// weightFor's branches.
const _golden14 = <String>[
  '2026-04|Apr 2026 (so far)|null|null|—',
  '2026-03|Mar 2026|-1.400000|null|−1.4 kg',
  '2026-02|Feb 2026|-1.500000|since Dec 2025|−1.5 kg',
  '2026-01|Jan 2026|null|null|—',
  '2025-12|Dec 2025|-0.500000|null|−0.5 kg',
  '2025-11|Nov 2025|-1.000000|since Jun|−1.0 kg',
  '2025|Mar-Oct 2025|-7.000000|since Dec 2024|−7.0 kg',
  '  2025-10|Oct 2025|null|null|—',
  '  2025-09|Sep 2025|null|null|—',
  '  2025-08|Aug 2025|null|null|—',
  '  2025-07|Jul 2025|null|null|—',
  '  2025-06|Jun 2025|-1.000000|since Mar|−1.0 kg',
  '  2025-05|May 2025|null|null|—',
  '  2025-04|Apr 2025|null|null|—',
  '  2025-03|Mar 2025|-6.000000|since Dec 2024|−6.0 kg',
];
const _goldenFirst = <String>[
  '2026-03|Mar (so far)|-1.100000|since Jan|−1.1 kg',
  '2026-02|Feb|null|null|—',
  '2026-01|Jan|null|null|—',
];
const _goldenWithin = <String>[
  '2026-03|Mar (so far)|-0.300000|within Mar|−0.3 kg',
  '2026-02|Feb|null|null|—',
];
const _goldenYearWithin = <String>[
  '2026-02|Feb 2026 (so far)|null|null|—',
  '2026-01|Jan 2026|-0.800000|null|−0.8 kg',
  '2025-12|Dec 2025|-1.500000|since Jul|−1.5 kg',
  '2025-11|Nov 2025|null|null|—',
  '2025-10|Oct 2025|null|null|—',
  '2025-09|Sep 2025|null|null|—',
  '2025|Jan-Aug 2025|-1.500000|within Jan-Aug 2025|−1.5 kg',
  '  2025-08|Aug 2025|null|null|—',
  '  2025-07|Jul 2025|-1.500000|since Feb|−1.5 kg',
  '  2025-06|Jun 2025|null|null|—',
  '  2025-05|May 2025|null|null|—',
  '  2025-04|Apr 2025|null|null|—',
  '  2025-03|Mar 2025|null|null|—',
  '  2025-02|Feb 2025|null|null|—',
  '  2025-01|Jan 2025|null|null|—',
];
const _goldenNone = <String>[
  '2026-03|Mar (so far)|null|null|—',
  '2026-02|Feb|null|null|—',
];
