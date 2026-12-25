@Timeout(Duration(minutes: 3))
library;

// AS5a-2: lift progress, from the real workout writer through the real box to
// `captainsLogProvider` and its words. Expected values are written by hand.
// Plan docs/plans/athlete-state-as5a2-lift-progress.md, D3 to D5.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/fact_confidence.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show calendarWeekProvider;
import 'package:icanbefitter/features/nutrition/providers/nutrition_history_provider.dart';
import 'package:icanbefitter/features/profile/providers/captains_log_provider.dart';
import 'package:icanbefitter/features/profile/services/captains_log.dart';
import 'package:icanbefitter/features/profile/services/captains_log_text.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plateau_scan.dart';

import '../helpers/hive_test_setup.dart';

const _otherUser = '7a1b2c3d-1111-2222-3333-444444444444';
const _kind = CaptainsLogKind.liftProgress;
final _now = DateTime(2026, 7, 13, 12);
String _day(int ago) => istDateStr(_now.subtract(Duration(days: ago)));

Future<void> _log(String name, int ago, List<(double, int)> sets) async {
  final r = await WorkoutWriteService.instance.logExercise(
      date: _now.subtract(Duration(days: ago)),
      exerciseName: name,
      sets: [for (final (w, r) in sets) ExerciseSet(weightKg: w, reps: r)],
      source: WriteSource.activeWorkout);
  expect(r.success, isTrue, reason: r.errorMessage);
}

/// [early] on days 40 and 33, [late] on days 12 and 5.
Future<void> _moved(String name, (double, int) early, (double, int) late) async {
  for (final ago in [40, 33]) {
    await _log(name, ago, [early]);
  }
  for (final ago in [12, 5]) {
    await _log(name, ago, [late]);
  }
}

/// A row as another writer (a restore, an old build) left it.
Future<void> _raw(String name, int ago, Map<String, dynamic> row) {
  final box = HiveService.instance.workoutBox;
  return box.put('exlog_raw_${box.length}',
      {'exercise_name': name, 'date': _day(ago), ...row});
}

/// [_raw] on two days of each half.
Future<void> _rawMoved(String name, Map<String, dynamic> row) async {
  for (final ago in [41, 34, 13, 6]) {
    await _raw(name, ago, row);
  }
}

Map<String, dynamic> _sets(double kg, int reps) => {
      'sets': [
        {'weight_kg': kg, 'reps': reps}
      ],
    };

ProviderContainer _container({bool brokenFood = false}) {
  final c = ProviderContainer(overrides: [
    authUserIdTokenProvider
        .overrideWith((ref) => HiveUserSession.currentOwnerFullId ?? '<anon>'),
    if (brokenFood)
      nutritionHistoryProvider.overrideWith((ref) => throw StateError('food')),
  ]);
  addTearDown(c.dispose);
  return c;
}

CaptainsLogEntry? _entry([ProviderContainer? c]) => (c ?? _container())
    .read(captainsLogProvider)!
    .entries
    .where((e) => e.kind == _kind)
    .firstOrNull;
List<String> _lines([ProviderContainer? c]) =>
    captainsLogTextOf(_entry(c)!).lines;

void main() {
  setUp(() async {
    final dir = await setUpHiveForTests();
    addTearDown(() => tearDownHiveForTests(dir));
    SyncService.pausedForSimulation = true;
    addTearDown(() => SyncService.pausedForSimulation = false);
    addTearDown(() => ErrorTelemetry.debugOnRecordNonFatalForTests = null);
    debugResetCaptainsLogReports();
    setTestClockTo(_now);
    addTearDown(resetTestClock);
  });

  test('up, down and steady, each with its two sets', () async {
    await _moved('Bench Press', (60, 10), (62.5, 10));
    await _moved('Back Squat', (102.5, 5), (100, 3));
    await _moved('Barbell Row', (50, 10), (50, 10));
    final e = _entry()!;
    expect((e.state, e.confidence),
        (CaptainsLogState.known, FactConfidence.medium));
    final t = captainsLogTextOf(e);
    expect(t.title, 'LIFT PROGRESS');
    expect(t.lines, [
      'Back Squat: down, from 102.5 kg × 5 to 100 kg × 3',
      'Barbell Row: steady at 50 kg × 10',
      'Bench Press: up, from 60 kg × 10 to 62.5 kg × 10',
    ]);
    expect(
        t.detail,
        'Up to three lifts. Your best set, weight and reps together, of the '
        'last four weeks beside the four weeks before. An easy week, a break '
        'or eating less can do this.');
    expect(t.chip, 'GOOD READING');
  });

  test('the reasons stand there for a down lift in any place', () async {
    await _moved('Barbell Row', (50, 10), (50, 10));
    await _moved('Bench Press', (60, 10), (62.5, 10));
    await _moved('Cable Fly', (20, 12), (17.5, 10));
    final t = captainsLogTextOf(_entry()!);
    expect(t.lines.last, startsWith('Cable Fly: down'));
    expect(t.detail, endsWith('eating less can do this.'));
  });

  test('without a lift that went down the small print gives no reasons',
      () async {
    await _moved('Bench Press', (60, 10), (62.5, 10));
    await _moved('Barbell Row', (50, 10), (50, 10));
    expect(
        captainsLogTextOf(_entry()!).detail,
        'Up to three lifts. Your best set, weight and reps together, of the '
        'last four weeks beside the four weeks before.');
  });

  test('steady with two different sets names both; a quarter kilo stays; no '
      'reps, no times', () async {
    await _moved('Bench Press', (60, 10), (70, 5));
    await _moved('Curl', (11.25, 8), (11.25, 8));
    await _rawMoved('Row', _sets(100, 0));
    expect(_lines(), [
      'Bench Press: steady, 60 kg × 10 then 70 kg × 5',
      'Curl: steady at 11.25 kg × 8',
      'Row: steady at 100 kg',
    ]);
  });

  test('the best set of a session by estimate, a warm-up beside it', () async {
    for (final ago in [40, 33, 12, 5]) {
      await _log('Bench Press', ago, [(20, 12), (60, 10), (62.5, 5)]);
    }
    expect(_lines(), ['Bench Press: steady at 60 kg × 10']);
  });

  test('no weighted lift: no entry; one without enough days: what it needs',
      () async {
    expect(_entry(), isNull);
    await _log('Push Up', 3, [(0, 12)]);
    expect(_entry(), isNull);
    await _log('Bench Press', 70, [(60, 10)]); // before the window
    expect(_entry(), isNull);
    await _raw('Bench Press', -2, _sets(60, 10)); // after today
    expect(_entry(), isNull);
    await _log('Bench Press', 3, [(60, 10)]);
    final e = _entry()!;
    expect(e.state, CaptainsLogState.needsMore);
    final t = captainsLogTextOf(e);
    expect(t.lines, [
      'Shows once you log a weighted lift about as often in each of the last '
          'two four-week blocks, two days or more in each.'
    ]);
    expect((t.detail, t.chip), (null, null));
  });

  test('three lifts: the most logged, then the later one, then the name; one '
      'that cannot be compared is passed over', () async {
    // Six days, all in one half: the most logged, and not comparable.
    for (var ago = 1; ago <= 6; ago++) {
      await _log('Leg Press', ago, [(100, 10)]);
    }
    for (final ago in [50, 43, 36, 22, 15, 8]) {
      await _log('Squat', ago, [(80, 5)]);
    }
    await _moved('Zercher Squat', (40, 8), (40, 8)); // last on day 5
    await _moved('Curl', (10, 8), (10, 8)); // last on day 5
    for (final ago in [40, 33, 12, 4]) {
      await _log('Row', ago, [(50, 8)]); // last on day 4
    }
    expect([for (final l in _lines()) l.split(':').first],
        ['Squat', 'Row', 'Curl']);
  });

  test('strong only when every lift shown is', () async {
    for (final ago in [50, 43, 36, 30, 22, 15, 8, 1]) {
      await _log('Squat', ago, [(80, 5)]);
    }
    expect(_entry()!.confidence, FactConfidence.high);
    for (final name in ['Row', 'Bench Press']) {
      for (final ago in [50, 43, 36, 30, 22, 15, 8, 1]) {
        await _log(name, ago, [(50, 8)]);
      }
    }
    await _moved('Lunge', (20, 8), (20, 8));
    expect(_entry()!.confidence, FactConfidence.high,
        reason: 'the fourth lift is not shown');
  });

  test('good when one lift shown is less sure', () async {
    for (final ago in [50, 43, 36, 30, 22, 15, 8, 1]) {
      await _log('Squat', ago, [(80, 5)]);
    }
    await _moved('Curl', (10, 8), (10, 8));
    expect(_entry()!.confidence, FactConfidence.medium);
  });

  test('what counts as a weighted lift is the row itself', () async {
    await _rawMoved('My Own Machine',
        {'logging_type': 'weight_reps', ..._sets(30, 10)}); // no library row
    await _rawMoved('Pull Up',
        {'logging_type': 'weighted_bodyweight', ..._sets(5, 8)});
    await _rawMoved('Unassisted Dip', _sets(10, 8)); // no type stored
    await _rawMoved('Assisted Pull Up',
        {'logging_type': 'weight_reps', ..._sets(20, 8)});
    await _rawMoved('Plank', {'logging_type': 'timed', ..._sets(20, 8)});
    await _rawMoved('Sit Up',
        {'logging_type': 'bodyweight_reps', ..._sets(20, 8)});
    // A restored row without its sets, and one whose sets hold no load: the
    // top-level reps are a sum.
    const sum = {'weight_kg': 50, 'reps_completed': 24};
    await _rawMoved('Restored', {'logging_type': 'weight_reps', ...sum});
    await _rawMoved(
        'No Load', {'logging_type': 'weight_reps', ..._sets(0, 8), ...sum});
    expect(_lines(), [
      'My Own Machine: steady at 30 kg × 10',
      'Pull Up: steady at 5 kg × 8',
      'Unassisted Dip: steady at 10 kg × 8',
    ]);
  });

  test('a lift the plateau rule calls flat is steady here, although its best '
      'rose 4.2%', () async {
    await _moved('Bench Press', (60, 10), (62.5, 10));
    expect(_lines(), ['Bench Press: up, from 60 kg × 10 to 62.5 kg × 10'],
        reason: 'not a compound of the library: no plateau rule');
    await HiveService.instance.exerciseBox.put('b', {
      'id': 'b',
      'name': 'Bench Press',
      'logging_type': 'weight_reps',
      'exercise_type': ['compound'],
    });
    expect(PlateauScan.flatCompoundLifts().single.name, 'Bench Press');
    expect(
        _lines(), ['Bench Press: steady, 60 kg × 10 then 62.5 kg × 10']);
  });

  test('a food history that cannot be read does not touch it; its own failure '
      'is told once', () async {
    final told = <String>[];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (_, _, {required reason, extra}) => told.add(reason);
    await _moved('Bench Press', (60, 10), (62.5, 10));
    expect(_entry(_container(brokenFood: true))!.state, CaptainsLogState.known);
    expect(told, isNot(contains('captains_log_liftProgress')));
    await _raw('Bench Press', 2, {'date': 20260711});
    for (var i = 0; i < 2; i++) {
      expect(_lines(), ['This entry could not be read.']);
    }
    expect(told.where((r) => r == 'captains_log_liftProgress'), hasLength(1));
  });

  test('a workout write rebuilds it; another account has its own', () async {
    await _moved('Bench Press', (60, 10), (60, 10));
    final c = _container();
    final sub = c.listen(captainsLogProvider, (_, _) {});
    addTearDown(sub.close);
    expect(_lines(c), ['Bench Press: steady at 60 kg × 10']);
    await _log('Bench Press', 1, [(65, 10)]);
    c.invalidate(calendarWeekProvider); // what every workout surface does
    expect(_lines(c), ['Bench Press: up, from 60 kg × 10 to 65 kg × 10']);
    await HiveUserSession.openForUser(_otherUser);
    expect(_entry(), isNull);
  });
}
