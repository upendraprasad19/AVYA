// SoT concept `active_workout_finish_panel`: the two session facts the finish
// panel stands on, on the REAL notifier. `everythingLoggedOnce` is latched by
// the `state` setter; `logSeconds` is written by `logSets` and read by
// `finishSeconds`. Plan docs/superpowers/plans/2026-12-27-workout-finish-panel.md
// Task 1. The screen half: test/features/train/log_exercise/finish_panel_screen_test.dart.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/chat_logged_exercises.dart';
import 'package:icanbefitter/features/train/services/exercise_move_logic.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';

import '../helpers/hive_test_setup.dart';

class _Seeded extends ActiveWorkoutNotifier {
  _Seeded(this.seed);
  final ActiveWorkoutData seed;
  @override
  ActiveWorkoutData build() => seed;
}

const _all = {0, 1, 2};
const _v = SetInputValues(weight: 60, reps: 8);

ExerciseData _ex(String name) => ExerciseData(
    name: name,
    sets: '3',
    reps: '8',
    weight: '0kg',
    rest: '90s',
    loggingType: 'weight_reps');

Map<String, SetInputValues> _values(int exercises) => {
      for (var e = 0; e < exercises; e++)
        for (var s = 0; s < 4; s++) '$e-$s': _v,
    };

ChatLoggedExercise _chat(String name) => ChatLoggedExercise(
      loggedName: name,
      loggingType: 'weight_reps',
      sets: const [
        ExerciseSet(weightKg: 60, reps: 8),
        ExerciseSet(weightKg: 60, reps: 8),
        ExerciseSet(weightKg: 60, reps: 8),
      ],
      coachCount: 3,
      plannedSets: 3,
    );

void main() {
  late ProviderContainer c;
  ActiveWorkoutNotifier n() => c.read(activeWorkoutProvider.notifier);
  ActiveWorkoutData s() => c.read(activeWorkoutProvider);

  void start([ActiveWorkoutData? seed]) {
    c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      activeWorkoutProvider.overrideWith(() => _Seeded(seed ??
          ActiveWorkoutData(
              exercises: [_ex('Bench'), _ex('Row')],
              setInputValues: _values(3)))),
    ]);
    addTearDown(c.dispose);
  }

  void at(int seconds) => n().setElapsedSeconds(seconds);

  /// Bench at 1000 s, Row at 3120 s, then the clock runs on to 4000 s.
  void logBoth() {
    at(1000);
    n().logSets(0, _all);
    at(3120);
    n().logSets(1, _all);
    at(4000);
  }

  test('one of two logged: not ready, the timer is the duration', () {
    start();
    at(1000);
    n().logSets(0, _all);
    at(1500);
    expect(finishReady(s()), isFalse);
    expect(s().everythingLoggedOnce, isFalse);
    expect(finishSeconds(s()), 1500);
  });

  test('both logged: ready, latched, the duration is the last LOG', () {
    start();
    logBoth();
    expect(finishReady(s()), isTrue);
    expect(s().everythingLoggedOnce, isTrue);
    expect(s().elapsedSeconds, 4000);
    expect(finishSeconds(s()), 3120);
  });

  test('any order: the second exercise first', () {
    start();
    at(500);
    n().logSets(1, _all);
    at(900);
    n().logSets(0, _all);
    at(2000);
    expect(s().everythingLoggedOnce, isTrue);
    expect(finishSeconds(s()), 900);
  });

  test('un-logging closes readiness and keeps the latch', () {
    start();
    logBoth();
    n().unlogSets(1, _all, exerciseName: 'Row');
    expect(finishReady(s()), isFalse);
    expect(s().everythingLoggedOnce, isTrue);
    expect(finishSeconds(s()), 4000);
  });

  group('an exercise added after everything was logged', () {
    late ActiveWorkoutData base;
    setUp(() {
      // The state `addExercise` leaves (its picker path reads Hive; the screen
      // test drives the real one).
      base = ActiveWorkoutData(
        exercises: [_ex('Bench'), _ex('Row'), _ex('Curl')],
        checkedSets: {
          for (var e = 0; e < 2; e++)
            for (final i in _all) '$e-$i': true,
        },
        setInputValues: _values(3),
        elapsedSeconds: 4000,
        everythingLoggedOnce: true,
        logSeconds: {
          for (final i in _all) logSecondsKey('Bench', i): 1000,
          for (final i in _all) logSecondsKey('Row', i): 3120,
        },
      );
    });

    test('not logged: not ready, still latched, the timer', () {
      start(base);
      expect(finishReady(s()), isFalse);
      expect(finishSeconds(s()), 4000);
    });

    test('removed: ready again, the time of the last LOG', () {
      start(base);
      n().removeExercise(2);
      expect(finishReady(s()), isTrue);
      expect(finishSeconds(s()), 3120);
    });

    test('logged: its own time', () {
      start(base);
      n().logSets(2, _all);
      expect(finishSeconds(s()), 4000);
    });

    test('logged, undone, removed: the undone LOG does not count', () {
      start(base);
      n().logSets(2, _all);
      n().unlogSets(2, _all, exerciseName: 'Curl');
      n().removeExercise(2);
      at(5000);
      expect(finishSeconds(s()), 3120);
    });
  });

  test('a skipped exercise removed: that change latches', () {
    start();
    at(1000);
    n().logSets(0, _all);
    expect(s().everythingLoggedOnce, isFalse);
    n().removeExercise(1);
    expect(finishReady(s()), isTrue);
    expect(s().everythingLoggedOnce, isTrue);
  });

  test('a set added and taken away: not ready, then ready', () {
    start();
    logBoth();
    n().addSet(0);
    expect(finishReady(s()), isFalse);
    n().removeLastSet(0);
    expect(finishReady(s()), isTrue);
  });

  test('an extra set logged, undone and taken away: its LOG does not count',
      () {
    start();
    logBoth();
    n().addSet(0);
    n().logSets(0, {3});
    expect(finishSeconds(s()), 4000);
    n().unlogSets(0, {3}, exerciseName: 'Bench');
    n().removeLastSet(0);
    at(5000);
    expect(finishReady(s()), isTrue);
    expect(finishSeconds(s()), 3120);
  });

  test('every logged set a warm-up: nothing to save, not ready, no latch', () {
    start(ActiveWorkoutData(
      exercises: [_ex('Bench')],
      setInputValues: _values(1),
      warmUpSets: const {'0-0': true, '0-1': true, '0-2': true},
    ));
    n().logSets(0, _all);
    expect(allExercisesLogged(s()), isTrue);
    expect(finishReady(s()), isFalse);
    expect(s().everythingLoggedOnce, isFalse);
  });

  test('a day logged in chat is never ready, not even after a tick', () {
    start(ActiveWorkoutData(
      exercises: [_ex('Bench')],
      loggedInChat: {chatLoggedKey('Bench'): _chat('Bench')},
    ));
    at(60);
    expect(allExercisesLogged(s()), isTrue);
    expect(finishReady(s()), isFalse);
    expect(s().everythingLoggedOnce, isFalse);
  });

  test('chat-logged plus one new: the new one makes it ready', () {
    start(ActiveWorkoutData(
      exercises: [_ex('Bench'), _ex('Row')],
      setInputValues: _values(2),
      loggedInChat: {chatLoggedKey('Bench'): _chat('Bench')},
    ));
    at(700);
    n().logSets(1, _all);
    at(900);
    expect(s().everythingLoggedOnce, isTrue);
    expect(finishSeconds(s()), 700);
  });

  test('a chat exercise re-opened, logged, undone and kept: that LOG does not '
      'count', () {
    start(ActiveWorkoutData(
      exercises: [_ex('Bench'), _ex('Row')],
      setInputValues: _values(2),
      loggedInChat: {chatLoggedKey('Bench'): _chat('Bench')},
    ));
    at(700);
    n().logSets(1, _all);
    at(900);
    expect(n().reopenChatLogged(0, 'Bench'), isTrue);
    n().logSets(0, {0});
    expect(finishSeconds(s()), 900);
    n().unlogSets(0, {0}, exerciseName: 'Bench');
    expect(n().keepChatLogged(0, 'Bench'), isTrue);
    at(1500);
    expect(finishReady(s()), isTrue);
    expect(finishSeconds(s()), 700);
  });

  test('a LOG that adds nothing does not move the time', () {
    start();
    logBoth();
    n().logSets(1, _all);
    expect(s().logSeconds[logSecondsKey('Row', 0)], 3120);
  });

  test('ticked set by set (flag OFF), or seeded: the timer, never 0', () {
    start();
    at(1234);
    for (var e = 0; e < 2; e++) {
      for (final i in _all) {
        n().toggleSet(e, i);
      }
    }
    expect(finishReady(s()), isTrue);
    expect(finishSeconds(s()), 1234);
  });

  test('a move keeps both facts', () {
    start();
    logBoth();
    final r = moveExerciseInSession(s(), from: 0, to: 1,
        requireMovable: false);
    expect(n().applyExerciseMove(r!), isTrue);
    expect(s().exercises.first.name, 'Row');
    expect(s().everythingLoggedOnce, isTrue);
    expect(finishSeconds(s()), 3120);
  });

  test('a new workout starts clean', () async {
    final dir = await setUpHiveForTests();
    addTearDown(() => tearDownHiveForTests(dir));
    start();
    logBoth();
    n().startWorkout(WorkoutDayData(
        dayNumber: 1, name: 'Next', exercises: [_ex('Squat')]));
    expect(s().everythingLoggedOnce, isFalse);
    expect(s().logSeconds, isEmpty);
    n().cancelWorkout();
  });
}
