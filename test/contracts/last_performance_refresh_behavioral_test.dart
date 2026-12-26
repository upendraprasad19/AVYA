@Timeout(Duration(minutes: 3))
library;

// AS5a-0 (plan docs/plans/athlete-state-as5a0-last-line-refresh.md): the LAST
// line's data, `lastPerformanceProvider`, follows a workout finished in the
// app (also when the mark fails after the rows were written), an account
// change, a sign-out and a finished restore. Real Hive. Each test is red on
// the provider that watched nothing and was invalidated only by the coach.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';

import '../helpers/hive_test_setup.dart';

const _otherUser = '7a1b2c3d-1111-2222-3333-444444444444';

class _SeededNotifier extends ActiveWorkoutNotifier {
  _SeededNotifier(this.seed);
  final ActiveWorkoutData seed;
  @override
  ActiveWorkoutData build() => seed;
}

/// The token the provider sees, changeable inside one container.
class _Token extends Notifier<String> {
  @override
  String build() => kTestUserId;
  void set(String v) => state = v;
}

final _token = NotifierProvider<_Token, String>(_Token.new);

const _bench = 'Bench Press';
final _old = DateTime(2026, 1, 5, 9);

Future<void> _log(DateTime day, double kg) async {
  final r = await WorkoutWriteService.instance.logExercise(
      date: day,
      exerciseName: _bench,
      sets: [ExerciseSet(weightKg: kg, reps: 5)],
      source: WriteSource.activeWorkout);
  expect(r.success, isTrue, reason: r.errorMessage);
}

ProviderContainer _container({ActiveWorkoutData? seed}) {
  final c = ProviderContainer(overrides: [
    authUserIdTokenProvider.overrideWith((ref) => ref.watch(_token)),
    if (seed != null)
      activeWorkoutProvider.overrideWith(() => _SeededNotifier(seed)),
  ]);
  addTearDown(c.dispose);
  return c;
}

ActiveWorkoutData _session(double kg) {
  final ex = ExerciseData(name: _bench, sets: '1', loggingType: 'weight_reps');
  return ActiveWorkoutData(
    workoutDay: WorkoutDayData(
        dayNumber: 1, name: 'Push', date: DateTime(2026, 1, 8), exercises: [ex]),
    exercises: [ex],
    checkedSets: const {'0-0': true},
    setInputValues: {'0-0': SetInputValues(weight: kg, reps: 5)},
  );
}

double? _last(ProviderContainer c) =>
    c.read(lastPerformanceProvider(_bench)).lastWeight;

double? _sessionLast(ProviderContainer c) =>
    c.read(sessionLastPerformanceProvider(_bench)).lastWeight;

void main() {
  setUp(() async {
    final dir = await setUpHiveForTests();
    addTearDown(() => tearDownHiveForTests(dir));
    addTearDown(() => ActiveWorkoutNotifier.debugBeforeMarkGate = null);
  });

  test('T1: a workout finished in the app moves LAST to the new session',
      () async {
    await _log(_old, 55);
    final c = _container(seed: _session(60));
    expect(_last(c), 55);
    await c
        .read(activeWorkoutProvider.notifier)
        .completeWorkout()
        .timeout(const Duration(minutes: 1));
    expect(_last(c), 60);
  });

  test('T1b: a mark that fails after the rows were written still moves LAST',
      () async {
    await _log(_old, 55);
    final c = _container(seed: _session(62.5));
    expect(_last(c), 55);
    final gate = Completer<void>();
    gate.future.ignore();
    gate.completeError(StateError('test: the mark fails'));
    ActiveWorkoutNotifier.debugBeforeMarkGate = gate;
    try {
      await c
          .read(activeWorkoutProvider.notifier)
          .completeWorkout()
          .timeout(const Duration(minutes: 1));
    } catch (_) {
      // The failure is the case under test; what matters is LAST below.
    }
    expect(
        HiveService.instance.workoutBox.keys
            .where((k) => k.toString().startsWith('exlog_'))
            .length,
        2,
        reason: 'the new row was written before the mark');
    expect(_last(c), 62.5);
  });

  test('T3: another account never sees the first account\'s LAST', () async {
    await _log(_old, 55);
    final c = _container();
    expect(_last(c), 55);
    await HiveUserSession.closeAll();
    await HiveUserSession.openForUser(_otherUser);
    await _log(_old, 40);
    c.read(_token.notifier).set(_otherUser);
    expect(_last(c), 40);
  });

  test('T4: signed out, LAST is empty and nothing throws', () async {
    await _log(_old, 55);
    final c = _container();
    expect(_last(c), 55);
    c.read(_token.notifier).set('<anon>');
    await HiveUserSession.closeAll();
    final data = c.read(lastPerformanceProvider(_bench));
    expect(data.hasData, isFalse);
    expect((data.topWeight, data.learnedTry), (null, null));
  });

  test('T5: a finished restore moves LAST to the restored row', () async {
    await _log(_old, 55);
    final c = _container();
    expect(_last(c), 55);
    // A restore writes a newer row (another device's session) and bumps the
    // tick the Home chips follow.
    await _log(DateTime(2026, 1, 9, 9), 65);
    SyncService.instance.bumpRestoreCompleted();
    expect(_last(c), 65);
  });

  test('T6 (code review): REVIEW WORKOUT compares with the session before, '
      'not with itself', () async {
    await _log(_old, 55);
    final c = _container(seed: _session(60));
    expect(_sessionLast(c), 55);
    final n = c.read(activeWorkoutProvider.notifier);
    await n.completeWorkout().timeout(const Duration(minutes: 1));
    n.reopenWorkout();
    expect(c.read(activeWorkoutProvider).isSaved, isTrue);
    expect(c.read(activeWorkoutProvider).isComplete, isFalse);
    expect(_last(c), 60, reason: 'the Train screen shows the saved session');
    expect(_sessionLast(c), 55,
        reason: 'review keeps the LAST the session was compared with');
    // A tick bump during review re-reads the box; review still holds 55.
    SyncService.instance.bumpRestoreCompleted();
    expect(_sessionLast(c), 55);
  });

  test('T7 (code review): a failed save keeps the pre-save LAST, also on '
      'the retry', () async {
    await _log(_old, 55);
    final c = _container(seed: _session(62.5));
    final gate = Completer<void>();
    gate.future.ignore();
    gate.completeError(StateError('test: the mark fails'));
    ActiveWorkoutNotifier.debugBeforeMarkGate = gate;
    final n = c.read(activeWorkoutProvider.notifier);
    try {
      await n.completeWorkout().timeout(const Duration(minutes: 1));
    } catch (_) {}
    expect(_last(c), 62.5);
    expect(_sessionLast(c), 55);
    ActiveWorkoutNotifier.debugBeforeMarkGate = null;
    await n.completeWorkout().timeout(const Duration(minutes: 1));
    expect(c.read(activeWorkoutProvider).isSaved, isTrue);
    expect(_sessionLast(c), 55,
        reason: 'the retry keeps the first copy, not the rows it wrote');
  });

  test('T8 (code review): every active-workout reader reads the session '
      'LAST, never the plain provider', () {
    final dir = Directory('lib/features/train/screens/active_workout');
    final plain = RegExp(r'(?<![A-Za-z_])lastPerformanceProvider\(');
    final hits = <String>[];
    var session = 0;
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      if (plain.hasMatch(src)) hits.add(f.path);
      session += 'sessionLastPerformanceProvider('.allMatches(src).length;
    }
    expect(hits, isEmpty);
    expect(session, 3, reason: 'LAST/TRY lines, overload arrow, prefill');
  });

  test('T6b (second pass): the copy is taken before the rows are written, '
      'with nothing read before FINISH', () async {
    await _log(_old, 55);
    final c = _container(seed: _session(60));
    final n = c.read(activeWorkoutProvider.notifier);
    await n.completeWorkout().timeout(const Duration(minutes: 1));
    n.reopenWorkout();
    expect(_sessionLast(c), 55);
  });

  test('T7b (second pass): a lift added after a failed save is kept from '
      'before the retry, and the first copy is not replaced', () async {
    await _log(_old, 55);
    await WorkoutWriteService.instance.logExercise(
        date: _old,
        exerciseName: 'Squat',
        sets: const [ExerciseSet(weightKg: 80, reps: 5)],
        source: WriteSource.activeWorkout);
    final c = _container(seed: _session(62.5));
    final gate = Completer<void>();
    gate.future.ignore();
    gate.completeError(StateError('test: the mark fails'));
    ActiveWorkoutNotifier.debugBeforeMarkGate = gate;
    final n = c.read(activeWorkoutProvider.notifier);
    try {
      await n.completeWorkout().timeout(const Duration(minutes: 1));
    } catch (_) {}
    ActiveWorkoutNotifier.debugBeforeMarkGate = null;
    expect(
        n.addExercise(ExerciseData(
            name: 'Squat', sets: '1', loggingType: 'weight_reps')),
        SessionExerciseChange.applied);
    n.recordSetValues(1, 0, SetInputValues(weight: 90, reps: 5));
    n.logSets(1, {0});
    await n.completeWorkout().timeout(const Duration(minutes: 1));
    expect(c.read(activeWorkoutProvider).isSaved, isTrue);
    expect(c.read(lastPerformanceProvider('Squat')).lastWeight, 90,
        reason: 'the retry wrote the added lift');
    expect(c.read(sessionLastPerformanceProvider('Squat')).lastWeight, 80,
        reason: 'review compares the added lift with its session before');
    expect(_sessionLast(c), 55, reason: 'the first copy is kept');
  });

  test('T9 (second pass): the next session starts with no kept copy',
      () async {
    await _log(_old, 55);
    final c = _container(seed: _session(60));
    final n = c.read(activeWorkoutProvider.notifier);
    await n.completeWorkout().timeout(const Duration(minutes: 1));
    n.reopenWorkout();
    expect(c.read(activeWorkoutProvider).lastBeforeSave, isNotEmpty);
    n.startWorkout(c.read(activeWorkoutProvider).workoutDay!);
    expect(c.read(activeWorkoutProvider).lastBeforeSave, isEmpty);
    expect(_sessionLast(c), 60, reason: 'the new session compares with today');
  });
}
