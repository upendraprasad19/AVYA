// OI-538 Landing 4e-i-b3-i (plan docs/plans/2026-12-01-coach-parity-l4.md
// "4e-i-b3-i" v1, v1.1, v1.2): the FINISH banner reads the app's one PR rule
// before the saves and after the last write, through real Hive and
// `ActiveWorkoutNotifier.completeWorkout`.
//
// Writer: WorkoutWriteService.logExercise (via completeWorkout and direct).
// Reader: ActiveWorkoutNotifier._persistCompletionWrites -> finishPrLines ->
//         state.detectedPRs (the completion sheet's NEW PERSONAL RECORDS!).
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/finish_pr_banner_one_rule_behavioral_test.dart
import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/widgets/compass_form_sheet.dart'
    show utcDateFromIstDateStr;
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/exercise_pr_flags.dart';

import '../helpers/hive_test_setup.dart';

class _SeededNotifier extends ActiveWorkoutNotifier {
  _SeededNotifier(this.seed);
  final ActiveWorkoutData seed;
  @override
  ActiveWorkoutData build() => seed;
}

const _userB = '0b0b0b0b-aaaa-bbbb-cccc-dddddddddddd';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  final events = <String>[];

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    events.clear();
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {String? message}) => events.add(op);
  });

  tearDown(() async {
    ActiveWorkoutNotifier.debugFinishPrScan = prFlagDetailsOfYielding;
    ActiveWorkoutNotifier.debugBeforeMarkGate = null;
    ErrorTelemetry.debugOnLogEventForTests = null;
    SyncService.pausedForSimulation = false;
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  String past() =>
      istDateStr(DateTime.now().subtract(const Duration(days: 3)));

  Future<void> deviceLog(String name, String ist, double kg) async {
    final r = await WorkoutWriteService.instance.logExercise(
      date: utcDateFromIstDateStr(ist)!,
      exerciseName: name,
      sets: [
        ExerciseSet(
            weightKg: kg,
            reps: 8,
            loggedAtMs: DateTime.now().millisecondsSinceEpoch),
      ],
      source: WriteSource.activeWorkout,
    );
    expect(r.success, isTrue, reason: r.errorMessage);
  }

  /// One FINISH of a one-exercise session; returns the container so a test
  /// can read the whole state.
  Future<ProviderContainer> finish(String name, double kg,
      {Future<void> Function()? whileHeld}) async {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      activeWorkoutProvider.overrideWith(() => _SeededNotifier(
            ActiveWorkoutData(
              exercises: [ExerciseData(name: name, loggingType: 'weight_reps')],
              checkedSets: const {'0-0': true},
              setInputValues: {'0-0': SetInputValues(weight: kg, reps: 8)},
            ),
          )),
    ]);
    addTearDown(c.dispose);
    final done = c.read(activeWorkoutProvider.notifier).completeWorkout();
    if (whileHeld != null) await whileHeld();
    await done;
    return c;
  }

  Future<List<String>> lines(String name, double kg) async =>
      (await finish(name, kg)).read(activeWorkoutProvider).detectedPRs;

  group('P4: a second same-day session never re-announces', () {
    test('110 then 110 again today: one line, then none; 115: a line',
        () async {
      await deviceLog('Bench Press', past(), 100);
      expect(await lines('Bench Press', 110),
          ['Bench Press: 110 kg (was 100 kg)']);
      expect(await lines('Bench Press', 110), isEmpty);
      expect(await lines('Bench Press', 105), isEmpty);
      expect(await lines('Bench Press', 115),
          ['Bench Press: 115 kg (was 100 kg)']);
    });

    test('a first session that was not a record, then one that is: a line',
        () async {
      await deviceLog('Bench Press', past(), 100);
      expect(await lines('Bench Press', 95), isEmpty);
      expect(await lines('Bench Press', 102),
          ['Bench Press: 102 kg (was 100 kg)']);
    });
  });

  test('first month 1b: FINISH keeps a summary of what it saved; a set added '
      'in REVIEW and a second FINISH change nothing', () async {
    await deviceLog('Bench Press', past(), 100);
    final c = await finish('Bench Press', 110);
    final n = c.read(activeWorkoutProvider.notifier);
    final first = c.read(activeWorkoutProvider).finishSummary!;
    expect(first.sets, 1);
    expect(first.volumeKg, 880);
    expect(first.reps, 8);
    expect(istDateStr(first.sessionDate), istTodayStr());
    expect(first.records, [
      (name: 'Bench Press', text: '110 kg', earlierText: '100 kg', isReps: false)
    ]);
    n.reopenWorkout();
    n.toggleSet(0, 1);
    await n.completeWorkout();
    expect(c.read(activeWorkoutProvider).finishSummary, same(first));
  });

  test('first month 1b: the summary counts what was stored: a refused write '
      'is left out and a carry\'s reps are not reps', () async {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      activeWorkoutProvider.overrideWith(() => _SeededNotifier(
            ActiveWorkoutData(
              exercises: [
                ExerciseData(name: 'Bench Press', loggingType: 'weight_reps'),
                ExerciseData(name: 'My Carry', loggingType: 'distance'),
                // Refused by the write service (a km past its upper bound).
                ExerciseData(name: 'My Sled', loggingType: 'distance'),
              ],
              checkedSets: const {'0-0': true, '1-0': true, '2-0': true},
              setInputValues: const {
                '0-0': SetInputValues(weight: 50, reps: 8),
                '1-0': SetInputValues(weight: 20, reps: 40),
                '2-0': SetInputValues(weight: 90, reps: 3, distanceKm: 1e9),
              },
            ),
          )),
    ]);
    addTearDown(c.dispose);
    await c.read(activeWorkoutProvider.notifier).completeWorkout();
    final s = c.read(activeWorkoutProvider).finishSummary!;
    expect(s.sets, 2);
    final rows = WorkoutReadService.keyedExlogRows(
            HiveService.instance.workoutBox)
        .map((e) => e.value)
        .toList();
    expect(rows.length, 2, reason: 'the refused one has no row');
    expect(
        s.volumeKg,
        rows.fold<double>(
            0, (a, r) => a + (r['volume_kg'] as num).toDouble()));
    expect(rows.any((r) => r['reps_completed'] == 40), isTrue,
        reason: 'the carry row did keep its reps');
    expect(s.reps, 8);
  });

  group('a failed scan gives no banner and never a failed completion', () {
    for (final failOn in [1, 2]) {
      test('the scan throws on call $failOn', () async {
        await deviceLog('Bench Press', past(), 100);
        var calls = 0;
        ActiveWorkoutNotifier.debugFinishPrScan = (rows) async {
          calls++;
          if (calls == failOn) throw StateError('scan $failOn');
          return prFlagDetailsOfYielding(rows);
        };
        final c = await finish('Bench Press', 110);
        final state = c.read(activeWorkoutProvider);
        expect(state.detectedPRs, isEmpty);
        expect(state.isComplete, isTrue);
        expect(state.isSaved, isTrue);
        final today = istTodayStr();
        expect(
            WorkoutReadService.keyedExlogRows(HiveService.instance.workoutBox)
                .where((e) => e.value['date'] == today)
                .length,
            1,
            reason: 'the session row was saved');
        expect(
            (HiveService.instance.workoutBox.get('schedule_$today') as Map?)?[
                'status'],
            'completed',
            reason: 'the day was completed');
        expect(events.where((e) => e == 'finish_pr_scan_failed').length, 1);
        // A throw on call 1 means the after-scan never runs.
        expect(calls, failOn);
      });
    }
  });

  test('an account switch before the after-scan gives no lines', () async {
    await deviceLog('Bench Press', past(), 100);
    final gate = Completer<void>();
    ActiveWorkoutNotifier.debugBeforeMarkGate = gate;
    var calls = 0;
    ActiveWorkoutNotifier.debugFinishPrScan = (rows) async {
      calls++;
      return prFlagDetailsOfYielding(rows);
    };
    final c = await finish('Bench Press', 110, whileHeld: () async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await HiveUserSession.openForUser(_userB);
      gate.complete();
    });
    expect(HiveUserSession.currentOwnerFullId, _userB);
    expect(c.read(activeWorkoutProvider).detectedPRs, isEmpty);
    expect(calls, 0,
        reason: 'no walk runs once the owner changed (both walk after the saves)');
    expect(events, isNot(contains('finish_pr_scan_failed')));
  });

  test('an account switch during the after-walk gives no lines (the owner is '
      'checked again after both walks)', () async {
    await deviceLog('Bench Press', past(), 100);
    var calls = 0;
    ActiveWorkoutNotifier.debugFinishPrScan = (rows) async {
      calls++;
      final flags = await prFlagDetailsOfYielding(rows);
      if (calls == 2) await HiveUserSession.openForUser(_userB);
      return flags;
    };
    final c = await finish('Bench Press', 110);
    expect(calls, 2);
    expect(HiveUserSession.currentOwnerFullId, _userB);
    expect(c.read(activeWorkoutProvider).detectedPRs, isEmpty);
    expect(events, isNot(contains('finish_pr_scan_failed')));
  });

  test('a box that cannot be read fails the completion before any write, as '
      'before (the snapshot is outside the banner\'s try)', () async {
    await HiveService.instance.workoutBox.close();
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('u'),
      activeWorkoutProvider.overrideWith(() => _SeededNotifier(
            ActiveWorkoutData(
              exercises: [
                ExerciseData(name: 'Bench Press', loggingType: 'weight_reps')
              ],
              checkedSets: const {'0-0': true},
              setInputValues: {'0-0': SetInputValues(weight: 110, reps: 8)},
            ),
          )),
    ]);
    addTearDown(c.dispose);
    await expectLater(
        c.read(activeWorkoutProvider.notifier).completeWorkout(),
        throwsA(anything));
    expect(c.read(activeWorkoutProvider).isComplete, isFalse);
    expect(events, isNot(contains('finish_pr_scan_failed')));
  });

  test('B-pass F3: the before-snapshot is read synchronously when FINISH '
      'starts: a write queued as a microtask is not in it', () async {
    // Stated race (diagnose b3e1a7): a row written after the snapshot and
    // before the save is the session's in this banner. This pins WHEN the
    // snapshot is read: moved after any await, the queued coach row would be
    // in `before` and P4 would skip the line.
    await deviceLog('Bench Press', past(), 100);
    final today = istTodayStr();
    scheduleMicrotask(() {
      HiveService.instance.workoutBox
          .put(WorkoutWriteService.exlogKey(utcDateFromIstDateStr(today)!,
              'Bench Press'), {
        'exercise_name': 'Bench Press',
        'date': today,
        'logging_type': 'weight_reps',
        'sets': [
          {'weight_kg': 110.0, 'reps': 8},
        ],
      });
    });
    expect(await lines('Bench Press', 105),
        ['Bench Press: 110 kg (was 100 kg)']);
  });

  test('cost: before + after walks over a 3,000-row box stay under a loose '
      'ceiling (an order-of-magnitude guard, not a budget)', () async {
    final box = HiveService.instance.workoutBox;
    final start = DateTime.utc(2024, 12, 1);
    const lifts = ['Bench Press', 'Squat', 'Deadlift', 'Overhead Press'];
    final rows = <String, Map<String, dynamic>>{};
    for (var d = 0; d < 750; d++) {
      final date = istDateStr(start.add(Duration(days: d)));
      for (var l = 0; l < lifts.length; l++) {
        rows['exlog_${date}_cost$l'] = {
          'exercise_name': lifts[l],
          'date': date,
          'logging_type': 'weight_reps',
          'weight_kg': 60.0 + (d % 40),
          'sets': [
            for (var s = 0; s < 3; s++)
              {'weight_kg': 60.0 + (d % 40) - s, 'reps': 8},
          ],
        };
      }
    }
    await box.putAll(rows);
    final sw = Stopwatch()..start();
    for (var i = 0; i < 2; i++) {
      prFlagDetailsOf(WorkoutReadService.keyedExlogRows(box).toList());
    }
    sw.stop();
    final yw = Stopwatch()..start();
    for (var i = 0; i < 2; i++) {
      await prFlagDetailsOfYielding(
          WorkoutReadService.keyedExlogRows(box).toList());
    }
    yw.stop();
    // ignore: avoid_print
    print('finish_pr_cost: two walks of ${rows.length} rows took '
        '${sw.elapsedMilliseconds} ms, the two yielding walks '
        '${yw.elapsedMilliseconds} ms');
    expect(sw.elapsedMilliseconds, lessThan(2000));
    expect(yw.elapsedMilliseconds, lessThan(2000));
  });
}
