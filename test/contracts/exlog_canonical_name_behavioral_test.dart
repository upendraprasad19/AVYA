// Behavioral contract test: hive_field_name_exlog, the canonical stored name
// (OI-538 4e-i-b2b, OI-567, diagnose b2b6c1).
//
// Writer: WorkoutWriteService.logExercise ('exercise_name' = storedExerciseNameFor)
// Readers: the push (exercise_id = the stored name, sync_workout.dart
//          _buildExlogPushBundle: private; that half is read from source, the
//          tests pin the stored name it copies), the exact-name history readers
//          (buildE1rmByDate, ProgressionResolver lastSession), the queue's
//          cancelFor (exact exercise_id).
//
// Before the fix a coach-draft log "bench press" and a Train log "Bench Press"
// of the same day stored two different spellings over time (the row is renamed
// by each re-log), so the push keyed two cloud rows (OI-567 item 2). With the
// fix the row stores the library's spelling whoever logs it.
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/pending_exlog_deletes.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/e1rm_history.dart';

import '../workout_write_service/helpers/wws_test_setup.dart';

final _date = DateTime(2026, 6, 15);
const _dateStr = '2026-06-15';

Future<WriteResult> _log(String name,
    {WriteSource source = WriteSource.aiCoach,
    double weight = 60,
    int reps = 8}) {
  return WorkoutWriteService.instance.logExercise(
    date: _date,
    exerciseName: name,
    sets: [ExerciseSet(weightKg: weight, reps: reps)],
    source: source,
  );
}

Map _row(String name) =>
    HiveService.instance.workoutBox.get(WorkoutWriteService.exlogKey(_date, name))
        as Map;

Future<void> _seedLibrary(List<Map<String, dynamic>> rows) async {
  final box = HiveService.instance.exerciseBox;
  var i = 0;
  for (final r in rows) {
    await box.put('lib_test_${i++}', r);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    await wwsTestSetup();
    await HiveService.instance.exerciseBox.clear();
    await _seedLibrary([
      {'name': 'Bench Press', 'logging_type': 'weight_reps'},
      {'name': 'Squat', 'logging_type': 'weight_reps'},
    ]);
  });

  tearDown(() async {
    await wwsTestTeardown();
  });

  group('canonical stored name (switch ON, the default)', () {
    test('a coach-draft log "bench press" stores the library "Bench Press"',
        () async {
      expect((await _log('bench press')).success, isTrue);
      expect(_row('bench press')['exercise_name'], 'Bench Press');
    });

    test('coach first, Train second: one row, never renamed', () async {
      await _log('bench press');
      expect(_row('bench press')['exercise_name'], 'Bench Press',
          reason: 'after the coach log');
      await _log('Bench Press',
          source: WriteSource.activeWorkout, weight: 70, reps: 6);
      expect(_row('Bench Press')['exercise_name'], 'Bench Press',
          reason: 'after the Train log');
      final row = _row('Bench Press');
      expect(row['exercise_name'], 'Bench Press');
      expect((row['sets'] as List).length, 2);
      // Then the coach again in another spelling: still the library's.
      await _log(' BENCH press ', weight: 80, reps: 5);
      expect(_row('bench press')['exercise_name'], 'Bench Press');
    });

    test('an exact-name reader keyed by the plan name finds a coach log',
        () async {
      await _log('bench press');
      final byExercise = buildE1rmByDate(HiveService.instance.workoutBox,
          cutoff: '2026-01-01');
      expect(byExercise.containsKey('Bench Press'), isTrue,
          reason: 'buildE1rmByDate keys by the exact stored name; the plan '
              'asks for the library spelling');
      expect(byExercise.containsKey('bench press'), isFalse);
    });

    test('an unknown name is stored as given, and a re-log in another case '
        'renames it (today: no sticky step for unknown names)', () async {
      await _log('zercher carry');
      expect(_row('zercher carry')['exercise_name'], 'zercher carry');
      await _log('Zercher Carry', source: WriteSource.activeWorkout);
      expect(_row('zercher carry')['exercise_name'], 'Zercher Carry');
    });

    test('the caller-name fallback is RAW: an unknown name with outer spaces '
        'is stored untrimmed (the cloud key is the exact text)', () async {
      await _log('  zercher carry ');
      expect(_row('zercher carry')['exercise_name'], '  zercher carry ');
    });

    test('an ambiguous name keeps the caller text raw too', () async {
      await HiveService.instance.customBox
          .put('custom_exercise_3', {'type': 'exercise', 'name': 'Bench press'});
      await _log(' bench PRESS ');
      expect(_row('bench press')['exercise_name'], ' bench PRESS ');
    });

    test('a legacy non-canonical row of a known name is renamed to the '
        'canonical spelling on its next same-day log (the stated one-time '
        'rename)', () async {
      final key = WorkoutWriteService.exlogKey(_date, 'Squat');
      await HiveService.instance.workoutBox.put(key, {
        'exercise_name': 'squat',
        'date': _dateStr,
        'sets': [
          {'weight_kg': 100.0, 'reps': 5}
        ],
        'set_number': 1,
        'logging_type': 'weight_reps',
      });
      await _log('squat', weight: 105, reps: 5);
      expect(_row('squat')['exercise_name'], 'Squat');
    });

    test('a custom exercise row (type: exercise, unprefixed key) canonicalises',
        () async {
      await HiveService.instance.customBox
          .put('my_row_1', {'type': 'exercise', 'name': 'Landmine Press'});
      await _log('landmine press');
      expect(_row('landmine press')['exercise_name'], 'Landmine Press');
    });

    test('a custom_exercise_* row with no type canonicalises', () async {
      await HiveService.instance.customBox
          .put('custom_exercise_1', {'name': 'Jefferson Curl'});
      await _log('jefferson curl');
      expect(_row('jefferson curl')['exercise_name'], 'Jefferson Curl');
    });

    test('a custom FOOD row of the same name does NOT canonicalise', () async {
      await HiveService.instance.customBox
          .put('custom_food_1', {'type': 'food', 'name': 'Protein Shake'});
      await _log('protein shake');
      expect(_row('protein shake')['exercise_name'], 'protein shake');
    });

    test('a community library row is not a name source', () async {
      await _seedLibrary([
        {'name': 'Sissy Squat', 'source': 'community', 'user_id': 'someone'},
      ]);
      await _log('sissy squat');
      expect(_row('sissy squat')['exercise_name'], 'sissy squat');
    });

    test('two spellings of one name (library + custom) keep the caller name',
        () async {
      await HiveService.instance.customBox
          .put('custom_exercise_2', {'type': 'exercise', 'name': 'Bench press'});
      await _log('bench PRESS');
      expect(_row('bench press')['exercise_name'], 'bench PRESS');
    });

    test('the tail cancelFor receives the stored (canonical) name', () async {
      // An untimed (pre-L1a-2) entry queued under the canonical spelling, seeded
      // RAW: PendingExlogDeletes.add always stamps a time.
      await HiveService.instance.userBox.put('pending_exlog_deletes', [
        {
          'workout_log_id': SyncService.workoutLogIdForDate(_dateStr),
          'exercise_id': 'Bench Press',
          'set_number': 1,
        }
      ]);
      expect(PendingExlogDeletes.read(), hasLength(1));
      await _log('bench press');
      expect(PendingExlogDeletes.read(), isEmpty,
          reason: 'the re-log cancels the untimed entry under the STORED name; '
              "the caller's 'bench press' would leave it queued");
    });

    test('a closed customBox still lets the library match', () async {
      await HiveService.instance.customBox.close();
      expect(() => HiveService.instance.customBox.keys.toList(),
          throwsA(anything),
          reason: 'the box must really be unreadable for this case');
      expect(WorkoutWriteService.storedExerciseNameFor('bench press'),
          'Bench Press');
    });

    test('a closed exerciseBox stores the caller name', () async {
      await HiveService.instance.exerciseBox.close();
      expect(() => HiveService.instance.exerciseBox.values.toList(),
          throwsA(anything),
          reason: 'the box must really be unreadable for this case');
      expect(WorkoutWriteService.storedExerciseNameFor('bench press'),
          'bench press');
    });
  });

  group('kill switch disable_exlog_canonical_name', () {
    test('disable flag set (true): the caller name is stored verbatim (today)',
        () async {
      await HiveService.instance.configBox
          .put('disable_exlog_canonical_name', true);
      await _log('bench press');
      expect(_row('bench press')['exercise_name'], 'bench press');
      await _log('Bench Press', source: WriteSource.activeWorkout);
      expect(_row('bench press')['exercise_name'], 'Bench Press');
    });

    test('a non-true value keeps the fix on', () async {
      await HiveService.instance.configBox
          .put('disable_exlog_canonical_name', 'true');
      await _log('bench press');
      expect(_row('bench press')['exercise_name'], 'Bench Press');
    });

    test('a closed configBox reads ON', () async {
      await HiveService.instance.configBox.close();
      expect(WorkoutWriteService.storedExerciseNameFor('bench press'),
          'Bench Press');
    });
  });
}
