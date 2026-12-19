// OI-538 Landing 4e-ii-a1: the ONE training-volume rule.
//
// Writers (the folds that store `volume_kg`): WorkoutWriteService.logExercise,
// editLog, the day-move merge `sideVolume`, the restore (sync_workout.dart) and
// the key migrator: all call `volumeOfSetMaps` (lib/core/utils/exercise_volume.dart).
// Readers: the receipt's with-sets sum (`volumeOfSetMaps`), and BOTH lifetime
// totals (`exlogRowVolume`): WorkoutRepository.totalLifetimeVolumeKg (Rank
// Ladder) and getAllExerciseLogKeysForLifetimeSum (Profile Service Record).
// Server port: supabase/functions/_shared/set_rows.ts (`volumeOfSets`,
// `volumeOfLog`), held to the same answers by the shared fixture read here
// (`_shared/testdata/volume_fixture.json`, also read by `set_rows_volume_test.ts`).
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/exercise_volume_rule_parity_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/utils/exercise_volume.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/widgets/workout_receipt_card.dart';

import '../helpers/hive_test_setup.dart';
import '../workout_write_service/helpers/wws_test_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('volumeOfSetMaps = the server volumeOfSets over the shared fixture', () {
    final fixture = jsonDecode(File(
            'supabase/functions/_shared/testdata/volume_fixture.json')
        .readAsStringSync()) as Map<String, dynamic>;
    final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

    test('the fixture has every case the plan names', () {
      expect(cases.length, greaterThanOrEqualTo(7));
    });

    for (final c in cases) {
      test(c['name'] as String, () {
        final sets = (c['sets'] as List).cast<Object?>();
        expect(volumeOfSetMaps(sets), (c['expected_kg'] as num).toDouble());
      });
    }

    test('a null or non-map entry is skipped (Dart only: the server reads typed rows)', () {
      expect(
          volumeOfSetMaps([
            null,
            'x',
            {'weight_kg': 100, 'reps': 5},
          ]),
          500.0);
    });
  });

  group('exlogRowVolume (one exlog row)', () {
    test('sets win over a stored volume_kg that disagrees', () {
      expect(
          exlogRowVolume({
            'volume_kg': 9999.0,
            'sets': [
              {'weight_kg': 100, 'reps': 5},
              {'weight_kg': 60, 'reps': 10},
            ],
          }),
          1100.0);
    });

    test('no sets: stored volume_kg > 0', () {
      expect(exlogRowVolume({'volume_kg': 800.0, 'sets': []}), 800.0);
    });

    test('no sets, no stored volume: weight x reps_completed', () {
      expect(exlogRowVolume({'weight_kg': 50, 'reps_completed': 30}), 1500.0);
    });

    test('legacy sets_detail counts as the per-set list (the longer of the two)', () {
      // B-pass B-F3: WorkoutReadService.perSetList's resolution.
      expect(
          exlogRowVolume({
            'volume_kg': 0.0,
            'sets_detail': [
              {'weight_kg': 50, 'reps': 10},
            ],
          }),
          500.0);
      expect(
          exlogRowVolume({
            'sets': [
              {'weight_kg': 10, 'reps': 1},
            ],
            'sets_detail': [
              {'weight_kg': 50, 'reps': 10},
              {'weight_kg': 50, 'reps': 10},
            ],
          }),
          1000.0);
    });

    test('nothing to value: 0', () {
      expect(exlogRowVolume({'volume_kg': 0.0}), 0.0);
      expect(exlogRowVolume({'weight_kg': 0, 'reps_completed': 30}), 0.0);
    });
  });

  group('the two lifetime readers agree (Rank Ladder == Service Record)', () {
    late Directory dir;

    setUp(() async {
      dir = await setUpHiveForTests();
      SyncService.pausedForSimulation = true;
    });

    tearDown(() async {
      SyncService.pausedForSimulation = false;
      await tearDownHiveForTests(dir);
    });

    test('with-sets, restored no-set, zeroed legacy rows: both totals equal', () async {
      final box = HiveService.instance.workoutBox;
      // A device row: its stored value equals its sets.
      await box.put('exlog_2026-03-01_11111111', {
        'exercise_name': 'Bench Press',
        'date': '2026-03-01',
        'volume_kg': 1100.0,
        'sets': [
          {'weight_kg': 100.0, 'reps': 5},
          {'weight_kg': 60.0, 'reps': 10},
        ],
      });
      // A restored row with no set rows: no volume_kg at all. The Service
      // Record counted 0 for it before 4e-ii-a1; the Rank Ladder 50 x 30.
      await box.put('exlog_2026-03-02_22222222', {
        'type': 'exercise_log',
        'exercise_name': 'Squat',
        'date': '2026-03-02',
        'weight_kg': 50.0,
        'reps_completed': 30,
      });
      // A legacy row the edit sheet zeroed, with no weight or reps: 0 on both.
      await box.put('exlog_2026-03-03_33333333', {
        'exercise_name': 'Plank',
        'date': '2026-03-03',
        'volume_kg': 0.0,
      });
      // A zeroed row that still has weight and reps: weight x reps on both
      // (as totalLifetimeVolumeKg already did).
      await box.put('exlog_2026-03-04_44444444', {
        'exercise_name': 'Row',
        'date': '2026-03-04',
        'volume_kg': 0.0,
        'weight_kg': 40.0,
        'reps_completed': 10,
      });
      await box.put('wlog_2026-03-01', {'volume_kg': 99999.0});

      final ladder = WorkoutRepository.instance.totalLifetimeVolumeKg();
      final record = WorkoutRepository.instance
          .getAllExerciseLogKeysForLifetimeSum()
          .fold<double>(0, (a, b) => a + b);
      expect(ladder, 1100.0 + 1500.0 + 0.0 + 400.0);
      expect(record, ladder);
    });

    test('a stored volume_kg that disagrees with the sets: both readers follow the sets', () async {
      // B-pass B-F4: the reader-level order (sets first), not only the pure helper.
      final box = HiveService.instance.workoutBox;
      await box.put('exlog_2026-03-05_55555555', {
        'exercise_name': 'Deadlift',
        'date': '2026-03-05',
        'volume_kg': 9999.0,
        'sets': [
          {'weight_kg': 100.0, 'reps': 5},
        ],
      });
      final ladder = WorkoutRepository.instance.totalLifetimeVolumeKg();
      final record = WorkoutRepository.instance
          .getAllExerciseLogKeysForLifetimeSum()
          .fold<double>(0, (a, b) => a + b);
      expect(ladder, 500.0);
      expect(record, 500.0);
    });
  });

  group('the receipt and the day-move merge use the row rule (B-pass B-F1, B-F2)', () {
    setUp(wwsTestSetup);
    tearDown(wwsTestTeardown);

    test('the receipt values a zeroed no-set row with weight and reps as the lifetime totals do', () async {
      final box = HiveService.instance.workoutBox;
      final day = DateTime(2026, 3, 4);
      await box.put(WorkoutWriteService.exlogKey(day, 'Row'), {
        'exercise_name': 'Row',
        'date': '2026-03-04',
        'volume_kg': 0.0,
        'weight_kg': 40.0,
        'reps_completed': 10,
        'set_number': 1,
      });
      final receipt = WorkoutReceiptData.fromExerciseLogs(day, phase: 1)!;
      expect(receipt.totalVolumeKg, 400.0);
      expect(WorkoutRepository.instance.totalLifetimeVolumeKg(), 400.0);
    });

    test('a day-move merge of two restored no-set rows keeps both sides\' volume', () async {
      final box = HiveService.instance.workoutBox;
      final from = DateTime(2026, 3, 4);
      final to = DateTime(2026, 3, 5);
      await box.put(WorkoutWriteService.exlogKey(to, 'Squat'), {
        'exercise_name': 'Squat',
        'date': '2026-03-05',
        'weight_kg': 50.0,
        'reps_completed': 30,
        'set_number': 3,
      });
      await box.put(WorkoutWriteService.exlogKey(from, 'Squat'), {
        'exercise_name': 'Squat',
        'date': '2026-03-04',
        'weight_kg': 40.0,
        'reps_completed': 25,
        'set_number': 3,
      });
      await WorkoutWriteService.instance
          .moveExerciseLogs(fromDate: '2026-03-04', toDate: '2026-03-05');
      final merged = Map<String, dynamic>.from(
          box.get(WorkoutWriteService.exlogKey(to, 'Squat')) as Map);
      // Before the fold each side gave `volume_kg ?? 0` = 0 (a restored row
      // stores none), so the merge stored 0.
      expect(merged['volume_kg'], 1500.0 + 1000.0);
    });
  });
}
