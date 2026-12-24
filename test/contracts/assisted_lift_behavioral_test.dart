@Timeout(Duration(minutes: 5))
library;

// OI-731 (docs/plans/oi731-assisted-lifts.md): the kilos of an assisted machine
// are its help, so less is progress. Rows come from the real writer.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/badge_service.dart';
import 'package:icanbefitter/core/services/deload_e1rm_scan.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/assisted_lift.dart';
import 'package:icanbefitter/core/utils/done_day_numbers.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/readiness.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';
import 'package:icanbefitter/shared/models/achievement_badge.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/e1rm_history.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/lift_progress_reader.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/next_load.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/progression_resolver.dart';

import '../helpers/hive_test_setup.dart';

const _pullUp = 'Assisted Pull Up';
const _row = 'Cable Row';
const _off = 'disable_assisted_lift_rule';
final _now = DateTime(2026, 7, 13, 12);
DateTime _ago(int days) => _now.subtract(Duration(days: days));

Future<void> _log(String name, int daysAgo, List<(double, int)> sets,
    {String? id}) async {
  final r = await WorkoutWriteService.instance.logExercise(
      date: _ago(daysAgo),
      exerciseName: name,
      exerciseId: id,
      sets: [for (final (w, r) in sets) ExerciseSet(weightKg: w, reps: r)],
      source: WriteSource.activeWorkout);
  expect(r.success, isTrue, reason: r.errorMessage);
}

LoggedTopSet _help(double kg, int reps, [int daysAgo = 0]) => LoggedTopSet(
    date: _ago(daysAgo), weight: kg, reps: reps, lowReps: reps, assisted: true);

(double, String) _next(LoggedTopSet last,
    {String name = _pullUp,
    List<LoggedTopSet>? sessions,
    int? asked,
    bool graded = true,
    double decay = 1}) {
  final n = nextLoad(
      exerciseName: name,
      last: last,
      sessions: sessions ?? [last],
      repRange: '8-12',
      beginnerLinear: false,
      beginnerNeedsReps: true,
      graded: graded,
      decayFactor: decay,
      askedReps: asked);
  return (n.weight, n.step.name);
}

Map<String, dynamic> _sets(String name, List<(double, int)> sets,
        [String? type = 'weight_reps']) =>
    {
      'exercise_name': name,
      'logging_type': ?type,
      'weight_kg': 99.0,
      'reps_completed': 30,
      'sets': [
        for (final (w, r) in sets) {'weight_kg': w, 'reps': r}
      ],
    };

void main() {
  test('the name decides, as on the server', () {
    final names = jsonDecode(File(
            'supabase/functions/_shared/testdata/assisted_lift_names.json')
        .readAsStringSync()) as Map;
    for (final n in names['assisted'] as List) {
      expect(isAssistedLiftName(n as String), isTrue, reason: n);
    }
    for (final n in names['not_assisted'] as List) {
      expect(isAssistedLiftName(n as String), isFalse, reason: n);
    }
  });

  test('no pattern of the app looks behind: Safari before iOS 16.4 throws', () {
    final files = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart')) f
    ];
    expect(files.length, greaterThan(500));
    expect([
      for (final f in files)
        if (RegExp(r'\(\?<[!=]').hasMatch(f.readAsStringSync())) f.path
    ], isEmpty);
  });

  group('the next help', () {
    test('a good session takes 2.5 kg away, a leg lift no more', () {
      expect(_next(_help(40, 12)), (37.5, 'progress'));
      expect(_next(_help(40, 12), name: 'Assisted Squat'), (37.5, 'progress'));
      expect(_next(_help(40, 9), asked: 9), (37.5, 'progress'));
      expect(_next(_help(40, 9)), (40.0, 'hold'));
      expect(_next(_help(40, 10), graded: false), (37.5, 'progress'));
      expect(_next(_help(40, 4), graded: false), (42.5, 'backOff'));
    });

    test('never under 2.5 kg of help', () {
      expect(_next(_help(5, 12)), (2.5, 'progress'));
      for (final kg in [4.9, 3.0, 2.5, 1.0]) {
        expect(_next(_help(kg, 12)), (kg, 'hold'));
      }
    });

    test('two bad days give help back, no ceiling; one does not', () {
      final last = _help(10, 1);
      expect(_next(last), (10.0, 'hold'));
      expect(_next(last, sessions: [last, _help(10, 2, 3)]), (12.5, 'backOff'));
      // The other day is judged by its least help, here 9 reps.
      expect(
          _next(last, sessions: [last, _help(20, 2, 3), _help(10, 9, 3)]),
          (10.0, 'hold'));
    });

    test('after a break the help stays, whatever the reps', () {
      expect(_next(_help(40, 12), decay: 0.925), (40.0, 'hold'));
      final last = _help(40, 1);
      expect(_next(last, sessions: [last, _help(40, 1, 3)], decay: 0.5),
          (40.0, 'hold'));
    });
  });

  test('the hardest set: the least help above 0, the fewest reps at it', () {
    final top = topSetOf(
        _sets(_pullUp, [(40, 10), (0, 9), (30, 8), (30, 6), (35, 5), (0, 1)]),
        _now)!;
    expect((top.weight, top.reps, top.lowReps, top.assisted),
        (30.0, 8, 6, true));
    expect(topSetOf(_sets(_pullUp, [(0, 9)]), _now), isNull);
    expect(topSetOf(_sets(_pullUp, [])..remove('sets'), _now), isNull);
    final plain = topSetOf(_sets(_row, [(40, 10), (30, 8), (40, 7)]), _now)!;
    expect((plain.weight, plain.reps, plain.lowReps, plain.assisted),
        (40.0, 10, 7, false));
    expect(topSetOf(_sets(_row, [])..remove('sets'), _now)!.weight, 99);
  });

  group('from logged sessions', () {
    setUp(() async {
      final dir = await setUpHiveForTests();
      addTearDown(() => tearDownHiveForTests(dir));
      setTestClockTo(_now);
      addTearDown(resetTestClock);
    });
    Future<void> off() => HiveService.instance.configBox.put(_off, true);

    Map<String, double> nextPhase(String planName, {String? id}) =>
        ProgressionResolver.resolve(
            phase: 2,
            exerciseNames: [planName],
            repRanges: {planName: '8-12'},
            exerciseIds: {planName: id});

    test('the next phase asks for less help; switched off for more', () async {
      await _log(_pullUp, 2, [(40, 12), (45, 12)]);
      expect(nextPhase(_pullUp), {_pullUp: 37.5});
      await off();
      expect(nextPhase(_pullUp), {_pullUp: 47.5});
      await HiveService.instance.configBox.put(_off, false); // "not off"
      expect(nextPhase(_pullUp), {_pullUp: 37.5});
    });

    test('a lift the plan names otherwise: the logged name decides', () async {
      await _log(_pullUp, 2, [(40, 12)], id: 'G0017');
      expect(nextPhase('Pull Up Machine', id: 'G0017'),
          {'Pull Up Machine': 37.5});
      await _log('Pull Up Machine', 1, [(40, 12)], id: 'G0018');
      expect(nextPhase('Assisted Lat Machine', id: 'G0018'),
          {'Assisted Lat Machine': 42.5});
    });

    LastPerformanceData last(String name) {
      final c = ProviderContainer(overrides: [
        authUserIdTokenProvider.overrideWithValue(kTestUserId),
      ]);
      addTearDown(c.dispose);
      return c.read(lastPerformanceProvider(name));
    }

    test('the TRY line: 2.5 kg less than the first set, or none', () async {
      await _log(_pullUp, 2, [(40, 12)]);
      await _log('Assisted Chin Up', 2, [(4, 12)]);
      await _log(_row, 2, [(40, 12)]);
      expect(last(_pullUp).suggestedWeight, 37.5);
      expect(last('Assisted Chin Up').suggestedWeight, isNull);
      expect(last(_row).suggestedWeight, 42.5);
      await PlanEngineFlags.debugSetLearnedNextLoad(true);
      expect(last(_pullUp).learnedTry!.weight, 37.5);
      await off();
      expect(last(_pullUp).suggestedWeight, 42.5);
      expect(last(_pullUp).learnedTry!.weight, 42.5);
    });

    test('a reduced day prefills the last help, and still hides TRY', () async {
      const data = ActiveWorkoutData(
          readinessLevel: ReadinessLevel.red, sessionDetrainingFactor: 0.825);
      ExerciseData ex(String name) => ExerciseData(
          name: name, sets: '3', reps: '8', weight: '0kg', rest: '90s');
      expect(data.prefillLoadFactor(ex(_pullUp)), 1.0);
      expect(data.effectiveLoadFactor(ex(_pullUp)), 0.825);
      expect(data.prefillLoadFactor(ex(_row)), 0.825);
      await off();
      expect(data.prefillLoadFactor(ex(_pullUp)), 0.825);
    });

    test('no record anywhere; switched off, the most help is one again',
        () async {
      for (final (days, kg) in [(9, 30.0), (6, 40.0), (3, 50.0)]) {
        await _log(_pullUp, days, [(kg, 8)]);
        await _log(_row, days, [(kg, 8)]);
      }
      final box = HiveService.instance.workoutBox;
      List<MapEntry<String, Map<String, dynamic>>> rows() =>
          WorkoutReadService.keyedExlogRows(box).toList();
      Set<String> listed() => {
            for (final p in WorkoutRepository.instance.loadAllExercisePRs())
              p.exerciseName
          };
      Set<String> flagged() => {
            for (final f in prFlagsOf(rows()).entries)
              if (f.value) (box.get(f.key) as Map)['exercise_name'] as String
          };
      expect(listed(), {_row});
      expect(flagged(), {_row});
      expect(BadgeService.countBeatenPrs(rows()), 2);
      await off();
      expect(listed(), {_row, _pullUp});
      expect(flagged(), {_row, _pullUp});
      expect(BadgeService.countBeatenPrs(rows()), 4);
    });

    test('an earned badge stays when its records are gone', () async {
      final badges = BadgeService.instance;
      List<BadgeId> check(int prs) => badges.checkAndUnlock(
          totalWorkouts: 0,
          totalPrs: prs,
          currentStreakWeeks: 0,
          weightLogCount: 0,
          phase1Complete: false,
          hasChattedWithAI: false,
          hasCustomExercise: false);
      expect(check(1), contains(BadgeId.firstPr));
      final before = badges.unlockedCount;
      check(0);
      expect(badges.unlockedCount, before);
    });

    test('no strength history: no plateau, deload or Lift progress entry',
        () async {
      for (var d = 34; d >= 0; d -= 4) {
        await _log(_pullUp, d, [(30.0 + d, 8)]); // getting stronger
        await _log(_row, d, [(40, 8)]);
      }
      final box = HiveService.instance.workoutBox;
      expect(buildE1rmByDate(box, cutoff: '2026-01-01').keys, [_row]);
      expect(DeloadE1rmScan.scan().toString(), isNot(contains(_pullUp)));
      expect(liftsProgress(box, istDateStr(_now)).keys, [_row]);
      await off();
      expect(buildE1rmByDate(box, cutoff: '2026-01-01').keys,
          unorderedEquals([_row, _pullUp]));
      // Left out of the Captain's Log before OI-731, so also switched off.
      expect(liftsProgress(box, istDateStr(_now)).keys, [_row]);
    });

    test('the coach reads the hardest set and what its number means', () async {
      Map<String, dynamic> snap(String name) =>
          AiSnapshotBuilder.snapshotLoggedExercise(
              _sets(name, [(40, 8), (0, 8), (30, 8), (0, 8)]),
              cardioFields: true);
      const note = "the machine's help in kg: less is harder";
      expect(snap(_pullUp)['top_set_weight_kg'], 30);
      expect(snap(_pullUp)['top_set_weight_note'], note);
      expect(snap(_row)['top_set_weight_kg'], 40);
      expect(snap(_row).containsKey('top_set_weight_note'), isFalse);
      final reps = AiSnapshotBuilder.snapshotLoggedExercise(
          _sets(_pullUp, [(0, 8)], 'bodyweight_reps'),
          cardioFields: true);
      expect(reps.containsKey('top_set_weight_note'), isFalse);
      await off();
      expect(snap(_pullUp)['top_set_weight_kg'], 40);
      expect(snap(_pullUp).containsKey('top_set_weight_note'), isFalse);
    });

    test("Home's best lift skips it", () async {
      String? best(List<(String, double)> l) =>
          doneDayBestLift([for (final (n, kg) in l) (name: n, kg: kg)]);
      expect(best([(_pullUp, 60), (_row, 40), ('Leg Curl', 40)]),
          'Cable Row 40kg');
      expect(best([(_pullUp, 60), ('Plank', 0)]), isNull);
      await off();
      expect(best([(_pullUp, 60), (_row, 40)]), '$_pullUp 60kg');
    });
  });
}
