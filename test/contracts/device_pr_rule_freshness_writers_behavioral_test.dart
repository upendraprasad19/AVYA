// OI-538 Landing 4e-i-b2a-i (plan "4e-i-b2a-i" v5 C and v5.1): the writers
// that can leave exercise-log rows behind a failure or an early return still
// refresh the PR list, so the device PR rule (which watches it) never keeps an
// old answer for those rows' siblings:
//   * the Active Workout completion: a throw after the rows were written
//     (here: the bookkeeping hook throws) still invalidates the PR list, and
//     `_completing` is released by the rethrow;
//   * the device PR rule after that completion reads the new rows.
// The edit sheet dismissed mid-save: test/features/train/
// edit_sheet_dismissed_mid_save_test.dart. The coach's early returns:
// device_pr_rule_coach_refresh_behavioral_test.dart.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/device_pr_flags_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/workout_completion_bookkeeping.dart';

import '../helpers/hive_test_setup.dart';

int _prBuilds = 0;

class _CountingPRs extends AllExercisePRsNotifier {
  @override
  List<ExercisePR> build() {
    _prBuilds++;
    return super.build();
  }
}

ExerciseData _ex(String name) => ExerciseData(
      name: name,
      sets: '3',
      reps: '8',
      weight: '0kg',
      rest: '90s',
      loggingType: 'weight_reps',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    _prBuilds = 0;
  });

  tearDown(() async {
    WorkoutCompletionBookkeeping.debugOnCall = null;
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(dir);
  });

  ProviderContainer started() {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      allExercisePRsProvider.overrideWith(_CountingPRs.new),
    ]);
    addTearDown(c.dispose);
    c.listen(allExercisePRsProvider, (_, _) {});
    c.read(activeWorkoutProvider.notifier).startWorkout(WorkoutDayData(
          dayNumber: 1,
          name: 'Push',
          date: DateTime.now(),
          exercises: [_ex('Bench Press')],
        ));
    return c;
  }

  test('a completion that throws after its rows were written still '
      'invalidates the PR list', () async {
    final c = started();
    final n = c.read(activeWorkoutProvider.notifier);
    n.logSets(0, {0});
    n.recordSetValues(0, 0, const SetInputValues(weight: 80, reps: 5));
    final before = _prBuilds;
    WorkoutCompletionBookkeeping.debugOnCall =
        (_) => throw StateError('bookkeeping blew up');

    await expectLater(n.completeWorkout(), throwsStateError);

    final key = WorkoutWriteService.exlogKey(DateTime.now(), 'Bench Press');
    expect(HiveService.instance.workoutBox.get(key), isNotNull,
        reason: 'the row was written before the throw');
    c.read(allExercisePRsProvider);
    expect(_prBuilds, greaterThan(before),
        reason: 'the finally invalidated the PR list');
    expect(c.read(devicePrFlagsProvider).byKey.containsKey(key), isTrue,
        reason: 'the device rule rebuilt with the new row');
    WorkoutCompletionBookkeeping.debugOnCall = null;
    expect(c.read(activeWorkoutProvider).isComplete, isFalse,
        reason: 'the throw left the session open, as before');
  });

  test('a completion whose notifier is disposed mid-way rethrows the '
      'ORIGINAL error, not the invalidate\'s (B-pass N42)', () async {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      allExercisePRsProvider.overrideWith(_CountingPRs.new),
    ]);
    var disposed = false;
    addTearDown(() {
      if (!disposed) c.dispose();
    });
    c.listen(allExercisePRsProvider, (_, _) {});
    final n = c.read(activeWorkoutProvider.notifier);
    n.startWorkout(WorkoutDayData(
      dayNumber: 1,
      name: 'Push',
      date: DateTime.now(),
      exercises: [_ex('Bench Press')],
    ));
    n.logSets(0, {0});
    n.recordSetValues(0, 0, const SetInputValues(weight: 80, reps: 5));
    WorkoutCompletionBookkeeping.debugOnCall = (_) {
      // An account switch disposes the notifier while it completes.
      disposed = true;
      c.dispose();
      throw StateError('bookkeeping blew up');
    };
    await expectLater(
        n.completeWorkout(),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', 'bookkeeping blew up')));
  });

  test('a normal completion invalidates the PR list once and the device rule '
      'sees the row', () async {
    final c = started();
    final n = c.read(activeWorkoutProvider.notifier);
    n.logSets(0, {0});
    n.recordSetValues(0, 0, const SetInputValues(weight: 80, reps: 5));
    // 4e-i-b3-ii-a (25-F9): the flags are built BEFORE FINISH, as on a
    // screen that watched them; the completion sheet reads at the tap, after
    // FINISH's invalidation, so it gets the rule's answer for the new row
    // (never "not a PR" from the old build, which never saw the key).
    final beforeFinish = c.read(devicePrFlagsProvider);
    final before = _prBuilds;
    await n.completeWorkout();
    expect(c.read(activeWorkoutProvider).isSaved, isTrue);
    c.read(allExercisePRsProvider);
    expect(_prBuilds, before + 1);
    final key = WorkoutWriteService.exlogKey(DateTime.now(), 'Bench Press');
    final row = Map<String, dynamic>.from(
        HiveService.instance.workoutBox.get(key) as Map);
    expect(beforeFinish.isPrOf(key, row), isFalse,
        reason: 'the old build never saw the key');
    // A tap comes later than the write; a same-millisecond build would read
    // the row as not yet decided (the stamp rule), which is not this case.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final f = c.read(devicePrFlagsProvider);
    expect(f.byKey[key]!.isPr, isTrue, reason: 'a first log is a PR');
    expect(f.isPrOf(key, row), isTrue,
        reason: 'the read at the tap is the rebuilt rule');
  });
}
