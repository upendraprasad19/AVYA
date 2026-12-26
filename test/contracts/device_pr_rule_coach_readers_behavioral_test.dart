// OI-538 Landing 4e-i-b2a-ii (plan docs/plans/2026-12-01-coach-parity-l4.md
// "4e-i-b2a-ii", v6 + v6.1 + v6.2): the coach's PR reads follow the app's ONE
// PR rule (`prFlagDetailsOf`) instead of the stored `is_pr` flag. Since
// 4e-i-b3-ii-a there is no switch and no stored-flag fallback: an unavailable
// rule sends no PR key at all (no row `is_pr`, no summary keys).
//
// Behavioural, on real Hive, with the test clock on Friday 2026-11-27 10:00
// IST (a day the real `DateTime.now()` is not). The box's stored flags
// CONTRADICT the rule (as b2a-i's readers test), so every assertion tells the
// rule from the stored flag. Rows are seeded in the exlog writer's shape
// (`exercise_name`, `date`, `logging_type`, `sets[]`, `is_pr`).
@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/badge_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/services/ai_snapshot_builder.dart';
import 'package:icanbefitter/features/home/providers/device_pr_flags_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';

import '../helpers/hive_test_setup.dart';

/// Friday 2026-11-27 10:00 IST.
final _clock = DateTime.utc(2026, 11, 27, 4, 30);
const _today = '2026-11-27';
const _yday = '2026-11-26';

AiSnapshotBuilder get _b => AiSnapshotBuilder.instance;

Map<String, dynamic> _weighted(String name, String date, double kg,
        {required bool storedPr, int reps = 5, List<Map>? sets}) =>
    {
      'exercise_name': name,
      'date': date,
      'logging_type': 'weight_reps',
      'weight_kg': kg,
      'reps_completed': reps,
      'set_number': 1,
      'is_pr': storedPr,
      'updated_at_ms': 1,
      'sets': sets ??
          [
            {'weight_kg': kg, 'reps': reps},
          ],
    };

Future<void> _put(String key, Map<String, dynamic> row) async {
  final box = HiveService.instance.workoutBox;
  await box.put(key, row);
  final date = row['date'];
  if (date is! String) return;
  final indexKey = 'exercise_log_index_$date';
  final index = List<String>.from((box.get(indexKey) as List?) ?? const []);
  if (!index.contains(key)) index.add(key);
  await box.put(indexKey, index);
}

Future<void> _schedule(String date) =>
    HiveService.instance.workoutBox.put('schedule_$date', {
      'date': date,
      'type': 'workout',
      'status': 'planned',
      'workout_name': 'Push Day',
      'exercises': [
        {'exercise_name': 'Bench Press', 'sets': 3, 'reps': '8-12'},
      ],
    });

/// By the rule: yesterday's bench (100, first log) IS a PR, today's bench
/// (90) is not, today's squat (82.5, first log) IS. The stored flags say the
/// opposite of each.
Future<void> _seedContradiction() async {
  await _schedule(_today);
  await _schedule(_yday);
  await _put('exlog_${_yday}_bench',
      _weighted('Bench Press', _yday, 100, storedPr: false));
  await _put('exlog_${_today}_bench',
      _weighted('Bench Press', _today, 90, storedPr: true, reps: 7));
  await _put('exlog_${_today}_squat',
      _weighted('Squat', _today, 82.5, storedPr: false, reps: 6));
}

Map<String, bool> _rowPrs(Map<String, dynamic> ctx, String slot) => {
      for (final e in ((ctx[slot] as Map)['exercises'] as List))
        (e as Map)['name'] as String: e['is_pr'] as bool,
    };

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await setUpHiveForTests();
    setTestClockTo(_clock);
  });

  tearDown(() async {
    resetTestClock();
    await tearDownHiveForTests(tempDir);
  });

  test('the test clock is not the real day', () {
    expect(istDateStr(nowWall()), _today);
    expect(istDateStr(DateTime.now()), isNot(_today));
  });

  group('B: today / yesterday exercise rows', () {
    test('ON: each row says what the rule says, never the stored flag',
        () async {
      await _seedContradiction();
      final ctx = _b.buildAiContext();
      expect(_rowPrs(ctx, 'today_workout'),
          {'Bench Press': false, 'Squat': true});
      expect(_rowPrs(ctx, 'yesterday_workout'), {'Bench Press': true});
    });

    test('4e-i-b3-ii-a: a stored disable_device_pr_rule is ignored (no switch)',
        () async {
      await _seedContradiction();
      await HiveService.instance.configBox.put('disable_device_pr_rule', true);
      final ctx = _b.buildAiContext();
      expect(_rowPrs(ctx, 'today_workout'),
          {'Bench Press': false, 'Squat': true});
      expect(_rowPrs(ctx, 'yesterday_workout'), {'Bench Press': true});
    });

    test('4e-i-b3-ii-a: an unavailable rule sends no row is_pr and no PR '
        'summary keys (never the stored flags, never an empty summary)',
        () async {
      await _seedContradiction();
      AiSnapshotBuilder.debugPrFlagsBuildOverride =
          () => throw StateError('box closed');
      try {
        final ctx = _b.buildAiContext();
        for (final slot in ['today_workout', 'yesterday_workout']) {
          for (final e in ((ctx[slot] as Map)['exercises'] as List)) {
            expect((e as Map).containsKey('is_pr'), isFalse,
                reason: '$slot ${e['name']}');
          }
        }
        expect(ctx.containsKey('pr_timeline_summary'), isFalse);
        expect(ctx.containsKey('recent_pr_exercise'), isFalse);
        expect(ctx.containsKey('recent_pr_weight'), isFalse);
      } finally {
        AiSnapshotBuilder.debugPrFlagsBuildOverride = null;
      }
    });

    test('ON: an index key the rule did not see is not a PR (no stored leak)',
        () async {
      await _schedule(_today);
      // A row the rule cannot value (no positive weight), stored true.
      await _put('exlog_${_today}_x', {
        'exercise_name': 'Plank Hold',
        'date': _today,
        'logging_type': 'weight_reps',
        'weight_kg': 0,
        'is_pr': true,
        'sets': [
          {'weight_kg': 0, 'reps': 0},
        ],
      });
      final ctx = _b.buildAiContext();
      expect(_rowPrs(ctx, 'today_workout'), {'Plank Hold': false});
    });

    test('ON: an index key outside the rule (not exlog_) is not a PR', () async {
      await _schedule(_today);
      // A legacy index entry whose key the rule's box read never sees.
      final box = HiveService.instance.workoutBox;
      await box.put('legacy_curl',
          _weighted('Legacy Curl', _today, 20, storedPr: true));
      await box.put('exercise_log_index_$_today', ['legacy_curl']);
      expect(_rowPrs(_b.buildAiContext(), 'today_workout'),
          {'Legacy Curl': false});
    });

    test('the rule read: a throw gives unavailable, never a failed build',
        () {
      var calls = 0;
      final thrown = AiSnapshotBuilder.snapshotPrFlagsOf(
          build: () {
            calls++;
            throw StateError('box closed');
          });
      expect(calls, 1);
      expect(identical(thrown, DevicePrFlags.unavailable), isTrue);
      final on = AiSnapshotBuilder.snapshotPrFlagsOf(
          build: () => {'exlog_x': PrFlag.none});
      expect(on.ruleOn, isTrue);
      expect(on.byKey.keys, ['exlog_x']);
    });

    test('the static with no flag sends no is_pr (never the stored one)', () {
      final row = _weighted('Bench Press', _today, 90, storedPr: true);
      expect(
          AiSnapshotBuilder.snapshotLoggedExercise(row, cardioFields: true)
              .containsKey('is_pr'),
          isFalse);
      expect(
          AiSnapshotBuilder.snapshotLoggedExercise(row,
              cardioFields: true, isPr: false)['is_pr'],
          false);
    });
  });

  group('D: pr_timeline_summary and the top-level fields', () {
    test('ON: the rule\'s flagged rows, newest day first, with value and text',
        () async {
      await _seedContradiction();
      final ctx = _b.buildAiContext();
      final s = ctx['pr_timeline_summary'] as Map;
      expect(s['total_prs'], 2);
      expect(s['recent_prs'], [
        {
          'exercise': 'Squat',
          'set_date': _today,
          'pr_value': 82.5,
          'pr_unit': 'kg',
          'text': '82.5 kg',
          'weight': 82.5,
          'reps': 6,
        },
        {
          'exercise': 'Bench Press',
          'set_date': _yday,
          'pr_value': 100.0,
          'pr_unit': 'kg',
          'text': '100 kg',
          'weight': 100.0,
          'reps': 5,
        },
      ]);
      expect(ctx['recent_pr_exercise'], 'Squat');
      expect(ctx['recent_pr_weight'], 82.5);
      // v6.1: no new top-level keys.
      expect(ctx.containsKey('recent_pr_text'), isFalse);
      expect(ctx.containsKey('recent_pr_date'), isFalse);
    });

    test('unavailable flags give no summary (null), never the stored flags',
        () async {
      await _seedContradiction();
      expect(_b.prTimelineSummaryForTest(DevicePrFlags.unavailable), isNull);
    });

    test('ON: no PR at all gives explicit nulls on top and an empty list',
        () async {
      final ctx = _b.buildAiContext();
      expect(ctx['pr_timeline_summary'], {'total_prs': 0, 'recent_prs': []});
      expect(ctx.containsKey('recent_pr_exercise'), isTrue);
      expect(ctx['recent_pr_exercise'], isNull);
      expect(ctx['recent_pr_weight'], isNull);
    });

    test('ON: a non-weighted PR has a null weight and null reps', () async {
      await _put('exlog_${_yday}_pull', {
        'exercise_name': 'Pull Up',
        'date': _yday,
        'logging_type': 'bodyweight_reps',
        'reps_completed': 12,
        'is_pr': false,
        'sets': [
          {'reps': 12},
        ],
      });
      final s = _b.buildAiContext()['pr_timeline_summary'] as Map;
      final e = (s['recent_prs'] as List).single as Map;
      expect(e['exercise'], 'Pull Up');
      expect(e['pr_unit'], 'reps');
      expect(e['pr_value'], 12.0);
      expect(e['weight'], isNull);
      expect(e['reps'], isNull);
    });

    test('ON: at most 5, ties on the day ordered by name key', () async {
      for (var i = 0; i < 7; i++) {
        final name = 'Lift ${String.fromCharCode(71 - i)}'; // G..A
        await _put('exlog_${_yday}_$i',
            _weighted(name, _yday, 50.0 + i, storedPr: false));
      }
      final s = _b.buildAiContext()['pr_timeline_summary'] as Map;
      expect(s['total_prs'], 7);
      expect([for (final e in s['recent_prs'] as List) (e as Map)['exercise']],
          ['Lift A', 'Lift B', 'Lift C', 'Lift D', 'Lift E']);
    });

    for (final (kg, reps) in [('a', 'b'), ('b', 'a')]) {
      test('OI-761: kilos (row $kg) and reps (row $reps) of one name: one count '
          'a day, and the coach names what the PR list does', () async {
        Map<String, dynamic> repsRow(String day, int n) => {
              ..._weighted('Dips', day, 0, storedPr: false, reps: n),
              'logging_type': 'bodyweight_reps',
            };
        await _put('exlog_2026-11-20_$kg',
            _weighted('Dips', '2026-11-20', 10, storedPr: false));
        await _put('exlog_2026-11-21_$reps', repsRow('2026-11-21', 11));
        await _put('exlog_2026-11-22_$kg',
            _weighted('Dips', '2026-11-22', 12, storedPr: false));
        await _put('exlog_2026-11-22_$reps', repsRow('2026-11-22', 14));
        final s = _b.buildAiContext()['pr_timeline_summary'] as Map;
        expect(s['total_prs'], 3, reason: 'two marks of one day count once');
        expect(BadgeService.countBeatenPrs(WorkoutReadService.keyedExlogRows(
            HiveService.instance.workoutBox)), 1,
            reason: 'both raised their own record, on one day');
        expect(WorkoutRepository.instance.loadAllExercisePRs().single
            .formattedValue, '12 kg');
        expect(((s['recent_prs'] as List).single as Map)['text'], '12 kg');
        expect([
          for (final r in _b.ruleExerciseHistoryForTest('dips'))
            (r['date'], r['text'], r['is_pr'])
        ], [
          ('2026-11-22', '12 kg', true),
          ('2026-11-21', '11 reps', true),
          ('2026-11-20', '10 kg', true),
        ], reason: '14 reps are not more than 12 kg');
        await _put('exlog_2026-11-24_a', repsRow('2026-11-24', 20));
        await _put('exlog_2026-11-24_b', repsRow('2026-11-24', 25));
        final last = _b.buildAiContext()['pr_timeline_summary'] as Map;
        expect(((last['recent_prs'] as List).single as Map)['text'], '25 reps');
        expect(
            _b.ruleExerciseHistoryForTest('dips').first['text'], '25 reps');
      });
    }

    test('ON: per name the newest flagged day (an older PR day loses)',
        () async {
      await _put('exlog_2026-11-20_b',
          _weighted('Bench Press', '2026-11-20', 80, storedPr: false));
      await _put('exlog_2026-11-24_b',
          _weighted('Bench Press', '2026-11-24', 85, storedPr: false));
      final s = _b.buildAiContext()['pr_timeline_summary'] as Map;
      expect(s['total_prs'], 2);
      final e = (s['recent_prs'] as List).single as Map;
      expect(e['set_date'], '2026-11-24');
      expect(e['pr_value'], 85.0);
    });

    test('two flagged rows of one name on one day: the first walked stays',
        () async {
      final box = HiveService.instance.workoutBox;
      await box.put('exlog_a', _weighted('Squat', _yday, 70, storedPr: false));
      await box.put('exlog_b', _weighted('squat ', _yday, 80, storedPr: false));
      PrFlag f(double kg) => PrFlag(isPr: true, value: (
            value: kg,
            loggingType: 'weight_reps',
            unit: 'kg',
            statedUnit: null,
          ));
      final s = _b.prTimelineSummaryForTest(DevicePrFlags(
          ruleOn: true,
          builtAtMs: 1,
          byKey: {'exlog_a': f(70), 'exlog_b': f(80)}))!;
      final e = (s['recent_prs'] as List).single as Map;
      expect(e['exercise'], 'Squat');
      expect(e['pr_value'], 70.0);
    });

    test('malformed flagged rows are skipped, not fatal', () async {
      final box = HiveService.instance.workoutBox;
      await box.put('exlog_s', 'not a map');
      await box.put('exlog_blank', _weighted('  ', _yday, 70, storedPr: false));
      await box.put('exlog_ok', _weighted('Squat', _yday, 70, storedPr: false));
      const v = (
        value: 70.0,
        loggingType: 'weight_reps',
        unit: 'kg',
        statedUnit: null,
      );
      final flags = DevicePrFlags(ruleOn: true, builtAtMs: 1, byKey: {
        'exlog_s': const PrFlag(isPr: true, value: v, nameKey: 's', day: _yday),
        'exlog_blank': const PrFlag(isPr: true, value: v, nameKey: 'blank', day: _yday),
        'exlog_ok': const PrFlag(isPr: true, value: v, nameKey: 'ok', day: _yday),
        'exlog_absent': const PrFlag(isPr: true, value: v, nameKey: 'absent', day: _yday),
      });
      final s = _b.prTimelineSummaryForTest(flags)!;
      expect(s['total_prs'], 4);
      expect([for (final e in s['recent_prs'] as List) (e as Map)['exercise']],
          ['Squat']);
    });

    test('a throw in the summary gives no summary for that build (never the '
        'stored flags)',
        () async {
      final box = HiveService.instance.workoutBox;
      // A flagged row whose map has a non-String key: the copy throws.
      await box.put('exlog_bad', {1: 'x'});
      await box.put('exlog_old',
          _weighted('Bench Press', _yday, 90, storedPr: true));
      const v = (
        value: 100.0,
        loggingType: 'weight_reps',
        unit: 'kg',
        statedUnit: null,
      );
      final flags = DevicePrFlags(
          ruleOn: true,
          builtAtMs: 1,
          byKey: {'exlog_bad': const PrFlag(isPr: true, value: v)});
      expect(_b.prTimelineSummaryForTest(flags), isNull);
    });

    test('+Infinity: the build does not throw, the numbers are null', () async {
      await _schedule(_today);
      await _put('exlog_${_today}_inf', {
        'exercise_name': 'Leg Press',
        'date': _today,
        'logging_type': 'weight_reps',
        'weight_kg': double.infinity,
        'reps_completed': 5,
        'is_pr': false,
        'sets': [
          {'weight_kg': double.infinity, 'reps': 5},
        ],
      });
      final ctx = _b.buildAiContext();
      expect(() => jsonEncode(ctx), returnsNormally);
      final e = ((ctx['pr_timeline_summary'] as Map)['recent_prs'] as List)
          .single as Map;
      expect(e['exercise'], 'Leg Press');
      expect(e['pr_value'], isNull);
      expect(e['weight'], isNull);
      expect(e['reps'], isNull);
      expect(e['text'], '');
      final row = ((ctx['today_workout'] as Map)['exercises'] as List).single
          as Map;
      expect(row.containsKey('top_set_weight_kg'), isFalse);
      expect(row['is_pr'], true);
      // Home's PR list prints a non-finite PR as '' (it used to throw).
      expect(ctx['personal_records'], [
        {'exercise': 'Leg Press', 'value': '', 'date': _today},
      ]);
      final enriched =
          _b.enrichContextForQuery('how is my leg press lately', ctx);
      expect(() => jsonEncode(enriched), returnsNormally);
    });

    test('formattedValue is total for a non-finite value', () {
      for (final unit in ['kg', 'reps', 'sec', 'km']) {
        for (final v in [double.infinity, double.negativeInfinity, double.nan]) {
          final pr = ExercisePR(
              exerciseName: 'X',
              loggingType: unit == 'km' ? 'distance' : 'weight_reps',
              bestValue: v,
              date: DateTime(2026),
              unit: unit);
          expect(pr.formattedValue, '', reason: '$unit $v');
        }
      }
      expect(
          ExercisePR(
                  exerciseName: 'X',
                  loggingType: 'weight_reps',
                  bestValue: 82.5,
                  date: DateTime(2026))
              .formattedValue,
          '82.5 kg');
    });

    test('aggregateDistanceKm: a non-finite value is none, an overflow is '
        'Infinity, the rounding is the server port\'s (pr_value.ts)', () {
      double km(Object sets, [Object? top]) =>
          WorkoutReadService.aggregateDistanceKm(
              {'sets': sets, 'distance_km': ?top});
      expect(
          km([
            {'distance_km': double.infinity},
            {'distance_km': 2.5},
          ]),
          2.5);
      // 1e308 km * 1000 overflows: Infinity, as `Math.round(Infinity)/1000`.
      expect(
          km([
            {'distance_km': 1e308},
          ]),
          double.infinity);
      // Two finite sets whose SUM overflows.
      expect(
          km([
            {'distance_km': 1.5e308},
            {'distance_km': 1.5e308},
          ]),
          double.infinity);
      // Past the int64 range: Math.round keeps the value; round() clamped it.
      expect(
          km([
            {'distance_km': 1e19},
          ]),
          1e19);
      expect(km(const [], double.infinity), 0);
      expect(km(const [], 1e300), 1e300);
      expect(km(const [], 1e306), double.infinity);
      expect(km(const [], 3.25), 3.25);
      expect(km(const [], 1.2346), 1.235);
    });

    test('snapshotLoggedExercise omits an infinite distance', () {
      final row = AiSnapshotBuilder.snapshotLoggedExercise({
        'exercise_name': 'Sled',
        'logging_type': 'distance',
        'sets': [
          {'distance_km': double.infinity, 'weight_kg': double.infinity},
        ],
      }, cardioFields: true);
      expect(row.containsKey('distance_km'), isFalse);
      expect(row.containsKey('top_set_weight_kg'), isFalse);
      // A finite distance whose sum overflows is Infinity: omitted too.
      final over = AiSnapshotBuilder.snapshotLoggedExercise({
        'exercise_name': 'Sled',
        'logging_type': 'distance',
        'sets': [
          {'distance_km': 1.5e308},
          {'distance_km': 1.5e308},
        ],
      }, cardioFields: true);
      expect(over.containsKey('distance_km'), isFalse);
      expect(() => jsonEncode(over), returnsNormally);
      expect(() => jsonEncode(row), returnsNormally);
    });
  });

  group('E: exercise_history', () {
    test('ON: the rule\'s value, text and flag per day, newest first',
        () async {
      await _seedContradiction();
      final ctx = _b.enrichContextForQuery(
          'how is my bench press lately', _b.buildAiContext());
      final h = ctx['exercise_history'] as Map;
      expect(h['exercise'], 'bench press');
      expect(h['records'], [
        {
          'exercise': 'Bench Press',
          'date': _today,
          'value': 90.0,
          'unit': 'kg',
          'text': '90 kg',
          'is_pr': false,
        },
        {
          'exercise': 'Bench Press',
          'date': _yday,
          'value': 100.0,
          'unit': 'kg',
          'text': '100 kg',
          'is_pr': true,
        },
      ]);
    });

    for (final (label, utc) in [
      ('18:31 IST', DateTime.utc(2026, 11, 27, 13, 1)),
      ('00:01 IST', DateTime.utc(2026, 11, 26, 18, 31)),
    ]) {
      test('the 90th day is in and the 91st out at $label', () async {
        setTestClockTo(utc);
        final cutoff =
            istDateStr(nowWall().subtract(const Duration(days: 90)));
        final before = istDateStr(
            nowWall().subtract(const Duration(days: 91)));
        await _put('exlog_in', _weighted('Squat', cutoff, 60, storedPr: false));
        await _put('exlog_out', _weighted('Squat', before, 70, storedPr: false));
        final r = _b.ruleExerciseHistoryForTest('squat');
        expect([for (final e in r) e['date']], [cutoff]);
      });
    }

    test('one row per day: the best value, the first walked on a tie',
        () async {
      await _put('exlog_a', _weighted('Squat', _yday, 80, storedPr: false));
      await _put('exlog_b', _weighted('Squat', _yday, 100, storedPr: false));
      await _put('exlog_c', _weighted('Squat', _yday, 100, storedPr: false));
      final r = _b.ruleExerciseHistoryForTest('squat');
      expect(r.length, 1);
      expect(r.single['value'], 100.0);
      expect(r.single['is_pr'], true,
          reason: 'the first walked 100 is the flagged one');
    });

    test('caps: 10 days per name, 20 in all, by day then name key', () async {
      for (final name in ['Bench Press', 'Overhead Press', 'Leg Press']) {
        for (var i = 1; i <= 12; i++) {
          final day = istDateStr(nowWall().subtract(Duration(days: i)));
          await _put('exlog_${day}_$name',
              _weighted(name, day, 40.0 + i, storedPr: false));
        }
      }
      final r = _b.ruleExerciseHistoryForTest('press');
      expect(r.length, 20);
      // Day 1 .. day 7 for all three names (21 rows) cut at 20: the newest
      // first, inside a day bench < leg < overhead.
      final days = [for (final e in r) e['date'] as String];
      expect(days, [...days]..sort((a, b) => b.compareTo(a)));
      expect([for (final e in r.take(3)) e['exercise']],
          ['Bench Press', 'Leg Press', 'Overhead Press']);
      final perName = <String, int>{};
      for (final e in _b.ruleExerciseHistoryForTest('bench press')) {
        perName.update(e['exercise'] as String, (n) => n + 1, ifAbsent: () => 1);
      }
      expect(perName, {'Bench Press': 10});
    });

    test('an exact name key wins over substring siblings; none, every match',
        () async {
      await _put('exlog_1', _weighted('Squat', _yday, 80, storedPr: false));
      await _put('exlog_2', _weighted('Front Squat', _yday, 60, storedPr: false));
      await _put('exlog_3', _weighted('Hammer Curl', _yday, 12, storedPr: false));
      await _put('exlog_4', _weighted('Bicep Curl', _yday, 10, storedPr: false));
      expect([for (final e in _b.ruleExerciseHistoryForTest('squat')) e['exercise']],
          ['Squat']);
      expect([for (final e in _b.ruleExerciseHistoryForTest('curl')) e['exercise']],
          ['Bicep Curl', 'Hammer Curl']);
      expect(_b.ruleExerciseHistoryForTest('deadlift'), isEmpty);
    });

    test('the matched group answers as the whole-box rule does (cardio km mix)',
        () async {
      final rows = <String, Map<String, dynamic>>{
        'exlog_r1': {
          'exercise_name': 'Rowing',
          'date': '2026-11-20',
          'logging_type': 'cardio',
          'is_pr': false,
          'sets': [
            {'duration_seconds': 600},
          ],
        },
        'exlog_r2': {
          'exercise_name': 'Rowing',
          'date': '2026-11-22',
          'logging_type': 'cardio',
          'is_pr': false,
          'sets': [
            {'duration_seconds': 300, 'distance_km': 1.2},
          ],
        },
        'exlog_r3': {
          'exercise_name': 'Rowing',
          'date': '2026-11-24',
          'logging_type': 'cardio',
          'is_pr': false,
          'sets': [
            {'duration_seconds': 900, 'distance_km': 2.5},
          ],
        },
        'exlog_b1': _weighted('Bench Press', '2026-11-21', 80, storedPr: true),
        'exlog_b2': _weighted('Bench Press', '2026-11-23', 70, storedPr: true),
      };
      for (final e in rows.entries) {
        await _put(e.key, e.value);
      }
      final whole = prFlagDetailsOf(
          WorkoutReadService.keyedExlogRows(HiveService.instance.workoutBox)
              .toList());
      final dayToKey = {
        for (final e in rows.entries)
          if (e.value['exercise_name'] == 'Rowing') e.value['date']: e.key,
      };
      final r = _b.ruleExerciseHistoryForTest('rowing');
      // Rowing has km, so its no-km day has no value (as in the whole-box run)
      // and no record.
      expect(whole['exlog_r1']!.value, isNull);
      expect([for (final e in r) e['date']], ['2026-11-24', '2026-11-22']);
      for (final rec in r) {
        final f = whole[dayToKey[rec['date']]]!;
        expect(rec['is_pr'], f.isPr, reason: '${rec['date']}');
        expect(rec['text'], f.text, reason: '${rec['date']}');
        expect(rec['unit'], f.value!.unit);
      }
      expect(r.first['unit'], 'km');
    });

    test('the window reads the wall clock, not DateTime.now()', () async {
      // 100 days before the test clock; inside 90 days of the real clock
      // only if the real day were the test day (it is not: test 1).
      final old =
          istDateStr(nowWall().subtract(const Duration(days: 100)));
      await _put('exlog_old', _weighted('Squat', old, 60, storedPr: false));
      expect(_b.ruleExerciseHistoryForTest('squat'), isEmpty);
    });
  });

  group('C: exercisePrRepsAtValue', () {
    Map<String, dynamic> r(Object? sets,
            {String type = 'weight_reps', int? reps, int? setNumber}) =>
        {
          'logging_type': type,
          'sets': ?sets,
          'reps_completed': ?reps,
          'set_number': ?setNumber,
        };

    test('the most reps at the value (5 vs 8 gives 8)', () {
      expect(
          exercisePrRepsAtValue(
              r([
                {'weight_kg': 100, 'reps': 5},
                {'weight_kg': 90, 'reps': 12},
                {'weight_kg': 100, 'reps': 8},
              ]),
              100),
          8);
    });
    test('no set at the value is null (never the sum)', () {
      expect(
          exercisePrRepsAtValue(
              r([
                {'weight_kg': 90, 'reps': 5},
              ], reps: 15),
              100),
          isNull);
    });
    test('a two-set row with no sets[] is null (never one set\'s reps)', () {
      expect(exercisePrRepsAtValue(r(null, reps: 8, setNumber: 2), 100),
          isNull);
    });
    test('a restored multi-set row with no sets[] is null', () {
      expect(exercisePrRepsAtValue(r(null, reps: 24, setNumber: 3), 100),
          isNull);
    });
    test('a legacy single-set row reads reps_completed', () {
      expect(exercisePrRepsAtValue(r(null, reps: 6, setNumber: 1), 100), 6);
      expect(exercisePrRepsAtValue(r(const [], reps: 6), 100), 6);
      expect(exercisePrRepsAtValue(r(null, reps: 0, setNumber: 1), 100),
          isNull);
    });
    test('a non-weighted type is null, even with a set at the value', () {
      for (final type in ['bodyweight_reps', 'timed', 'cardio', 'distance']) {
        expect(
            exercisePrRepsAtValue(
                r([
                  {'weight_kg': 10, 'reps': 10},
                ], type: type),
                10),
            isNull,
            reason: type);
        expect(exercisePrRepsAtValue(r(null, type: type, reps: 12), 12),
            isNull,
            reason: '$type single-set');
      }
    });
    test('a set at the value with 0 reps is not a rep count', () {
      expect(
          exercisePrRepsAtValue(
              r([
                {'weight_kg': 100, 'reps': 0},
              ]),
              100),
          isNull);
    });
    test('weighted_bodyweight reads its sets', () {
      expect(
          exercisePrRepsAtValue(
              r([
                {'weight_kg': 20, 'reps': 6},
              ], type: 'weighted_bodyweight'),
              20),
          6);
    });
    test('a String reps value is null, no throw', () {
      expect(
          exercisePrRepsAtValue(
              r([
                {'weight_kg': 100, 'reps': '5'},
              ]),
              100),
          isNull);
    });
    test('sets all at weight 0 with a top-level weight is null', () {
      final row = r([
        {'weight_kg': 0, 'reps': 5},
        {'weight_kg': 0, 'reps': 5},
      ], reps: 10)
        ..['weight_kg'] = 100;
      expect(exercisePrRepsAtValue(row, 100), isNull);
    });
    test('a sets_detail-only multi-set row is null', () {
      final row = r(null, reps: 15)
        ..['sets_detail'] = [
          {'weight_kg': 100, 'reps': 5},
          {'weight_kg': 100, 'reps': 5},
          {'weight_kg': 100, 'reps': 5},
        ];
      expect(exercisePrRepsAtValue(row, 100), isNull);
    });
    test('exact double equality (100.0 vs 100.00001 is no match)', () {
      expect(
          exercisePrRepsAtValue(
              r([
                {'weight_kg': 100.00001, 'reps': 5},
              ]),
              100),
          isNull);
    });
  });

  group('A: cost', () {
    test('buildAiContext ON over 2,000 rows stays under 2,000 ms', () async {
      final box = HiveService.instance.workoutBox;
      final names = [for (var n = 0; n < 40; n++) 'Lift $n'];
      final rows = <String, Map<String, dynamic>>{};
      for (var i = 0; i < 2000; i++) {
        final day =
            istDateStr(nowWall().subtract(Duration(days: i ~/ 40)));
        rows['exlog_${day}_$i'] = _weighted(
            names[i % 40], day, 40.0 + (i % 97), storedPr: i.isEven);
      }
      await box.putAll(rows);
      await _schedule(_today);

      int timeIt() {
        final sw = Stopwatch()..start();
        _b.buildAiContext();
        return sw.elapsedMilliseconds;
      }

      final onCold = timeIt();
      final onWarm = timeIt();
      // ignore: avoid_print
      print('[cost] 2000 rows: cold ${onCold}ms warm ${onWarm}ms');
      expect(onWarm, lessThan(2000));
      expect(onCold, lessThan(2000));
    });
  });
}
