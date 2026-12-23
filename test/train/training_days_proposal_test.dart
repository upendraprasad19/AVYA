// AS5b-2 landing B (plan docs/plans/athlete-state-as5b2-training-days.md, D1
// and D2): when the training-days card is raised, and the order of the
// exchanges, on plain values.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_rules.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/features/train/services/training_days_proposal.dart';
import 'package:icanbefitter/features/train/services/training_pattern.dart';

/// Every set of weekdays (ISO).
final _sets = [
  for (var m = 0; m < 128; m++)
    [
      for (var i = 0; i < 7; i++)
        if ((m >> i) & 1 == 1) i + 1,
    ],
];

TrainingPattern _pattern(
  Map<int, int> done, {
  Map<int, int>? times,
  List<int>? usual,
  FactConfidence confidence = FactConfidence.medium,
  int span = 35,
}) => (
  fromDay: '2026-11-16',
  lastDay: '2026-12-20',
  toDay: '2026-12-21',
  spanDays: span,
  sessions: 15,
  byWeekday: done,
  occurrences: times ?? {for (var d = 1; d <= 7; d++) d: 5},
  usualWeekdays:
      usual ??
            [
              for (final e in done.entries)
                if (2 * e.value >= 5) e.key,
            ]
        ..sort(),
  confidence: confidence,
);

/// Weeks by Monday; each letter one day: s a session, r rest, x completed,
/// m moved, - no row.
ScheduleRowOf _rows(Map<String, String> weeks) {
  final rows = <String, Map<String, dynamic>>{
    for (final MapEntry(key: monday, value: week) in weeks.entries)
      for (var i = 0; i < 7; i++)
        if (week[i] != '-')
          DaySwapRules.addDays(monday, i): {
            'type': week[i] == 'r' ? 'rest' : 'workout',
            'status': switch (week[i]) {
              'r' => 'rest',
              'x' => 'completed',
              'm' => 'moved',
              _ => 'planned',
            },
            'exercises': week[i] == 'r' ? [] : [1],
          },
  };
  return (d) => rows[d];
}

const _mtt = 'ssrsrrr'; // Mon Tue Thu
const _mwf = 'srsrsrr';
final _usual = {1: 5, 3: 5, 5: 4}; // Mon Wed Fri

TrainingDaysProposal? _ask(
  Map<String, String> weeks, {
  TrainingPattern? pattern,
  int perWeek = 3,
  String today = '2026-12-21',
  String? planEnd = '2027-01-10',
}) => trainingDaysProposal(
  pattern: pattern ?? _pattern(_usual),
  daysPerWeek: perWeek,
  today: today,
  planEnd: planEnd,
  rowOf: _rows(weeks),
);

void main() {
  test('nextExchange: every pair of day sets of one size: always a session '
      'with a rest day, at most one per session, the order kept, and done', () {
    var pairs = 0;
    for (final from in _sets) {
      for (final to in _sets) {
        if (from.length != to.length) {
          expect(
            nextExchange([for (var i = 1; i <= 7; i++) from.contains(i)], to),
            isNull,
          );
          continue;
        }
        pairs++;
        // The k-th session carries its number.
        final week = List<int?>.filled(7, null);
        for (var k = 0; k < from.length; k++) {
          week[from[k] - 1] = k;
        }
        var steps = 0;
        while (true) {
          final next = nextExchange([for (final s in week) s != null], to);
          if (next == null) break;
          expect(week[next.from], isNotNull, reason: '$from -> $to');
          expect(week[next.to], isNull, reason: '$from -> $to');
          week[next.to] = week[next.from];
          week[next.from] = null;
          expect(week.nonNulls, [for (var k = 0; k < from.length; k++) k]);
          expect(++steps, lessThanOrEqualTo(from.length));
        }
        expect([
          for (var i = 0; i < 7; i++)
            if (week[i] != null) i + 1,
        ], to);
      }
    }
    expect(pairs, 3432);
  });

  test(
    'raised: the usual days, the plan\'s days from its rows, next Monday',
    () {
      final t = _ask({'2026-12-28': _mtt, '2027-01-04': _mtt})!;
      expect(t.days, [1, 3, 5]);
      expect(t.before, [1, 2, 4]);
      expect(t.fromMonday, '2026-12-28');
      expect(t.weeks, 5);
      expect(t.leavesWeeks, isFalse);
    },
  );

  test('next Monday from any day of the week, a Monday and a Sunday too', () {
    for (var d = 21; d <= 27; d++) {
      expect(
        _ask({'2026-12-28': _mtt}, today: '2026-12-$d')!.fromMonday,
        '2026-12-28',
      );
    }
    expect(
      _ask({
        '2026-12-28': _mtt,
        '2027-01-04': _mtt,
      }, today: '2026-12-28')!.fromMonday,
      '2027-01-04',
    );
  });

  test('no card: the plan is on the days, or no week is left', () {
    expect(_ask({'2026-12-28': _mwf, '2027-01-04': _mwf}), isNull);
    expect(_ask({'2026-12-21': _mtt}), isNull, reason: 'this week only');
    expect(
      _ask({'2026-12-28': _mtt}, planEnd: '2027-01-02'),
      isNull,
      reason: 'the week is not whole',
    );
    expect(_ask({'2026-12-28': _mtt}, planEnd: '2027-01-03'), isNotNull);
    expect(_ask({'2026-12-28': _mtt}, planEnd: null), isNull);
  });

  test('a week half on the days already still counts', () {
    expect(_ask({'2026-12-28': _mwf, '2027-01-04': _mtt})!.before, [1, 2, 4]);
  });

  test('no card: the fact is not usable, has no days, or another number', () {
    final weeks = {'2026-12-28': _mtt};
    for (final c in FactConfidence.values) {
      expect(
        _ask(weeks, pattern: _pattern(_usual, confidence: c)) != null,
        c.usable,
        reason: c.name,
      );
    }
    expect(_ask(weeks, pattern: _pattern(_usual, usual: [])), isNull);
    expect(
      _ask({'2026-12-28': 'rrrrrrr'}, perWeek: 0, pattern: _pattern(const {})),
      isNull,
    );
    expect(_ask(weeks, perWeek: 4), isNull);
    expect(_ask({'2026-12-28': 'sssrsrr'}, perWeek: 4), isNull);
  });

  test('a week is left alone: a row missing, completed or moved, or another '
      'number of sessions (said on the card)', () {
    for (final w in ['ssrsrr-', 'xsrsrrr', 'mssrrrs']) {
      expect(_ask({'2026-12-28': w}), isNull, reason: w);
      final t = _ask({'2026-12-28': w, '2027-01-04': _mtt})!;
      expect(t.leavesWeeks, isFalse, reason: w);
    }
    expect(_ask({'2026-12-28': 'sssrsrr'}), isNull);
    expect(
      _ask({'2026-12-28': _mtt, '2027-01-04': 'sssrsrr'})!.leavesWeeks,
      isTrue,
    );
  });

  test('the margin: a day gained from 3 of 4, a day given up to 1 of 4', () {
    final times = {for (var d = 1; d <= 7; d++) d: 8};
    TrainingDaysProposal? ask(int wed, int tue) => _ask(
      {'2026-12-28': _mtt},
      pattern: _pattern(
        {1: 8, 2: tue, 3: wed, 5: 8},
        times: times,
        usual: [1, 3, 5],
      ),
    );
    expect(ask(6, 2), isNotNull);
    expect(ask(5, 2), isNull);
    expect(ask(6, 3), isNull);
    // A day kept needs no margin: Monday is usual at half its times.
    expect(
      _ask({
        '2026-12-28': _mtt,
      }, pattern: _pattern({1: 4, 3: 8, 5: 8}, times: times, usual: [1, 3, 5])),
      isNotNull,
    );
    // A usual day of neither list changes nothing.
    expect(
      _ask(
        {'2026-12-28': _mtt},
        pattern: _pattern(
          {1: 8, 3: 8, 5: 8, 6: 4},
          times: times,
          usual: [1, 3, 5],
        ),
      ),
      isNotNull,
    );
  });

  test(
    'the margin holds for every week that would move, not only the first',
    () {
      final times = {for (var d = 1; d <= 7; d++) d: 8};
      // Wednesday 5 of 8 times: usual, but no reason to give a week up for.
      final p = _pattern({1: 8, 3: 5, 5: 8}, times: times, usual: [1, 3, 5]);
      expect(_ask({'2026-12-28': 'srssrrr'}, pattern: p)!.before, [1, 3, 4]);
      expect(
        _ask({'2026-12-28': 'srssrrr', '2027-01-04': _mtt}, pattern: p),
        isNull,
      );
    },
  );

  test('the first week that differs gives the Monday and the days; the weeks '
      'spoken of round up', () {
    final t = _ask({
      '2026-12-28': _mwf,
      '2027-01-04': _mtt,
    }, pattern: _pattern(_usual, span: 36))!;
    expect(t.fromMonday, '2027-01-04');
    expect(t.weeks, 6);
    expect(
      _ask({'2026-12-28': 'sssrsrr', '2027-01-04': _mtt})!.leavesWeeks,
      isFalse,
      reason: 'before the first week that moves',
    );
  });

  test('trainingPattern counts how often each weekday came by', () {
    // Mon 2026-12-07 to Fri 2026-12-18; today is Sun 2026-12-20, not over.
    final p = trainingPattern([
      '2026-12-07',
      '2026-12-09',
      '2026-12-18',
    ], '2026-12-20');
    expect(p.occurrences, {1: 2, 2: 2, 3: 2, 4: 2, 5: 2, 6: 2, 7: 1});
    expect(p.byWeekday, {1: 1, 3: 1, 5: 1});
  });
}
