@Timeout(Duration(minutes: 3))
library;

// AS5a-1b (docs/plans/athlete-state-as5a1b-learned-try.md, T3 and T5): the TRY
// line's number and reps from the user's own logged sessions, through the real
// writer, box and provider, and which set LAST names (flip-learned-try.md).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/readiness.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/progression_resolver.dart';

import '../helpers/hive_test_setup.dart';

const _bench = 'Bench Press';
final _now = DateTime(2026, 7, 13, 12);
DateTime _ago(int days) => _now.subtract(Duration(days: days));

Future<void> _log(String name, int daysAgo, List<(double, int)> sets) async {
  final r = await WorkoutWriteService.instance.logExercise(
      date: _ago(daysAgo),
      exerciseName: name,
      sets: [for (final (w, r) in sets) ExerciseSet(weightKg: w, reps: r)],
      source: WriteSource.activeWorkout);
  expect(r.success, isTrue, reason: r.errorMessage);
}

/// A row as another writer (restore, an old build) left it.
Future<void> _raw(String name, Map<String, dynamic> row) =>
    HiveService.instance.workoutBox.put(
        'exlog_raw_${HiveService.instance.workoutBox.length}',
        {'exercise_name': name, 'logging_type': 'weight_reps', ...row});

Future<void> _library(String name, String? range) =>
    HiveService.instance.exerciseBox.put('lib_$name', {
      'id': 'lib_$name',
      'name': name,
      'logging_type': 'weight_reps',
      'rep_range': ?range,
    });

Future<void> _profile(Object? experience, {int onboardedDaysAgo = 30}) =>
    HiveService.instance.userBox.put('profile', {
      'fitness_experience': experience,
      'onboarding_completed_at':
          _ago(onboardedDaysAgo).toUtc().toIso8601String(),
    });

ProviderContainer _container({ActiveWorkoutData? seed}) {
  final c = ProviderContainer(overrides: [
    authUserIdTokenProvider.overrideWithValue(kTestUserId),
    if (seed != null)
      activeWorkoutProvider.overrideWith(() => _SeededNotifier(seed)),
  ]);
  addTearDown(c.dispose);
  return c;
}

class _SeededNotifier extends ActiveWorkoutNotifier {
  _SeededNotifier(this.seed);
  final ActiveWorkoutData seed;
  @override
  ActiveWorkoutData build() => seed;
}

/// "62.5 x 10 progress" for the card's [plan] reps, or null for no TRY.
String? _line(LastPerformanceData d, String plan) {
  final t = d.learnedTry;
  return t == null
      ? null
      : '${t.weight} x ${tryRepsOf(t, plan)} ${t.step.name}';
}

String? _try([String name = _bench, String plan = '10']) =>
    _line(_container().read(lastPerformanceProvider(name)), plan);

void main() {
  setUp(() async {
    final dir = await setUpHiveForTests();
    addTearDown(() => tearDownHiveForTests(dir));
    setTestClockTo(_now);
    addTearDown(resetTestClock);
    await _library(_bench, '8-12');
    await _profile('intermediate');
  });

  test('the walk: one more rep to the top of the range, then more weight',
      () async {
    await _log(_bench, 12, [(60, 10)]);
    expect(_try(), '60.0 x 11 hold');
    await _log(_bench, 9, [(60, 11)]);
    expect(_try(), '60.0 x 12 hold');
    await _log(_bench, 6, [(60, 12)]);
    expect(_try(), '62.5 x 10 progress');
    await _log(_bench, 3, [(62.5, 10)]);
    expect(_try(), '62.5 x 11 hold');
  });

  test('the heaviest set is the base, with its own reps, and what LAST names; '
      'the card still prefills the first', () async {
    await _log(_bench, 3, [(20, 12), (60, 8), (60, 6)]);
    expect(_try(), '60.0 x 9 hold', reason: 'the warm-up is not the base');
    final d = _container().read(lastPerformanceProvider(_bench));
    expect((d.topWeight, d.topReps), (60, 8));
    expect((d.lastWeight, d.lastReps), (20, 12));
  });

  test('LAST without a loaded set, without reps, and of a type without load',
      () async {
    (double?, int?) top(String name) {
      final d = _container().read(lastPerformanceProvider(name));
      return (d.topWeight, d.topReps);
    }

    Map<String, dynamic> row(num kg, int reps) => {
          'date': istDateStr(_ago(3)),
          'sets': [
            {'weight_kg': kg, 'reps': reps}
          ],
        };
    await _raw('No Load', row(0, 9));
    expect(top('No Load'), (0, 9), reason: 'the first set: no line is drawn');
    await _raw('No Reps', row(60, 0));
    expect(top('No Reps'), (60, null));
    await _raw('Sum', {'date': istDateStr(_ago(3)), 'weight_kg': 60, 'reps_completed': 27});
    expect(top('Sum'), (null, null), reason: 'a row total is no set');
    await _raw('Dip', {...row(5, 9), 'logging_type': 'bodyweight_reps'});
    expect(top('Dip'), (5, 9), reason: 'as before: its first set');
  });

  test("the plan's table, row by row (flip-learned-try.md, section 1)", () async {
    await _library('Squat', '5-8');
    await _library('Dumbbell Lunge', '8-12');
    // (lift, what the day asked, sessions oldest first, after, a beginner)
    const up = '62.5 x 10 progress';
    for (final (lift, asked, sessions, after, beginner) in [
      (_bench, '10', [[(60.0, 10), (60.0, 10), (60.0, 10)]], up, up),
      (_bench, null, [[(60.0, 10), (60.0, 10), (60.0, 10)]], '60.0 x 11 hold', up),
      (_bench, '10', [[(60.0, 8), (60.0, 7), (60.0, 6)]], '60.0 x 9 hold', up),
      (_bench, '10', [[(60.0, 6)]], '60.0 x 7 hold', '60.0 x 7 hold'),
      (_bench, '10', [[(60.0, 6)], [(60.0, 6)]], '58.8 x 10 backOff',
          '60.0 x 7 hold'),
      (_bench, '10', [[(20.0, 12), (60.0, 8)]], '60.0 x 9 hold', up),
      ('Squat', '6', [[(80.0, 8)]], '85.0 x 6 progress', '85.0 x 6 progress'),
      ('Dumbbell Lunge', '10', [[(10.0, 12)]], '12.5 x 10 progress',
          '12.5 x 10 progress'),
    ]) {
      await HiveService.instance.workoutBox.clear();
      for (final (i, sets) in sessions.indexed) {
        final ago = 3 * (sessions.length - i);
        await _log(lift, ago, sets);
        if (asked == null) continue;
        await HiveService.instance.workoutBox
            .put('schedule_${istDateStr(_ago(ago))}', {
          'type': 'workout',
          'exercises': [
            {'exercise_name': lift, 'reps': asked},
          ],
        });
      }
      for (final (who, want) in [
        ('intermediate', after), ('beginner', beginner), //
      ]) {
        await _profile(who);
        expect(_try(lift, asked ?? '10'), want, reason: '$who, $lift $sessions');
      }
    }
  });

  test('no TRY in a deload week, nor under a session cut', () {
    final ex = ExerciseData(name: _bench, exerciseType: 'compound');
    WorkoutDayData day(String? mode) =>
        WorkoutDayData(dayNumber: 1, name: 'Push', weekMode: mode);
    for (final (mode, shown) in [
      ('Baseline', true), ('Overreach', true), ('Peak', true), (null, true), //
      ('Deload', false),
    ]) {
      expect(ActiveWorkoutData(workoutDay: day(mode)).showsTry(ex), shown,
          reason: '$mode');
    }
    expect(const ActiveWorkoutData().showsTry(ex), isTrue);
    expect(
        ActiveWorkoutData(workoutDay: day('Peak'), sessionDetrainingFactor: 0.925)
            .showsTry(ex),
        isFalse);
    for (final (level, shown) in [
      (ReadinessLevel.green, true), (ReadinessLevel.yellow, false), //
      (ReadinessLevel.red, false),
    ]) {
      final data =
          ActiveWorkoutData(workoutDay: day('Peak'), readinessLevel: level);
      expect(data.showsTry(ex), shown, reason: '$level');
      expect(data.showsTry(ExerciseData(name: 'Fly', exerciseType: 'isolation')),
          isTrue, reason: 'the readiness cut is for compounds');
    }
  });

  test("the plan's own reps done: the number the plan would start from (OI-730)",
      () async {
    await _log(_bench, 3, [(20, 12), (40, 10), (40, 10)]);
    await HiveService.instance.workoutBox.put('schedule_${istDateStr(_ago(3))}', {
      'type': 'workout',
      'exercises': [
        {'exercise_name': _bench, 'reps': '10'},
      ],
    });
    Map<String, double> plan() => ProgressionResolver.resolve(
        phase: 2, exerciseNames: [_bench], repRanges: {_bench: '8-12'});
    expect(_try(), '42.5 x 10 progress');
    expect(plan(), {_bench: 42.5});
    await HiveService.instance.configBox
        .put('disable_prescribed_reps_progress', true);
    expect(_try(), '40.0 x 11 hold');
  });

  test('a ramp is judged on its heaviest set; two such days back off',
      () async {
    await _log(_bench, 6, [(40, 12), (50, 10), (60, 6)]);
    expect(_try(), '60.0 x 7 hold', reason: 'one more, never a jump to 10');
    await _log(_bench, 3, [(40, 12), (50, 10), (60, 6)]);
    expect(_try(), '58.8 x 10 backOff');
  });

  test('a lower-body lift adds 5 kg', () async {
    await _library('Back Squat', '5-8');
    await _log('Back Squat', 3, [(80, 8)]);
    expect(_try('Back Squat', '6'), '85.0 x 6 progress');
  });

  test('a beginner adds weight only from the bottom of the range', () async {
    await _profile('beginner');
    await _log(_bench, 6, [(60, 7)]);
    expect(_try(), '60.0 x 8 hold');
    await _log(_bench, 5, [(60, 6)]);
    expect(_try(), '60.0 x 7 hold', reason: 'two bad days: still no back-off');
    await _log(_bench, 3, [(60, 8)]);
    expect(_try(), '62.5 x 10 progress');
    await _library('My Press', null);
    await _log('My Press', 4, [(30, 4)]);
    expect(_try('My Press'), '30.0 x 5 hold');
    await _log('My Press', 3, [(30, 5)]);
    expect(_try('My Press'), '32.5 x 10 progress');
    await _profile('beginner', onboardedDaysAgo: 200);
    expect(_try(), '60.0 x 9 hold', reason: 'after 120 days: the range rule');
  });

  test('a Cut accessory prescribed above its range', () async {
    await _library('Curl', '5-8');
    await _log('Curl', 6, [(20, 7)]);
    expect(_try('Curl'), '20.0 x 8 hold');
    await _log('Curl', 3, [(20, 8)]);
    expect(_try('Curl'), '22.5 x 10 progress');
  });

  test('no range is 5 to 10; a plan text that is no number is shown', () async {
    await _log('My Lift', 6, [(40, 9)]);
    expect(_try('My Lift'), '40.0 x 10 hold');
    await _log('My Lift', 3, [(40, 10)]);
    for (final (plan, shown) in [
      ('12', '12'), ('8-12', '10'), ('8-12 each', '10'), ('AMRAP', 'AMRAP'), //
      ('', ''),
    ]) {
      expect(_try('My Lift', plan), '42.5 x $shown progress');
    }
  });

  test('a weight with no reps shows the plan reps, never x 1', () async {
    await _raw(_bench, {
      'date': istDateStr(_ago(3)),
      'sets': [
        {'weight_kg': 60, 'reps': 0}
      ],
    });
    expect(_try(), '60.0 x 10 hold');
  });

  test("the lift's own gap: shown for 21 days, hidden from 22", () async {
    for (final (gap, shown) in [(7, true), (14, true), (21, true), (22, false)]) {
      await HiveService.instance.workoutBox.clear();
      await _log(_bench, gap, [(60, 9)]);
      await _log('Row', 1, [(50, 9)]);
      expect(_try(), shown ? '60.0 x 10 hold' : null, reason: '$gap days');
      expect(_container().read(lastPerformanceProvider(_bench)).lastWeight, 60,
          reason: 'LAST stays');
    }
    await HiveService.instance.configBox.put('disable_detraining_decay', true);
    expect(_try(), isNull, reason: 'the gate hides a line, it cuts nothing');
  });

  test('a timestamp row counts whole days from its raw string', () async {
    await _raw(_bench, {
      'date': '${istDateStr(_ago(22))}T00:00:00.000',
      'sets': [
        {'weight_kg': 60, 'reps': 9}
      ],
    });
    expect(_try(), isNull);
  });

  test('no TRY from a row without load, sets or a load type', () async {
    await _log(_bench, 5, [(60, 9)]);
    Future<void> latest(Map<String, dynamic> row) async {
      await HiveService.instance.workoutBox.delete('exlog_latest');
      await HiveService.instance.workoutBox.put('exlog_latest',
          {'exercise_name': _bench, 'date': istDateStr(_ago(2)), ...row});
    }

    const sets = [
      {'weight_kg': 60, 'reps': 9}
    ];
    await latest({'logging_type': 'weight_reps', 'sets': sets});
    expect(_try(), '60.0 x 10 hold', reason: 'the control');
    await latest({'logging_type': 'weighted_bodyweight', 'sets': sets});
    expect(_try(), '60.0 x 10 hold');
    await latest({
      'logging_type': 'weight_reps',
      'sets': [
        {'weight_kg': 0, 'reps': 9}
      ]
    });
    expect(_try(), isNull, reason: 'never an older session');
    await latest(
        {'logging_type': 'weight_reps', 'weight_kg': 60, 'reps_completed': 27});
    expect(_try(), isNull, reason: 'the row total is a sum, not a set');
    await latest({'sets': sets});
    expect(_try(), isNull, reason: 'no type');
    await latest({'logging_type': 'something_new', 'sets': sets});
    expect(_try(), isNull);
  });

  test('the resolver\'s kill switch reaches the TRY line too', () async {
    await _library(_bench, '5-8');
    await HiveService.instance.configBox
        .put('disable_graded_progression', true);
    await _profile('beginner');
    await _log(_bench, 6, [(60, 4)]);
    expect(_try(), '58.8 x 10 backOff');
    await _log(_bench, 3, [(60, 9)]);
    expect(_try(), '60.0 x 10 hold', reason: 'the fixed rule tops at 10, not 8');
  });

  test('a broken profile or a closed library costs only its own part',
      () async {
    await _log(_bench, 3, [(60, 10)]);
    await _profile(7);
    expect(_try(), '60.0 x 11 hold');
    await HiveService.instance.exerciseBox.close();
    expect(_try(), '62.5 x 10 progress', reason: 'no range: 10 is the top');
  });

  test('REVIEW WORKOUT keeps the TRY from before FINISH', () async {
    await _log(_bench, 3, [(60, 10)]);
    final ex =
        ExerciseData(name: _bench, sets: '1', loggingType: 'weight_reps');
    final c = _container(
        seed: ActiveWorkoutData(
      workoutDay: WorkoutDayData(
          dayNumber: 1, name: 'Push', date: _now, exercises: [ex]),
      exercises: [ex],
      checkedSets: const {'0-0': true},
      setInputValues: const {'0-0': SetInputValues(weight: 60, reps: 12)},
    ));
    final n = c.read(activeWorkoutProvider.notifier);
    await n.completeWorkout().timeout(const Duration(minutes: 1));
    n.reopenWorkout();
    expect(_line(c.read(sessionLastPerformanceProvider(_bench)), '10'),
        '60.0 x 11 hold');
    expect(_line(c.read(lastPerformanceProvider(_bench)), '10'),
        '62.5 x 10 progress');
  });
}
