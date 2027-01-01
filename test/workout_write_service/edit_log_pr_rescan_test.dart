// OI-538 4e-i-b3-ii-b: an edit that lowers an old PR moves the PR by the app's
// ONE PR rule (`prFlagsOf` over the rows), and no row carries a stored
// `is_pr` written by the edit or by the logs (the rescans that wrote it are
// gone; no device code reads it, ban exlog_is_pr_read_ban_test.dart). Was the
// stored-flag rescan pin (R7).
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';

import 'helpers/wws_test_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(wwsTestSetup);
  tearDown(wwsTestTeardown);

  Map<String, bool> rule() => prFlagsOf(
      WorkoutReadService.keyedExlogRows(HiveService.instance.workoutBox)
          .toList());

  test('editLog: lowering an old PR moves the rule\'s PR to the earlier log; '
      'no row holds a stored is_pr', () async {
    final apr1 = DateTime(2026, 4, 1);
    final apr8 = DateTime(2026, 4, 8);
    final apr15 = DateTime(2026, 4, 15);

    for (final (d, w) in [(apr1, 80.0), (apr8, 100.0), (apr15, 90.0)]) {
      await WorkoutWriteService.instance.logExercise(
        date: d,
        exerciseName: 'Bench Press',
        sets: [
          ExerciseSet(
              weightKg: w, reps: 5, loggedAtMs: d.millisecondsSinceEpoch),
        ],
        source: WriteSource.activeWorkout,
      );
    }

    final box = HiveService.instance.workoutBox;
    final apr1Key = WorkoutWriteService.exlogKey(apr1, 'Bench Press');
    final apr8Key = WorkoutWriteService.exlogKey(apr8, 'Bench Press');
    final apr15Key = WorkoutWriteService.exlogKey(apr15, 'Bench Press');
    expect(rule()[apr8Key], isTrue);
    expect(rule()[apr15Key], isFalse);

    // Edit the apr8 log down to 70 kg: apr15's 90 is now above every earlier
    // day (80, 70), so the rule moves the later PR to apr15.
    final r = await WorkoutWriteService.instance.editLog(
      logKey: apr8Key,
      updates: {
        'sets': [
          {'weight_kg': 70, 'reps': 5, 'logged_at_ms': apr8.millisecondsSinceEpoch}
        ],
      },
      source: WriteSource.editSheet,
    );
    expect(r.success, isTrue);

    final after = rule();
    expect(after[apr1Key], isTrue, reason: 'the first log is a PR');
    expect(after[apr8Key], isFalse, reason: '70 is below the earlier 80');
    expect(after[apr15Key], isTrue, reason: '90 beats every earlier day');
    for (final k in [apr1Key, apr8Key, apr15Key]) {
      expect((box.get(k) as Map).containsKey('is_pr'), isFalse,
          reason: '$k: no stored PR flag is written (4e-i-b3-ii-b)');
    }
  });

  // B-pass 31-F5: deleteLog used to rescan every remaining row of the name.
  test('deleteLog: deleting the PR moves the rule\'s PR; the remaining rows '
      'hold no stored is_pr', () async {
    final apr1 = DateTime(2026, 4, 1);
    final apr8 = DateTime(2026, 4, 8);
    final apr15 = DateTime(2026, 4, 15);
    for (final (d, w) in [(apr1, 80.0), (apr8, 100.0), (apr15, 90.0)]) {
      await WorkoutWriteService.instance.logExercise(
        date: d,
        exerciseName: 'Bench Press',
        sets: [
          ExerciseSet(
              weightKg: w, reps: 5, loggedAtMs: d.millisecondsSinceEpoch),
        ],
        source: WriteSource.activeWorkout,
      );
    }
    final box = HiveService.instance.workoutBox;
    final apr1Key = WorkoutWriteService.exlogKey(apr1, 'Bench Press');
    final apr8Key = WorkoutWriteService.exlogKey(apr8, 'Bench Press');
    final apr15Key = WorkoutWriteService.exlogKey(apr15, 'Bench Press');
    expect(rule()[apr15Key], isFalse);

    final r = await WorkoutWriteService.instance.deleteLog(
        logKey: apr8Key, allowUndo: false, source: WriteSource.editSheet);
    expect(r.success, isTrue);
    expect(box.get(apr8Key), isNull, reason: 'the row is really gone');

    final after = rule();
    expect(after[apr1Key], isTrue);
    expect(after[apr15Key], isTrue, reason: '90 now beats every earlier day');
    for (final k in [apr1Key, apr15Key]) {
      expect((box.get(k) as Map).containsKey('is_pr'), isFalse,
          reason: '$k: deleteLog writes no stored PR flag (4e-i-b3-ii-b)');
    }
  });
}
