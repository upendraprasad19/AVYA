// AS5a-1a (docs/plans/athlete-state-as5a1a-next-load-rule.md, T1): the load
// rule of next_load.dart as literal cases. That the move changed no plan
// weight is next_load_resolver_parity_test.dart.

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/next_load.dart';

final _d = DateTime(2026, 7, 10);
LoggedTopSet _s(double w, int reps, [int daysBack = 0, int hour = 0]) =>
    LoggedTopSet(
        date: DateTime(_d.year, _d.month, _d.day - daysBack, hour),
        weight: w,
        reps: reps);

double _next(
  LoggedTopSet last, {
  String name = 'Bench Press',
  List<LoggedTopSet>? sessions,
  String? range = '8-12',
  bool beginner = false,
  bool needsReps = false,
  bool graded = true,
  double decay = 1.0,
}) =>
    _ask(last,
            name: name,
            sessions: sessions,
            range: range,
            beginner: beginner,
            needsReps: needsReps,
            graded: graded,
            decay: decay)
        .weight;

NextLoad _ask(
  LoggedTopSet last, {
  String name = 'Bench Press',
  List<LoggedTopSet>? sessions,
  String? range = '8-12',
  bool beginner = false,
  bool needsReps = false,
  bool graded = true,
  double decay = 1.0,
}) =>
    nextLoad(
        exerciseName: name,
        last: last,
        sessions: sessions ?? [last],
        repRange: range,
        beginnerLinear: beginner,
        beginnerNeedsReps: needsReps,
        graded: graded,
        decayFactor: decay);

/// [reps] in the first heaviest set, [low] the fewest of them, [asked] planned.
NextLoad _askedOf(double w, int reps, int? low, int? asked,
        {String name = 'Bench Press',
        String? range = '8-12',
        bool beginner = false,
        bool graded = true,
        double decay = 1.0}) =>
    nextLoad(
        exerciseName: name,
        last: LoggedTopSet(date: _d, weight: w, reps: reps, lowReps: low),
        sessions: [LoggedTopSet(date: _d, weight: w, reps: reps, lowReps: low)],
        repRange: range,
        beginnerLinear: beginner,
        beginnerNeedsReps: true,
        graded: graded,
        decayFactor: decay,
        askedReps: asked);

LoggedTopSet? _top(Map log) => topSetOf(log, _d);

void main() {
  group("the plan's own reps (OI-730)", () {
    const progress = NextLoadStep.progress, hold = NextLoadStep.hold;

    test('asked 10 of 8-12 and done: a small step', () {
      expect(_askedOf(20, 10, 10, 10), (weight: 22.0, step: progress));
      expect(_askedOf(20, 11, 10, 10), (weight: 22.0, step: progress));
      expect(_askedOf(20, 10, 10, null), (weight: 20.0, step: hold));
    });

    test('every set at the heaviest weight has to reach them', () {
      expect(_askedOf(20, 10, 9, 10), (weight: 20.0, step: hold));
      expect(_askedOf(20, 10, null, 10), (weight: 20.0, step: hold),
          reason: 'a row without its sets');
    });

    test('the step: 10% up to a half kilo, never more than the full one', () {
      double after(double w, [String name = 'Bench Press']) =>
          _askedOf(w, 10, 10, 10, name: name).weight;
      expect(after(4), 4.5);
      expect(after(5), 5.5);
      expect(after(5.5), 6.5);
      expect(after(24), 26.5);
      expect(after(60), 62.5);
      expect(after(40, 'Back Squat'), 42.5);
      expect(after(50, 'Back Squat'), 55);
      expect(after(60, 'Back Squat'), 65);
    });

    test('the bar stays inside the range', () {
      expect(_askedOf(20, 8, 8, 6), (weight: 22.0, step: progress));
      expect(_askedOf(20, 7, 7, 6).step, hold, reason: 'below lo');
      expect(_askedOf(20, 11, 11, 15).step, hold, reason: 'below hi');
      expect(_askedOf(20, 5, 5, 4, range: null).step, progress);
      expect(_askedOf(20, 4, 4, 3, range: null).step, NextLoadStep.backOff);
      expect(_askedOf(20, 9, 9, 12, range: null).step, hold);
      expect(_askedOf(20, 9, 9, 9, range: null).step, progress);
    });

    test('the top of the range keeps the full step', () {
      expect(_askedOf(20, 12, 10, 10), (weight: 22.5, step: progress));
      expect(_askedOf(20, 10, 10, 10, range: null).weight, 22.5);
    });

    test('after a gap the step starts from the lowered weight', () {
      expect(_askedOf(40, 10, 10, 10, decay: 0.5).weight, 22);
    });

    test('not the fixed rule, and not the beginner rule', () {
      expect(_askedOf(20, 9, 9, 9, graded: false).weight, 20);
      expect(_askedOf(20, 8, 8, 8, beginner: true).weight, 22.5);
      expect(_askedOf(20, 7, 7, 6, beginner: true).weight, 20);
    });

    test('the ceiling holds', () {
      expect(_askedOf(1, 5, 5, 5, range: '5-8').weight, 1.2,
          reason: '1 kg x (1 + 5/30), not 1.5');
    });

    test('topSetOf reads the fewest reps at the heaviest weight', () {
      LoggedTopSet? of(List<(num, int)> sets) => _top({
            'sets': [
              for (final (w, r) in sets) {'weight_kg': w, 'reps': r}
            ]
          });
      expect(of([(20, 12), (30, 10), (30, 8), (30, 9), (25, 3)])!.lowReps, 8);
      expect(of([(20, 3), (30, 10)])!.lowReps, 10);
      expect(of([(30, 8), (30, 10)])!.reps, 8, reason: 'the first one, as ever');
      expect(_top({'weight_kg': 30, 'reps_completed': 30})!.lowReps, isNull);
    });
  });

  group('the range rule', () {
    test('the top of the range adds 2.5 kg, 5 kg on a lower-body lift', () {
      expect(_next(_s(60, 12)), 62.5);
      expect(_next(_s(60, 14)), 62.5);
      expect(_next(_s(60, 12), name: 'Back Squat'), 65);
      expect(_next(_s(60, 12), name: 'Leg Raise'), 65,
          reason: 'the keyword is all it reads');
    });

    test('a light lower-body lift steps 2.5 kg, from 50 kg on 5', () {
      for (final (kg, next) in [(10, 12.5), (49.5, 52), (50, 55), (80, 85)]) {
        for (final (range, reps, beginner) in [
          ('8-12', 12, false), ('8-12', 8, true), (null, 10, false), //
        ]) {
          expect(
              _next(_s(kg.toDouble(), reps),
                  name: 'Dumbbell Lunge', range: range, beginner: beginner),
              next,
              reason: '$kg, $range, $reps');
        }
      }
      expect(_next(_s(60, 12), name: 'Back Squat', decay: 0.825), 52,
          reason: 'the weight it starts from: 49.5 after a gap');
      expect(_next(_s(10, 12), name: 'Dumbbell Lunge', graded: false), 14,
          reason: 'the old fixed rule keeps 5, capped at the one-rep max');
    });

    test('inside the range holds, both ends checked', () {
      expect(_next(_s(60, 11)), 60);
      expect(_next(_s(60, 8)), 60);
      expect(_next(_s(60, 5), range: '5-5'), 62.5, reason: 'lo == hi');
    });

    test('one day below the range holds; two days in a row back off', () {
      expect(_next(_s(60, 7)), 60);
      expect(_next(_s(60, 7), sessions: [_s(60, 7), _s(60, 7, 3)]), 58.8,
          reason: '58.75 to one decimal');
      expect(
          _next(_s(60, 7),
              name: 'Back Squat', sessions: [_s(60, 7), _s(60, 7, 3)]),
          57.5);
      expect(_next(_s(60, 7), sessions: [_s(60, 7), _s(60, 8, 3)]), 60);
      expect(_next(_s(60, 0), sessions: [_s(60, 0)]), 60);
    });

    test('the last two DAYS count: same-day rows are one, any order', () {
      expect(_next(_s(60, 7), sessions: [_s(60, 7), _s(57.5, 6, 0, 18)]), 60,
          reason: 'one day logged twice');
      expect(
          _next(_s(60, 7), sessions: [_s(50, 12, 9), _s(60, 7, 3), _s(60, 7)]),
          58.8,
          reason: 'the good day nine days back is not one of the two');
      expect(
          _next(_s(60, 7), sessions: [_s(60, 7, 9), _s(60, 9, 3), _s(60, 7)]),
          60,
          reason: 'the bad day nine days back is not one of the two');
      expect(
          _next(_s(60, 7), sessions: [_s(60, 7), _s(55, 5, 3), _s(62.5, 9, 3)]),
          60,
          reason: "a day is its heaviest row's reps");
    });

    test('no usable range is the fixed 10 / 5 rule', () {
      for (final range in [null, '5', '12-8', 'AMRAP', '30s', '0-5']) {
        expect(_next(_s(60, 10), range: range), 62.5, reason: '$range');
        expect(_next(_s(60, 9), range: range), 60, reason: '$range');
        expect(_next(_s(60, 5), range: range), 60, reason: '$range');
        expect(_next(_s(60, 4), range: range), 58.8, reason: '$range');
      }
      expect(_next(_s(60, 7), range: ' 8 - 12 '), 60);
    });
  });

  test('graded off ignores the range and the beginner window', () {
    expect(_next(_s(60, 10), graded: false), 62.5);
    expect(_next(_s(60, 9), graded: false, beginner: true), 60);
    expect(_next(_s(60, 4), graded: false), 58.8);
    expect(_next(_s(60, 4), graded: false, name: 'Back Squat'), 57.5);
  });

  test('a beginner always adds weight', () {
    expect(_next(_s(60, 9), beginner: true), 62.5);
    expect(_next(_s(60, 6), beginner: true, name: 'Back Squat'), 65);
  });

  test('AS5a-1b: a beginner who must reach the range first, else holds', () {
    double at(int reps, {String? range = '8-12'}) => _next(_s(60, reps),
        beginner: true,
        needsReps: true,
        range: range,
        sessions: [_s(60, reps), _s(60, reps, 3)]);
    expect(at(7), 60, reason: 'two days below: no back-off either');
    expect(at(8), 62.5);
    expect(at(4, range: null), 60);
    expect(at(5, range: null), 62.5);
    expect(_next(_s(60, 9), needsReps: true), 60, reason: 'not a beginner');
    expect(_next(_s(60, 4), needsReps: true, beginner: true, graded: false),
        58.8);
  });

  test('AS5a-1b: the step is the branch that ran, not the weight', () {
    const p = NextLoadStep.progress, h = NextLoadStep.hold;
    const b = NextLoadStep.backOff;
    expect(_ask(_s(60, 12)).step, p);
    expect(_ask(_s(60, 9)).step, h);
    expect(_ask(_s(60, 7)).step, h);
    expect(_ask(_s(60, 7), sessions: [_s(60, 7), _s(60, 7, 3)]).step, b);
    expect(_ask(_s(1, 7), sessions: [_s(1, 7), _s(1, 7, 3)]),
        (weight: 1.0, step: b),
        reason: 'floored at the base, still a back-off');
    expect(_ask(_s(60, 0), beginner: true), (weight: 60.0, step: p),
        reason: 'capped at the old weight, still progress');
    expect(_ask(_s(60, 12), decay: 0.5), (weight: 32.5, step: p));
    expect(_ask(_s(22.25, 9)), (weight: 22.3, step: h),
        reason: 'rounding up is not progress');
    expect(_ask(_s(60, 7), beginner: true, needsReps: true).step, h);
    expect(_ask(_s(60, 10), range: null).step, p);
    expect(_ask(_s(60, 9), range: null).step, h);
    expect(_ask(_s(60, 4), range: null).step, b);
  });

  test('a back-off never reaches zero: it stays at the start', () {
    final bad = [_s(2.5, 3), _s(2.5, 3, 3)];
    expect(_next(bad.first, sessions: bad), 1.3, reason: '1.25');
    expect(_next(bad.first, sessions: bad, name: 'Back Squat'), 2.5);
    expect(_next(bad.first, sessions: bad, name: 'Back Squat', decay: 0.5), 1.3,
        reason: 'the decayed start, not the logged weight');
  });

  test('never above the estimated one-rep max of the logged weight', () {
    expect(_next(_s(5, 12)), 7, reason: '5 x (1 + 12/30)');
    expect(_next(_s(100, 1), beginner: true, name: 'Back Squat'), 103.3);
    expect(_next(_s(100, 0), beginner: true), 100, reason: 'no reps, no room');
    expect(_next(_s(5, 12), decay: 0.925), 7,
        reason: '4.625 + 2.5 = 7.125, capped from 5 kg and not from 4.625');
  });

  test('the decay scales the start, then the rule adds to it', () {
    expect(_next(_s(60, 12), decay: 0.925), 58);
    expect(_next(_s(60, 9), decay: 0.5), 30);
  });

  group('topSetOf', () {
    test('a weight that is no number is no set', () {
      for (final bad in ['NaN', 'Infinity', double.nan, double.infinity]) {
        final top = _top({
          'weight_kg': 60,
          'reps_completed': 24,
          'sets': [
            {'weight_kg': bad, 'reps': 10},
            {'weight_kg': 50, 'reps': 8},
          ],
        });
        expect((top?.weight, top?.reps), (50, 8), reason: '$bad');
        expect(_top({'weight_kg': bad, 'reps_completed': 8}), isNull);
      }
    });

    test('the heaviest set with its own reps, first of equals', () {
      final t = _top({
        'sets': [
          {'weight_kg': 20, 'reps_completed': 12},
          {'weight_kg': '60', 'reps_completed': '6'},
          {'weight_kg': 60.0, 'reps_completed': 9},
          'junk',
        ],
      })!;
      expect((t.weight, t.reps, t.date), (60, 6, _d));
    });

    test('reps_completed wins over reps; neither is 0', () {
      expect(
          _top({
            'sets': [
              {'weight_kg': 60, 'reps_completed': 7, 'reps': 9}
            ]
          })!
              .reps,
          7);
      expect(
          _top({
            'sets': [
              {'weight_kg': 60, 'reps': 9}
            ]
          })!
              .reps,
          9);
      expect(
          _top({
            'sets': [
              {'weight_kg': 60}
            ]
          })!
              .reps,
          0);
    });

    test('no usable set falls back to the row; no weight is null', () {
      final t = _top({'weight_kg': 50, 'reps_completed': 24.0})!;
      expect((t.weight, t.reps), (50, 24));
      expect(_top({'weight_kg': 50, 'reps_completed': 11.6})!.reps, 12,
          reason: 'a stored fraction rounds, it is not cut');
      expect(_top({'weight_kg': 0, 'sets': <dynamic>[]}), isNull);
      expect(_top({'weight_kg': -5}), isNull);
      expect(_top(const {}), isNull);
    });

    test('a type without a load has no top set', () {
      Map row(String? type) => {
            'logging_type': type,
            'weight_kg': 40,
            'sets': [
              {'weight_kg': 40, 'reps': 9}
            ]
          };
      for (final t in [
        'bodyweight_reps', 'timed', 'cardio', 'distance', 'reps_only', //
      ]) {
        expect(_top(row(t)), isNull, reason: t);
      }
      for (final t in ['weight_reps', 'weighted_bodyweight', null]) {
        expect(_top(row(t))!.weight, 40, reason: '$t');
      }
    });
  });

  test('a hold is always below the top, so one more rep never passes it', () {
    // The TRY line asks top reps + 1 on a hold, with no cap of its own.
    for (final (range, hi) in [
      ('8-12', 12), ('5-5', 5), ('12-20', 20), (null, 10), ('AMRAP', 10), //
    ]) {
      for (final graded in [true, false]) {
        for (final beginner in [true, false]) {
          for (var reps = 0; reps <= 25; reps++) {
            final step = _ask(_s(60, reps),
                    range: range,
                    beginner: beginner && graded,
                    needsReps: true,
                    graded: graded)
                .step;
            if (step != NextLoadStep.hold) continue;
            expect(reps, lessThan(graded ? hi : 10),
                reason: '$range graded=$graded beginner=$beginner');
          }
        }
      }
    }
  });

  test('beginnerLinearOf: a beginner for 119 days, not 120', () {
    final now = DateTime.utc(2026, 7, 13, 12);
    bool at(Object? exp, Object? onboarded) => beginnerLinearOf(
        {'fitness_experience': exp, 'onboarding_completed_at': onboarded}, now);
    String ago(int d) => now.subtract(Duration(days: d)).toIso8601String();
    expect(at('beginner', ago(0)), isTrue);
    expect(at('beginner', ago(119)), isTrue);
    expect(at('beginner', ago(120)), isFalse);
    expect(at('beginner', ago(-5)), isTrue, reason: 'as before the move');
    expect(at('Beginner', ago(1)), isFalse);
    expect(at('intermediate', ago(1)), isFalse);
    expect(at('beginner', null), isFalse);
    expect(at('beginner', 'soon'), isFalse);
    expect(at(null, ago(1)), isFalse);
    expect(beginnerLinearOf(null, now), isFalse);
    expect(() => at(7, ago(1)), throwsA(isA<TypeError>()),
        reason: 'the resolver catches it');
  });
}
