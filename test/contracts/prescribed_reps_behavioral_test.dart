@Timeout(Duration(minutes: 5))
library;

// OI-730 (docs/plans/oi730-prescribed-reps.md, diagnose e3b05d): doing the reps
// the plan asked for counts as success. The plan comes from the real generator,
// the sessions from the real writer, the next phase from the real generator.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/asked_reps_reader.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/progression_resolver.dart';

import '../helpers/hive_test_setup.dart';

/// A Monday.
final _start = DateTime(2026, 3, 2);
DateTime _day(int i) => DateTime(_start.year, _start.month, _start.day + i);

const _off = 'disable_prescribed_reps_progress';

void main() {
  setUp(() async {
    final dir = await setUpHiveForTests();
    addTearDown(() => tearDownHiveForTests(dir));
    addTearDown(resetTestClock);
  });

  Future<void> log(String name, DateTime date, List<(double, int)> sets,
      {String? id}) async {
    final r = await WorkoutWriteService.instance.logExercise(
        date: date,
        exerciseName: name,
        exerciseId: id,
        sets: [for (final (w, r) in sets) ExerciseSet(weightKg: w, reps: r)],
        source: WriteSource.activeWorkout);
    expect(r.success, isTrue, reason: r.errorMessage);
  }

  Future<void> schedule(DateTime date, List<Map<String, dynamic>> exercises) =>
      HiveService.instance.workoutBox.put('schedule_${istDateStr(date)}', {
        'date': istDateStr(date),
        'type': 'workout',
        'status': 'completed',
        'exercises': exercises,
      });

  group('the next phase, from a real plan', () {
    final svc = WorkoutScheduleReadService.instance;

    Future<void> generate(int phase, DateTime start, int days) =>
        svc.generateAndSchedule(
            goal: 'build_muscle',
            equipment: 'full_gym',
            daysPerWeek: days,
            startDate: start,
            experienceLevel: 'intermediate',
            phase: phase);

    /// The starting weight of every lift of the stored plan.
    Map<String, double> weights() {
      final plan = HiveService.instance.workoutBox.get('current_plan') as Map;
      return {
        for (final w in plan['week_plans'] as List)
          for (final d in (w as Map)['workout_days'] as List)
            for (final e in (d as Map)['exercises'] as List)
              if ((e as Map)['suggested_weight'] != null)
                e['exercise_name'] as String:
                    (e['suggested_weight'] as num).toDouble(),
      };
    }

    for (final (days, withId) in [(3, false), (4, true), (5, false)]) {
      test('$days days a week, done as asked: every lift starts heavier',
          () async {
        for (final r in (jsonDecode(File('assets/data/exercise_library.json')
                .readAsStringSync()) as List)
            .whereType<Map>()) {
          await HiveService.instance.exerciseBox.put(
              (r['id'] ?? r['name']).toString(), Map<String, dynamic>.from(r));
        }
        setTestClockTo(_day(0).add(const Duration(hours: 8)));
        await generate(1, _start, days);

        final last = <String, int>{};
        for (var i = 0; i < 28; i++) {
          final row = HiveService.instance.workoutBox
              .get('schedule_${istDateStr(_day(i))}') as Map;
          if (row['type'] != 'workout') continue;
          for (final e in (row['exercises'] as List).cast<Map>()) {
            final reps = int.tryParse('${e['reps']}');
            if (e['logging_type'] != 'weight_reps' || reps == null) continue;
            final name = e['exercise_name'] as String;
            await log(name, _day(i), [
              for (var s = 0; s < (e['sets'] as num).toInt(); s++) (20, reps),
            ], id: withId ? e['exercise_id'] as String? : null);
            last[name] = i;
          }
        }

        setTestClockTo(_day(28).add(const Duration(hours: 8)));
        await generate(2, _day(28), days);
        final on = weights();
        await HiveService.instance.configBox.put(_off, true);
        await generate(2, _day(28), days);
        final off = weights();

        final both = last.keys.where(on.containsKey).toList();
        expect(both.length, greaterThan(5), reason: 'the plan keeps lifts');
        for (final name in both) {
          expect(on[name], anyOf(22.0, 22.5, 25.0), reason: name);
        }
        // Before: held, or cut because the plan's other week left it out.
        expect(both.where((n) => off[n] == 20.0), isNotEmpty);
        final left = both.where((n) => 28 - last[n]! > 7);
        for (final name in left) {
          expect(off[name], lessThan(on[name]!), reason: name);
        }
        if (days != 4) {
          expect(left.where((n) => off[n] == 18.5), isNotEmpty);
        }
      });
    }

    test('building again without a new session changes nothing', () async {
      await HiveService.instance.exerciseBox.put('x', {
        'id': 'x', 'name': 'Cable Row', 'rep_range': '8-12', //
      });
      setTestClockTo(_day(3));
      await schedule(_day(1), [
        {'exercise_name': 'Cable Row', 'reps': '10'},
      ]);
      await log('Cable Row', _day(1), [(40, 10)]);
      Map<String, double> next() => ProgressionResolver.resolve(
          phase: 2,
          exerciseNames: ['Cable Row'],
          repRanges: {'Cable Row': '8-12'});
      expect(next(), {'Cable Row': 42.5});
      expect(next(), {'Cable Row': 42.5});
    });
  });

  group('the gap the plan made itself', () {
    /// The lift [gap] days ago, and another lift on each day of [others].
    Future<double> after(int gap, List<int> others) async {
      await HiveService.instance.workoutBox.clear();
      final today = _day(60);
      setTestClockTo(today.add(const Duration(hours: 8)));
      DateTime ago(int d) => DateTime(today.year, today.month, today.day - d);
      await log('Cable Row', ago(gap), [(40, 9)]);
      for (final o in others) {
        await log('Bench Press', ago(o), [(40, 9)]);
      }
      return ProgressionResolver.resolve(
          phase: 2,
          exerciseNames: ['Cable Row'],
          repRanges: {'Cable Row': '8-12'})['Cable Row']!;
    }

    test('8 to 17 days, with two training days in the last 7: not cut',
        () async {
      expect(await after(7, []), 40, reason: 'never cut');
      expect(await after(8, [1, 3]), 40);
      expect(await after(17, [1, 7]), 40);
      expect(await after(18, [1, 3]), 37, reason: 'a real gap of this lift');
    });

    test('one training day, or none in the last 7: cut as before', () async {
      expect(await after(12, [1]), 37);
      expect(await after(12, [1, 8]), 37);
      expect(await after(12, [8, 9]), 37);
      expect(await after(12, []), 37);
    });

    test('a loaded lift has to be logged; the switch off cuts as before',
        () async {
      await after(12, []);
      for (final d in [1, 3]) {
        await HiveService.instance.workoutBox.put('exlog_run_$d', {
          'exercise_name': 'Run', 'logging_type': 'cardio', //
          'date': istDateStr(_day(60 - d)),
        });
      }
      Map<String, double> next() => ProgressionResolver.resolve(
          phase: 2,
          exerciseNames: ['Cable Row'],
          repRanges: {'Cable Row': '8-12'});
      expect(next(), {'Cable Row': 37.0});
      expect(await after(12, [1, 3]), 40);
      await HiveService.instance.configBox.put(_off, true);
      expect(next(), {'Cable Row': 37.0});
      await HiveService.instance.configBox.delete(_off);
      await HiveService.instance.configBox
          .put('disable_graded_progression', true);
      expect(next(), {'Cable Row': 37.0}, reason: 'it needs the graded rule');
    });
  });

  group('askedRepsOf', () {
    Future<int?> asked(Object? exercises,
        {Map<String, dynamic> log = const {}}) async {
      await HiveService.instance.workoutBox.put(
          'schedule_2026-03-02', {'type': 'workout', 'exercises': exercises});
      return askedRepsOf({
        'date': '2026-03-02',
        'exercise_name': 'Cable Row',
        'exercise_id': 'G1',
        ...log,
      });
    }

    const row = {'exercise_name': 'Cable Row', 'exercise_id': 'G1'};

    test('the number of this lift on that day', () async {
      expect(await asked([{...row, 'reps': '10'}]), 10);
      expect(await asked([{...row, 'reps': 8}]), 8);
      expect(
          await asked([
            {'exercise_name': 'Bench Press', 'exercise_id': 'G2', 'reps': '5'},
            {...row, 'reps': '10'},
          ]),
          10);
      expect(
          await asked([{...row, 'reps': '10'}],
              log: {'date': '2026-03-02T09:00:00.000'}),
          10);
    });

    test('by name without an id, by id after a rename', () async {
      expect(
          await asked([{'exercise_name': 'Cable Row', 'reps': '10'}],
              log: {'exercise_id': null}),
          10);
      expect(
          await asked([{...row, 'exercise_name': 'Seated Row', 'reps': '10'}]),
          10);
      expect(
          await asked([{'exercise_name': 'Bench Press', 'reps': '10'}],
              log: {'exercise_id': null}),
          isNull);
      expect(
          await asked([{'exercise_id': '', 'exercise_name': '', 'reps': '10'}],
              log: {'exercise_id': '', 'exercise_name': ''}),
          isNull);
    });

    test('not one whole number for exactly this lift: not known', () async {
      for (final reps in ['8-12', '30s', 'AMRAP', '', '0', '-5', 0, 10.5, null]) {
        expect(await asked([{...row, 'reps': reps}]), isNull, reason: '$reps');
      }
      expect(await asked([{...row, 'reps': '10'}, {...row, 'reps': '6'}]),
          isNull);
      expect(await asked([{...row, 'reps': '10', 'swapped_via': 'ai_coach'}]),
          isNull);
      expect(await asked(null), isNull);
      expect(await asked(['x']), isNull);
      expect(await asked([{...row, 'reps': '10'}], log: {'date': '2026-03-03'}),
          isNull);
      expect(await asked([{...row, 'reps': '10'}], log: {'date': null}), isNull);
      expect(await asked([{...row, 'reps': '10'}], log: {'date': '2026'}), isNull);
    });
  });
}
