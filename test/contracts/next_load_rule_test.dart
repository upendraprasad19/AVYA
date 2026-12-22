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
  bool graded = true,
  double decay = 1.0,
}) =>
    nextLoad(
        exerciseName: name,
        last: last,
        sessions: sessions ?? [last],
        repRange: range,
        beginnerLinear: beginner,
        graded: graded,
        decayFactor: decay);

LoggedTopSet? _top(Map log) => topSetOf(log, _d);

void main() {
  group('the range rule', () {
    test('the top of the range adds 2.5 kg, 5 kg on a lower-body lift', () {
      expect(_next(_s(60, 12)), 62.5);
      expect(_next(_s(60, 14)), 62.5);
      expect(_next(_s(60, 12), name: 'Back Squat'), 65);
      expect(_next(_s(60, 12), name: 'Leg Raise'), 65,
          reason: 'the keyword is all it reads');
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
