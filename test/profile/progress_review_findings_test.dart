// AS6e-1a (plan docs/plans/athlete-state-as6e1a-review-findings.md): from a
// user's own rows to the request for a Progress Review, through the real facts.
// The requests are the ones the server's test sends through its real parser:
// supabase/functions/_shared/testdata/progress_review_requests.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/utils/e1rm.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history.dart';
import 'package:icanbefitter/features/nutrition/services/nutrition_history_views.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/goal_forecast_view.dart';
import 'package:icanbefitter/features/profile/services/progress_review_findings.dart';
import 'package:icanbefitter/features/train/services/training_pattern.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress.dart';

const _today = '2026-12-24'; // a Thursday
String _ago(int n) =>
    dayKeyOf(parseDayKey(_today)!.subtract(Duration(days: n)));

/// What one user has on the phone.
class _User {
  _User({
    this.goal = 'lose_fat',
    this.target = 72,
    this.gender = 'male',
    this.profile = const {},
    this.kg = const {},
    this.sessions = const [],
    this.lifts = const {},
    this.food = const {},
    this.historyDays = 28,
    this.proteinTarget = 120,
    this.sleep,
    this.steps,
  });

  final String goal;
  final double target;
  final String gender;
  final Map<String, dynamic> profile;

  /// Days ago to kg.
  final Map<int, double> kg;

  /// Days ago.
  final List<int> sessions;

  /// Name to (days ago to weight and reps).
  final Map<String, Map<int, (double, int)>> lifts;

  /// Days ago to slot to (kcal, protein).
  final Map<int, Map<String, (double, double)>> food;
  final int historyDays;
  final double proteinTarget;
  final (int, int)? sleep;
  final (int, int)? steps;

  Map<String, dynamic> get stored => {
        'primary_goal': goal,
        'target_weight_kg': target,
        'current_weight_kg': 80.0,
        'height_cm': 178,
        'date_of_birth': '1996-05-01',
        'gender': gender,
        'pace_preference': 'balanced',
        ...profile,
      };

  List<(String, double)> get ins => [
        for (final n in kg.keys.toList()..sort((a, b) => b - a))
          (_ago(n), kg[n]!),
      ];

  List<JudgedDay> get days => judgeDays([
        for (var n = historyDays; n >= 0; n--)
          () {
            final meals = food[n] ?? const {};
            return NutritionDay(
              date: _ago(n),
              logged: meals.isNotEmpty,
              calories: meals.values.fold(0, (s, m) => s + m.$1),
              protein: meals.values.fold(0, (s, m) => s + m.$2),
              proteinBySlot: {for (final e in meals.entries) e.key: e.value.$2},
              mealSlots: meals.keys.toSet(),
            );
          }(),
      ], (_) => (
          calories: 2000.0, protein: proteinTarget, carbs: 200.0, fat: 60.0, //
          assumed: false), _today);

  LoggingConsistency get logging =>
      loggingConsistency([for (final j in days) j.day], _today);

  ReviewMaterial get material => reviewMaterial(
        log: captainsLogOf(
            (kind) => switch (kind) {
                  CaptainsLogKind.trainingDays => trainingDaysEntry(
                      trainingPattern(sessions.map(_ago), _today), 19),
                  CaptainsLogKind.liftProgress => liftProgressEntry({
                      for (final l in lifts.entries)
                        l.key: liftProgressOf({
                          for (final d in l.value.entries)
                            _ago(d.key): _best(d.value.$1, d.value.$2),
                        }, _today, plateaued: false),
                    }),
                  CaptainsLogKind.usualSleep => usualSleepEntry(sleep == null
                      ? null
                      : (
                          count: sleep!.$2,
                          middle: sleep!.$1 / 60,
                          confidence: FactConfidence.high
                        )),
                  CaptainsLogKind.usualSteps => usualStepsEntry(steps == null
                      ? null
                      : (
                          count: steps!.$2,
                          middle: steps!.$1.toDouble(),
                          confidence: FactConfidence.high
                        )),
                  // The log has them; the review does not read them from it.
                  CaptainsLogKind.weightDirection =>
                    weightDirectionEntry(_goalView.trend, metric: true),
                  CaptainsLogKind.loggingDays => loggingDaysEntry(logging),
                  CaptainsLogKind.proteinMeal => proteinMealEntry(
                      proteinShortFact(days), slotProteinLine(days),
                      fullDays: proteinFullDays(days)),
                  CaptainsLogKind.dailyBurn ||
                  CaptainsLogKind.favouriteFoods =>
                    null,
                },
            onError: (k, e, _) => fail('$k: $e')),
        goal: _goalView,
        ins: ins,
        logging: logging,
        protein: proteinShortFact(recentDays(days, _today)),
        todayKey: _today,
      );

  GoalForecastView get _goalView => goalForecastViewOf(
      profile: stored, ins: ins, now: DateTime.utc(2026, 12, 24, 6));

  List<String> get flags => reviewFlags(
      profile: stored,
      ins: ins,
      days: days,
      todayKey: _today);

  Map<String, Object> get request => reviewRequest(ReviewAsk.review,
      '11111111-1111-4111-8111-111111111111', material.findings, flags);

  List<String> get codes => [for (final f in material.findings) f.code];
  Map<String, Object> values(String code) =>
      material.findings.firstWhere((f) => f.code == code).values;
}

BestSet _best(double kg, int reps) => (
      weight: kg,
      reps: reps,
      e1rm: kg * (1 + reps / 30),
      heaviest: kg,
      fromSets: true
    );

/// Every other day from 27 days ago to yesterday, from [start] at [perWeek].
Map<int, double> _weighed(double start, double perWeek) => {
      for (var n = 27; n >= 1; n -= 2) n: start + perWeek / 7 * (27 - n),
    };

/// Mondays and Thursdays of eight weeks, the last one a week ago.
final _monThu = [
  for (var week = 0; week < 8; week++) ...[7 * week + 3, 7 * week + 7],
].where((n) => n < 56).toList();

Map<int, (double, int)> _lift((double, int) early, (double, int) late) => {
      for (final n in [31, 38, 45, 52]) n: early,
      for (final n in [3, 10, 17, 24]) n: late,
    };

/// Three meals on the days [from] to 1.
Map<int, Map<String, (double, double)>> _ate(int from,
        {double kcal = 650, List<double> protein = const [15, 35, 40]}) =>
    {
      for (var n = from; n >= 1; n--)
        n: {
          'breakfast': (kcal, protein[0]),
          'lunch': (kcal, protein[1]),
          'dinner': (kcal, protein[2]),
        },
    };

final _users = <String, _User>{
  'logs everything and loses on time': _User(
    kg: _weighed(80, -0.33),
    sessions: _monThu,
    lifts: {
      'Bench Press': _lift((60, 8), (65, 8)),
      'Back Squat': _lift((100, 5), (90, 5)),
      'Cable Row': _lift((40, 10), (40, 10)),
    },
    food: _ate(28),
    sleep: (430, 20),
    steps: (8200, 24),
  ),
  'only trains': _User(
    sessions: _monThu,
    lifts: {
      // The estimate fell, the weight did not.
      ' Bench\u2028{Press}  💪': _lift((80, 12), (90, 5)),
      'Incline Dumbbell Press with a Pause at the Bottom and a Slow Way Up':
          _lift((20, 10), (22.5, 10)),
    },
  ),
  'holds the weight, logs a few days': _User(
    goal: 'general_fitness',
    target: 80,
    kg: _weighed(80, 0),
    food: _ate(5, protein: [40, 40, 40]),
  ),
  'over the weight to hold': _User(
      goal: 'general_fitness', target: 75, kg: {9: 80.4, 2: 80.0}),
  'gains far slower than planned': _User(
      goal: 'build_muscle', target: 90, kg: _weighed(80, 0.12)),
  'at the goal': _User(target: 80, kg: _weighed(80, 0)),
  'wants to lose, has not moved': _User(kg: _weighed(80, 0)),
  'eats very little': _User(sessions: _monThu, food: _ate(28, kcal: 330)),
};

void main() {
  final file = jsonDecode(File(
          'supabase/functions/_shared/testdata/progress_review_requests.json')
      .readAsStringSync()) as Map<String, dynamic>;

  group('the requests the server reads with parseRequest', () {
    final requests = (file['requests'] as List).cast<Map<String, dynamic>>();
    test('one user each', () {
      expect(file['today'], _today);
      expect([for (final r in requests) r['name']], _users.keys);
    });
    for (final r in requests) {
      test(r['name'], () {
        expect(jsonDecode(jsonEncode(_users[r['name']]!.request)), r['request']);
      });
    }
  });

  group('the goal', () {
    _User holds(int lastWeighed, {double target = 80, int before = 20}) =>
        _User(
            goal: 'general_fitness',
            target: target,
            kg: {before: 80.0, lastWeighed: 80.0});

    test('only with two weigh-ins of the last 28 days, one of the last 7', () {
      expect(holds(7).codes, ['goal_held']);
      expect(holds(8).codes, isEmpty);
      expect(holds(2, before: 27).codes, ['goal_held']);
      expect(holds(2, before: 28).codes, isEmpty);
      expect(_User(goal: 'general_fitness', target: 80).codes, isEmpty,
          reason: 'the weight of the profile alone');
      expect(_User(target: 80, kg: {9: 80.4, 7: 80.0}).codes, ['goal_reached']);
      expect(_User(target: 80, kg: {2: 80.0}).codes, isEmpty,
          reason: 'one weigh-in can be a slip of the finger');
      expect(_User(target: 80, kg: {9: 80.0, -1: 80.0}).codes, isEmpty,
          reason: 'a weigh-in of tomorrow');
    });

    test('not when the last two weigh-ins lie more than 3% apart, up or down: '
        'one of them may be mistyped', () {
      List<String> lose(double last) =>
          _User(kg: {20: 80.0, 2: last}).codes;
      expect(lose(70), isEmpty, reason: 'below the target of 72');
      expect(_User(target: 78, kg: {20: 80.0, 2: 77.7}).codes, ['goal_reached']);
      expect(_User(target: 78, kg: {20: 80.0, 2: 77.5}).codes, isEmpty);
      List<String> hold(double last) => _User(
              goal: 'general_fitness', target: 75, kg: {20: 80.0, 2: last})
          .codes;
      expect(hold(82.3), ['goal_drifted']);
      expect(hold(82.45), isEmpty);
      expect(hold(90), isEmpty);
      expect(
          _User(goal: 'general_fitness', target: 80, kg: {
            20: 90.0, 5: 80.0, 2: 80.0, //
          }).codes,
          contains('goal_held'),
          reason: 'an older slip is no matter');
    });

    test('the gap has no sign', () {
      expect(holds(2, target: 75).values('goal_drifted'), {'gap': 5.0});
      expect(holds(2, target: 84.6).values('goal_drifted'), {'gap': 4.6});
    });

    test('a date from the chosen pace alone is no finding', () {
      final u = _User(kg: {5: 80.0, 2: 80.0});
      expect(u._goalView.forecast.dateKey, isNotNull);
      expect(u.codes, isEmpty);
    });

    test('a pace that is not half of the chosen one is behind, with its date '
        'inside a year', () {
      final u = _User(target: 76, kg: _weighed(80, -0.15));
      expect(u.values('goal_behind').keys, ['date']);
    });
  });

  test('the rate has two decimals', () {
    final u = _User(kg: {
      for (final n in [25, 23, 21, 19]) n: 80.25,
      for (final n in [11, 9, 7, 5]) n: 80.0,
    });
    expect(u._goalView.trend.kgPerWeek, -0.125);
    expect(u.values('weight_down'), {'per_week': 0.13});
  });

  test('no rate for a weight that moves too fast, as in the log', () {
    for (final (goal, target, rate) in [
      ('lose_fat', 72.0, -1.6), ('build_muscle', 90.0, 1.6), //
    ]) {
      final u = _User(goal: goal, target: target, kg: _weighed(80, rate));
      expect(u.codes, isEmpty);
    }
  });

  group('the lifts', () {
    List<String> of(Map<String, Map<int, (double, int)>> lifts) => [
          for (final f in _User(lifts: lifts).material.findings)
            '${f.code} ${f.values['lift']}',
        ];
    final up = _lift((60, 8), (65, 8));

    test('a name the server would read as one: the first', () {
      expect(of({'Bench Press': up, 'bench  press ': up}),
          ['lift_up Bench Press']);
      expect(of({'${'x' * 60}a': up, '${'x' * 60}b': up}),
          ['lift_up ${'x' * 60}']);
      expect(of({'${'x' * 59}a': up, '${'x' * 59}b': up}), hasLength(2));
      expect(of({' {} ': up, 'Row': up}), ['lift_up Row']);
      // A space where the name is cut, and a character nobody can see.
      expect(of({'${'x' * 59} ab': up}), ['lift_up ${'x' * 59}']);
      // The unseen one is kept by Dart's expression only beside a character that
      // is not Latin.
      expect(of({'रो\u0000': up, 'रो': up}), ['lift_up रो']);
      // The last character that fits takes two units and one too many.
      expect(of({'${'x' * 59}💪💪': up}), ['lift_up ${'x' * 59}']);
      expect(of({'${'x' * 58}💪💪': up}), ['lift_up ${'x' * 58}💪']);
    });

    test('a set the server refuses is left out here', () {
      expect(of({'Row': _lift((60, 8), (600, 8))}), isEmpty);
      expect(of({'Row': _lift((60, 8), (500, 8))}), ['lift_up Row']);
      expect(of({'Row': _lift((60, 8), (65, 1001))}), isEmpty);
      expect(of({'Row': _lift((60, 8), (65, 1000))}), ['lift_up Row']);
      expect(of({'Row': _lift((60, 8), (double.nan, 8))}), isEmpty);
      expect(of({'Row': _lift((60, 8), (double.infinity, 8))}), isEmpty);
      // Held for time: no repetitions.
      expect(of({'Plank': _lift((20, 0), (30, 0))}), ['lift_up Plank']);
      // A refused lift takes no name from the next one.
      expect(of({'Row': _lift((60, 8), (600, 8)), 'row': up}), ['lift_up row']);
      expect(of({'Row': _lift((0.004, 8), (65, 8))}), isEmpty,
          reason: 'nothing, once it is rounded');
      expect(
          _User(lifts: {'Row': _lift((60, 8), (62.504, 8))})
              .values('lift_up')['to'],
          {'kg': 62.5, 'reps': 8});
    });

    test('down is less weight or the same with fewer repetitions; more weight '
        'is steady, although the estimate fell', () {
      expect(of({'Row': _lift((80, 12), (80, 8))}), ['lift_down Row']);
      // Early: 80 kg for 12, and 100 kg once, so 90 kg is no record.
      expect(
          of({
            'Row': {
              for (final n in [31, 38, 45]) n: (80, 12),
              52: (100, 1),
              for (final n in [3, 10, 17, 24]) n: (90, 5),
            },
          }),
          ['lift_steady Row']);
    });

    test('only what moved is a part', () {
      expect(_User(lifts: {'Row': _lift((40, 10), (40, 10))}).material.parts,
          isEmpty);
      expect(_User(lifts: {'Row': up}).material.parts, {ReviewPart.lifts});
    });
  });

  group('the food log', () {
    Map<int, Map<String, (double, double)>> on(Iterable<int> days) => {
          for (final n in days)
            n: {'lunch': (700.0, 40.0), 'dinner': (700.0, 80.0)},
        };

    test('good: more than half of the whole weeks meet the ask', () {
      const met = [0, 1, 2]; // three days of a week
      Iterable<int> weeks(int k) =>
          [for (var w = 0; w < k; w++) for (final d in met) 7 * w + d + 1];
      expect(_User(food: on(weeks(3))).codes, contains('logging_good'));
      expect(_User(food: on(weeks(2))).codes, contains('logging_thin'));
      expect(_User(food: on(const [1, 2, 3, 4, 5, 6, 7])).codes,
          contains('logging_thin'));
    });

    test('a part, and protein with it, from one week that meets the ask on',
        () {
      // Lunch alone on 28 days, half of the target; dinner too on [two].
      ReviewMaterial of(Iterable<int> two) => _User(food: {
            for (var n = 1; n <= 28; n++)
              n: {
                'lunch': (1000.0, 40.0),
                if (two.contains(n)) 'dinner': (700.0, 40.0),
              },
          }).material;
      List<String> codes(ReviewMaterial m) => [for (final f in m.findings) f.code];
      for (final two in [
        [4], [6, 7, 8], // two of one week and one of the next
      ]) {
        final m = of(two);
        expect(codes(m), ['logging_thin'], reason: '$two');
        expect(m.parts, isEmpty, reason: 'breakfast is not short: it is never '
            'logged');
        expect(reviewReady(m, reduced: false), isFalse);
      }
      final m = of([5, 6, 7]);
      expect(codes(m), ['logging_thin', 'protein_short']);
      expect(m.parts, {ReviewPart.foodLog, ReviewPart.protein});
    });

    test('without one good day it is no finding and no part', () {
      _expectNothing(_User().material);
      _expectNothing(_User(food: {
        for (var n = 1; n <= 28; n++) n: {'dinner': (300.0, 20.0)},
      }).material);
    });
  });

  group('the bar', () {
    bool ready(_User u) => reviewReady(u.material, reduced: false);

    test('three parts, or two with a strong reading', () {
      ReviewMaterial of(Set<ReviewPart> parts, {bool strong = false}) =>
          (findings: const [], parts: parts, strong: strong);
      const two = {ReviewPart.goal, ReviewPart.foodLog};
      expect(reviewReady(of({...two, ReviewPart.lifts}), reduced: false), isTrue);
      expect(reviewReady(of(two), reduced: false), isFalse);
      expect(reviewReady(of(two, strong: true), reduced: false), isTrue);
      expect(reviewReady(of({ReviewPart.goal}, strong: true), reduced: false),
          isFalse, reason: 'a review of one line would be the one for life');
      expect(_users['holds the weight, logs a few days']!.material.parts,
          {ReviewPart.goal, ReviewPart.foodLog, ReviewPart.protein});
    });

    test('a reduced review needs one of the parts that stay in it', () {
      for (final part in ReviewPart.values) {
        expect(
            reviewReady((findings: const [], parts: {part}, strong: false),
                reduced: true),
            part == ReviewPart.lifts || part == ReviewPart.trainingDays,
            reason: part.name);
      }
      // Everything but the lifts and the training days: ready, and nothing at
      // all once it is reduced.
      final u = _users['holds the weight, logs a few days']!.material;
      expect(reviewReady(u, reduced: false), isTrue);
      expect(reviewReady(u, reduced: true), isFalse);
    });

    test('what a reduced one is asked with: training, sleep and steps', () {
      final m = _users['logs everything and loses on time']!.material;
      expect([for (final f in findingsWhenReduced(m)) f.code], [
        'training_days', 'lift_down', 'lift_up', 'lift_steady', //
        'usual_sleep', 'usual_steps',
      ]);
    });

    test('strong: a full reading of one part, not of the food log', () {
      expect(_User(sessions: _monThu).material.strong, isTrue);
      expect(_User(sessions: _monThu.take(8).toList()).material.strong, isFalse);
      expect(_User(kg: _weighed(80, -0.33)).material.strong, isTrue);
      // Weighed for the first time 23 days ago.
      final later = _User(kg: {
        for (final e in _weighed(80, -0.33).entries)
          if (e.key < 24) e.key: e.value,
      }).material;
      expect(later.parts, {ReviewPart.goal});
      expect(later.strong, isFalse);
      // Four weeks of food and no protein target.
      final ate = _User(proteinTarget: 0, food: _ate(28)).material;
      expect(ate.parts, {ReviewPart.foodLog});
      expect(ate.strong, isFalse);
    });

    test('who only trains: when a lift has moved too', () {
      expect(ready(_User(sessions: _monThu)), isFalse);
      Map<String, Map<int, (double, int)>> bench(double late) =>
          {'Bench Press': _lift((60, 8), (late, 8))};
      expect(ready(_User(sessions: _monThu, lifts: bench(65))), isTrue);
      expect(ready(_User(sessions: _monThu, lifts: bench(60))), isFalse);
    });

    test('who only logs food: after fourteen full days', () {
      expect(_User(food: _ate(3)).material.parts,
          {ReviewPart.foodLog, ReviewPart.protein});
      expect(ready(_User(food: _ate(13))), isFalse);
      expect(ready(_User(food: _ate(14))), isTrue);
    });

    test('who only weighs in: never, it is one part', () {
      expect(ready(_User(kg: _weighed(80, -0.33))), isFalse);
    });

    test('a new account that logs everything', () {
      _User at(int age) => _User(
            historyDays: age,
            kg: {for (var n = 0; n <= age; n++) n: 80 + 0.05 * n},
            sessions: [for (final n in _monThu) if (n <= age) n],
            food: _ate(age),
          );
      expect(at(6).material.parts, isEmpty);
      expect(at(7).material.parts, {ReviewPart.protein});
      expect(at(13).material.parts, {ReviewPart.protein},
          reason: 'the food log speaks from two whole weeks on');
      expect(ready(at(13)), isFalse);
      expect(ready(at(14)), isTrue);
      expect(at(19).material.parts,
          {ReviewPart.goal, ReviewPart.foodLog, ReviewPart.protein});
    });

    test('nothing logged, and back after sixty days: no review', () {
      expect(ready(_User()), isFalse);
      final back = _User(
        kg: {for (final e in _weighed(80, -0.3).entries) e.key + 60: e.value},
        sessions: [for (final n in _monThu) n + 60],
        historyDays: 120,
        food: {for (final e in _ate(28).entries) e.key + 60: e.value},
      ).material;
      _expectNothing(back);
      expect(reviewReady(back, reduced: true), isFalse);
    });
  });

  group('very low intake', () {
    List<String> flags(Map<int, Map<String, (double, double)>> food,
            {String gender = 'male'}) =>
        _User(food: food, gender: gender).flags;
    Map<String, (double, double)> two(double kcal) =>
        {'lunch': (kcal / 2, 10), 'dinner': (kcal / 2, 10)};
    Map<int, Map<String, (double, double)>> days(List<double> kcal) =>
        {for (var d = 1; d <= kcal.length; d++) d: two(kcal[d - 1])};

    test('under 1,000 kcal for a man, under 800 for anybody else, from three '
        'days on', () {
      expect(flags(days([998, 998, 998])), ['very_low_intake']);
      expect(flags(days([1000, 1000, 1000])), isEmpty);
      expect(flags(days([500, 500])), isEmpty);
      expect(flags(days([798, 798, 798]), gender: 'female'),
          ['very_low_intake']);
      expect(flags(days([800, 800, 800]), gender: 'female'), isEmpty);
    });

    test('also the days too small for the app to call full', () {
      expect(flags(days([300, 300, 300])), ['very_low_intake']);
    });

    test('the middle day: one feast does not hide four hungry days, and two '
        'fasting days a week are not meant', () {
      expect(flags(days([600, 600, 600, 600, 6000])), ['very_low_intake']);
      expect(flags(days([500, 2000, 2000, 500, 2000, 2000, 2000])), isEmpty);
    });

    test('a day with one meal is a gap in the log', () {
      expect(
          flags({
            for (var d = 1; d <= 20; d++) d: {'dinner': (600, 40)},
          }),
          isEmpty);
    });

    test('today and what is older than 28 days are not in it', () {
      List<String> on(List<int> d) =>
          _User(historyDays: 60, food: {for (final n in d) n: two(300)}).flags;
      expect(on([0, 1, 2]), isEmpty);
      expect(on([27, 28, 29]), isEmpty);
      expect(on([26, 27, 28]), ['very_low_intake']);
    });
  });

  test('the flags of the profile and the weigh-ins are there too, and the day '
      'the goal changed is asked', () {
    expect(_User(profile: {'date_of_birth': '2010-01-01'}).flags, ['minor']);
    expect(_User(profile: {'height_cm': null}).flags, ['safety_unknown']);
    // Gained until 20 days ago, changed the goal, and loses fast since then.
    const kg = {
      27: 70.0, 26: 70.0, 25: 70.0, 23: 70.0, 20: 84.0, 16: 84.0, 14: 84.0, //
      12: 84.0, 8: 80.0, 6: 80.0, 4: 80.0, 1: 80.0,
    };
    expect(_User(kg: kg).flags, isEmpty);
    expect(
        _User(kg: kg, profile: {
          'goal_changed_at': '${_ago(20)}T06:00:00.000Z',
        }).flags,
        ['rapid_loss']);
  });
}

void _expectNothing(ReviewMaterial m) => expect(
    [m.findings, m.parts, m.strong], [isEmpty, isEmpty, isFalse]);
