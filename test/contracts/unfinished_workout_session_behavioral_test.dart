// An unfinished workout survives the app being closed and counts for the day it
// started, through the real notifier, WorkoutWriteService, bookkeeping, streak
// walk and Hive. "Killed" = the container is gone and the box was closed and
// opened again, so nothing is read from memory.
//
// Writer: ActiveWorkoutNotifier (`state` setter) -> UnfinishedWorkoutStore.
// Readers: ActiveWorkoutNotifier.build / restoreDraft,
//          WorkoutRepository._calculateStreak, StreakSettle.historyReady,
//          StreakProgressService.refillIfNewWeek.
//
// Dates are in the past on purpose: a day row completed "before" its own date
// is shown as not completed.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/day_rollover_service.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_result.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/streak_progress_service.dart';
import 'package:icanbefitter/core/services/streak_settle.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/sync_flags.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/unfinished_workout_store.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/core/utils/readiness.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/features/train/services/chat_logged_exercises.dart';
import 'package:icanbefitter/features/train/services/log_exercise_logic.dart';
import 'package:icanbefitter/features/train/services/unfinished_workout_codec.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';

import '../helpers/hive_test_setup.dart';

DateTime ist(String day, String hhmm) =>
    DateTime.parse('${day}T$hhmm:00+05:30').toLocal();
DateTime midnight(String day) => DateTime.parse('${day}T00:00:00');

// 2026-06-01 is a Monday.
const mon1 = '2026-06-01';
const tue = '2026-06-02';
const thu = '2026-06-04';
const fri = '2026-06-05';
const sat = '2026-06-06';
const sun = '2026-06-07';
const mon2 = '2026-06-08';

ExerciseData ex(String name) => ExerciseData(
    name: name, sets: '3', reps: '8', weight: '60kg', rest: '90s');

WorkoutDayData push(String day) => WorkoutDayData(
      dayNumber: 5,
      name: 'Push',
      date: midnight(day),
      exercises: [ex('Test Bench'), ex('Test Row'), ex('Test Curl')],
    );

void main() {
  late Directory dir;
  late ProviderContainer c;
  final settle = StreakSettle.instance;

  ActiveWorkoutNotifier n() => c.read(activeWorkoutProvider.notifier);
  ActiveWorkoutData s() => c.read(activeWorkoutProvider);
  Box<dynamic> box() => Hive.box(HiveService.instance.workoutBox.name);
  Map<dynamic, dynamic>? row(String key) =>
      HiveService.instance.workoutBox.get(key) as Map?;
  String? dayStatus(String day) => row('schedule_$day')?['status'] as String?;
  List<Map<dynamic, dynamic>> sets(String day, String name) =>
      ((row(WorkoutWriteService.exlogKey(midnight(day), name))?['sets']
                  as List?) ??
              const [])
          .cast<Map<dynamic, dynamic>>();

  Future<void> plan(String day, {String status = 'planned'}) =>
      HiveService.instance.workoutBox.put('schedule_$day', {
        'date': day,
        'type': 'workout',
        'status': status,
        'workout_name': day == fri ? 'Push' : 'Pull',
        if (status == 'completed')
          'completed_at_ms': ist(day, '20:00').millisecondsSinceEpoch,
      });

  Future<void> freezes(int stock, {String stamp = mon1}) =>
      HiveService.instance.userBox.put('progress', {
        'current_phase': 1,
        'streak_freezes_available': stock,
        'streak_freeze_used_dates': <String>[],
        'streak_freezes_last_refill': stamp,
        'streak_progress_version': 1,
      });
  Map<String, dynamic> progress() => UserRepository.instance.getProgress()!;
  int stock() => progress()['streak_freezes_available'] as int;

  void open() {
    c = ProviderContainer();
    c.listen(activeWorkoutProvider, (_, _) {});
  }

  Future<void> kill() async {
    c.dispose();
    await HiveUserSession.closeAll();
    await HiveUserSession.openForUser(kTestUserId);
  }

  void log(int exercise, {double kg = 60}) {
    for (var i = 0; i < 3; i++) {
      n().recordSetValues(exercise, i, SetInputValues(weight: kg, reps: 8));
    }
    n().logSets(exercise, {0, 1, 2});
  }

  void at(String day, String hhmm) => setTestClockTo(ist(day, hhmm));
  Future<void> settled() async {
    await Future<void>.delayed(Duration.zero);
    await settle.idle;
    await Future<void>.delayed(Duration.zero);
  }

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncFlags.serverFreezeSettleOverrideForTests = false;
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    await HiveService.instance.userBox.put('profile',
        {'id': kTestUserId, 'onboarding_completed_at': '2026-05-01T10:00:00'});
    await MigratedKey.write('plan_start_date', '${mon1}T00:00:00.000');
    await MigratedKey.write('plan_end_date', '2026-06-28T00:00:00.000');
    UnfinishedWorkoutStore.onHeldDayReleased = () {
      StreakProgressService.instance.refillIfNewWeek();
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
    };
    open();
  });

  tearDown(() async {
    ActiveWorkoutNotifier.debugBetweenExerciseSavesGate = null;
    WorkoutWriteService.debugMarkCompletedResultForTests = null;
    UnfinishedWorkoutStore.onHeldDayReleased = null;
    SyncFlags.serverFreezeSettleOverrideForTests = null;
    c.dispose();
    await settle.idle;
    settle.resetForTests();
    resetTestClock();
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    HiveUserSession.debugCurrentUidResolverForTests = null;
    await tearDownHiveForTests(dir);
  });

  group('the stored session', () {
    test('every stored field comes back', () async {
      const e = ExerciseData(
        name: 'A', sets: '4', reps: '6', weight: '50kg', rest: '60s', //
        loggingType: 'cardio', category: 'legs', equipmentNeeded: ['rower'],
        exerciseType: 'compound', supersetGroup: 1, muscleLabel: 'Quads',
        exerciseId: 'E1', detailText: 'detail', plannedSlot: 2,
      );
      final full = ActiveWorkoutData(
        workoutDay: WorkoutDayData(
          dayNumber: 3, name: 'Day', subtitle: 'sub', dateLabel: 'Fri', //
          date: midnight(fri), isRest: true, isDone: true, isSick: true, joinedLater: true,
          exercises: const [e], warmup: const [e], cooldown: const [e],
          finisher: const [e], finisherSeconds: 540, budgetMinutes: 45,
          weekMode: 'BUILD', loggedExerciseCount: 7,
        ),
        exercises: const [e],
        elapsedSeconds: 1234,
        checkedSets: const {'0-0': true},
        setInputValues: const {
          '0-0': SetInputValues(
              weight: 62.5, reps: 5, durationSeconds: 90, distanceKm: 1.25),
        },
        warmUpSets: const {'0-1': true},
        sessionDetrainingFactor: 0.9,
        readinessLevel: ReadinessLevel.red,
        suggestedInputs: const {'0-0-weight'},
        reopenedExercises: const {'A'},
        loggedInChat: const {
          'a': ChatLoggedExercise(
            loggedName: 'A', loggingType: 'weight_reps', //
            sets: [ExerciseSet(weightKg: 40, reps: 9, loggedAtMs: 5)],
            coachCount: 2, plannedSets: 3,
          ),
        },
        sessionId: 'id',
        sessionStartedAt: ist(fri, '23:15'),
        lastSetAt: ist(fri, '23:50'),
        plannedSnapshot: const [
          {'slot': 0, 'name': 'A'},
        ],
        readinessDrop: const {'slot': 0, 'from': 4, 'to': 3},
        everythingLoggedOnce: true,
        logSeconds: const {'A#0': 77},
      );
      at(fri, '23:55');
      UnfinishedWorkoutStore.write(unfinishedWorkoutOf(full)!);
      await kill();
      open();
      final back =
          decodeWorkoutSession(UnfinishedWorkoutStore.read()!.session)!;
      expect(encodeWorkoutSession(back), encodeWorkoutSession(full));
      expect(back.workoutDay!.date, full.workoutDay!.date);
      expect(back.sessionStartedAt!.isAtSameMomentAs(full.sessionStartedAt!),
          isTrue);
      expect(back.setInputValues['0-0']!.distanceKm, 1.25);
      expect(back.loggedInChat['a']!.sets.single.weightKg, 40);
      expect(back.readinessLevel, ReadinessLevel.red);
      // No default anywhere: a field the codec forgets would be a default here.
      void noDefaults(Object? v, String path) {
        if (v is Map) {
          v.forEach((k, x) => noDefaults(x, '$path.$k'));
        } else if (v is List) {
          expect(v, isNotEmpty, reason: path);
          for (final x in v) {
            noDefaults(x, path);
          }
        } else {
          expect(v, isNot(anyOf(isNull, isFalse, '')), reason: path);
        }
      }

      noDefaults(encodeWorkoutSession(full), 'session');
    });

    test('the codec names every field of the classes it stores', () {
      String code(String p) => File(p)
          .readAsLinesSync()
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      final codec =
          code('lib/features/train/services/unfinished_workout_codec.dart');
      final provider = code('lib/features/train/providers/train_provider.dart');
      final chat =
          code('lib/features/train/services/chat_logged_exercises.dart');
      var seen = 0;
      for (final (src, cls) in [
        (provider, 'ActiveWorkoutData'),
        (provider, 'WorkoutDayData'),
        (provider, 'ExerciseData'),
        (provider, 'SetInputValues'),
        (chat, 'ChatLoggedExercise'),
      ]) {
        final from = src.indexOf('class $cls {');
        final body = src.substring(from, src.indexOf('const $cls({', from));
        for (final m in RegExp(r'^  final [^;=]*?(\w+);', multiLine: true)
            .allMatches(body)) {
          final f = m.group(1)!;
          seen++;
          if (kNotStoredSessionFields.contains(f)) continue;
          expect(codec, contains("'$f':"), reason: '$cls.$f is not written');
          expect(codec, matches(RegExp("\\b$f:\\s")),
              reason: '$cls.$f is not read');
        }
      }
      expect(seen, greaterThan(50));
    });

    test('each change is stored at once, a timer tick never, typing by the next tick',
        () async {
      at(fri, '18:00');
      n().startWorkout(push(fri));
      String? raw() => box().get(UnfinishedWorkoutStore.key) as String?;
      var last = raw();
      expect(last, isNotNull, reason: 'START');
      void changes(String what, void Function() act) {
        act();
        expect(raw(), isNot(last), reason: what);
        last = raw();
      }

      changes('LOG', () => log(0));
      changes('UNDO',
          () => n().unlogSets(0, {0, 1, 2}, exerciseName: 'Test Bench'));
      changes('swap', () => n().swapExercise(1, ex('Test Press')));
      changes('add', () => n().addExercise(ex('Test Dip')));
      changes('remove', () => n().removeExercise(2));
      n().setElapsedSeconds(500);
      expect(raw(), last, reason: 'the clock alone writes nothing');

      n().recordSetValues(0, 0, const SetInputValues(weight: 77, reps: 5));
      expect(raw(), last, reason: 'typing waits');
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(raw(), contains('77'));
    });

    test('the last-set time moves on LOG only', () {
      at(fri, '18:00');
      n().startWorkout(push(fri));
      expect(s().lastSetAt, ist(fri, '18:00'));
      at(fri, '18:10');
      log(1);
      expect(s().lastSetAt, ist(fri, '18:10'));
      at(fri, '19:00');
      n().removeExercise(0); // re-keys the logged sets
      expect(s().checkedSets.keys, contains('0-0'));
      n().recordSetValues(0, 0, const SetInputValues(weight: 1, reps: 1));
      n().unlogSets(0, {0}, exerciseName: 'Test Row');
      expect(s().lastSetAt, ist(fri, '18:10'));
    });
  });

  group('RESUME after the app was closed', () {
    test('comes back as it was, clock stopped while closed, and saves the same',
        () async {
      await plan(fri);
      at(fri, '18:00');
      n().startWorkout(push(fri));
      n().setElapsedSeconds(600);
      log(0);
      log(1, kg: 40);
      await kill();
      at(fri, '19:40');
      open();
      expect(s().hasInProgressSession, isTrue);
      expect(s().exercises.map((e) => e.name),
          ['Test Bench', 'Test Row', 'Test Curl']);
      expect(s().isExerciseDone(0) && s().isExerciseDone(1), isTrue);
      expect(s().setInputValues['1-2']!.weight, 40);
      expect(n().isPaused, isTrue);
      n().ensureRunning();
      expect(n().isPaused, isFalse);
      expect(s().elapsedSeconds, 600);
      at(fri, '19:41');
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(s().elapsedSeconds, 660, reason: 'one minute more, not 100');
      await n().completeWorkout();
      expect(dayStatus(fri), 'completed');
      expect(sets(fri, 'Test Bench'), hasLength(3));
      // Counted from START, so a second COMPLETE finds the same rows whenever
      // it is tapped.
      expect(sets(fri, 'Test Bench').map((x) => x['logged_at_ms']), [
        for (var i = 0; i < 3; i++)
          ist(fri, '18:00').millisecondsSinceEpoch +
              i * 1000,
      ]);
      expect(sets(fri, 'Test Row').map((x) => x['weight_kg']), [40, 40, 40]);
      expect(box().get(UnfinishedWorkoutStore.key), isNull);
    });

    test('a workout with no set is not offered and goes', () async {
      at(fri, '18:00');
      n().startWorkout(push(fri));
      await kill();
      open();
      expect(s().workoutDay, isNull);
      n().restoreDraft();
      expect(box().get(UnfinishedWorkoutStore.key), isNull);
    });

    test('CANCEL leaves nothing to resume', () async {
      at(fri, '18:00');
      n().startWorkout(push(fri));
      log(0);
      n().cancelWorkout();
      await kill();
      open();
      expect(s().workoutDay, isNull);
    });

    test('another account on this phone sees nothing', () async {
      at(fri, '18:00');
      n().startWorkout(push(fri));
      log(0);
      c.dispose();
      await HiveUserSession.closeAll();
      await HiveUserSession.openForUser('0b0b0b0b-aaaa-bbbb-cccc-dddddddddddd');
      open();
      n().restoreDraft();
      expect(s().workoutDay, isNull);
    });

    test('what the coach logged meanwhile shows as done', () async {
      at(fri, '18:00');
      n().startWorkout(push(fri));
      log(0);
      await kill();
      await WorkoutWriteService.instance.logExercise(
        date: midnight(fri),
        exerciseName: 'Test Curl',
        sets: const [ExerciseSet(weightKg: 12, reps: 10)],
        source: WriteSource.aiCoach,
      );
      open();
      expect(s().isChatLoggedDone(2), isTrue);
      expect(s().isChatLogged(0), isFalse);
    });

    test('a coach log deleted while the app was closed does not show as done',
        () async {
      at(fri, '18:00');
      await WorkoutWriteService.instance.logExercise(
        date: midnight(fri),
        exerciseName: 'Test Curl',
        sets: const [ExerciseSet(weightKg: 12, reps: 10)],
        source: WriteSource.aiCoach,
      );
      n().startWorkout(push(fri));
      expect(s().isChatLoggedDone(2), isTrue);
      log(0);
      await kill();
      await WorkoutWriteService.instance.deleteLog(
        logKey: WorkoutWriteService.exlogKey(midnight(fri), 'Test Curl'),
        allowUndo: false,
        source: WriteSource.editSheet,
      );
      open();
      expect(s().hasInProgressSession, isTrue);
      expect(s().isExerciseDone(2), isFalse);
    });

    test('killed inside COMPLETE: the second COMPLETE doubles nothing',
        () async {
      await plan(fri);
      at(fri, '18:00');
      n().startWorkout(push(fri));
      log(0);
      log(1);
      final gate = ActiveWorkoutNotifier.debugBetweenExerciseSavesGate =
          Completer<void>();
      unawaited(n().completeWorkout().catchError((_) {}));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(sets(fri, 'Test Bench'), hasLength(3));
      expect(sets(fri, 'Test Row'), isEmpty);
      ActiveWorkoutNotifier.debugBetweenExerciseSavesGate = null;
      await kill();
      gate.completeError(StateError('the app is gone'));
      at(fri, '18:30');
      open();
      expect(s().hasInProgressSession, isTrue);
      n().addSet(0);
      n().recordSetValues(0, 3, const SetInputValues(weight: 60, reps: 8));
      n().logSets(0, {3});
      n().recordSetValues(0, 1, const SetInputValues(weight: 60, reps: 10));
      await n().completeWorkout();
      expect(sets(fri, 'Test Bench').map((x) => x['reps']), [8, 10, 8, 8],
          reason: 'three known, one of them corrected, and one new although '
              'its values are the same');
      expect(sets(fri, 'Test Row'), hasLength(3));
      expect(dayStatus(fri), 'completed');
    });

    test('equal sets the coach logged just before COMPLETE\'s times are kept',
        () async {
      await plan(fri);
      at(fri, '18:00');
      n().startWorkout(push(fri));
      final start = ist(fri, '18:00').millisecondsSinceEpoch;
      await WorkoutWriteService.instance.logExercise(
        date: midnight(fri),
        exerciseName: 'Test Bench',
        sets: [
          ExerciseSet(weightKg: 60, reps: 8, loggedAtMs: start - 20000),
          ExerciseSet(weightKg: 60, reps: 8, loggedAtMs: start - 19999),
        ],
        source: WriteSource.aiCoach,
      );
      log(0);
      await n().completeWorkout();
      expect(sets(fri, 'Test Bench'), hasLength(5));
    });

    test('discarded with the kill switch on: it does not come back', () async {
      at(fri, '18:00');
      n().startWorkout(push(fri));
      log(0);
      final config = HiveService.instance.configBox;
      await config.put(UnfinishedWorkoutStore.killSwitch, true);
      n().cancelWorkout();
      await config.put(UnfinishedWorkoutStore.killSwitch, false);
      n().restoreDraft();
      expect(s().workoutDay, isNull);
    });

    test('closed inside COMPLETE and never resumed: no "it wasn\'t saved"',
        () async {
      await plan(fri);
      at(fri, '18:00');
      n().startWorkout(push(fri));
      log(0);
      WorkoutWriteService.debugMarkCompletedResultForTests =
          (_) => WriteResult.fail('x');
      await n().completeWorkout();
      expect(sets(fri, 'Test Bench'), hasLength(3));
      at(sat, '08:00');
      expect(UnfinishedWorkoutStore.sweep(), isTrue);
      expect(UnfinishedWorkoutStore.missedDay(), isNull);
    });

    test('a coach log of that day does not hide that the workout was not saved',
        () async {
      await plan(fri);
      at(fri, '18:00');
      n().startWorkout(push(fri));
      log(0);
      await WorkoutWriteService.instance.logExercise(
        date: midnight(fri),
        exerciseName: 'Test Curl',
        sets: const [ExerciseSet(weightKg: 12, reps: 10)],
        source: WriteSource.aiCoach,
      );
      at(sat, '08:00');
      expect(UnfinishedWorkoutStore.sweep(), isTrue);
      expect(UnfinishedWorkoutStore.missedDay(), fri);
    });

    test('a day that could not be marked keeps the workout', () async {
      await plan(fri);
      at(fri, '18:00');
      n().startWorkout(push(fri));
      log(0);
      WorkoutWriteService.debugMarkCompletedResultForTests =
          (_) => WriteResult.fail('x');
      await n().completeWorkout();
      WorkoutWriteService.debugMarkCompletedResultForTests = null;
      n().cancelWorkout(); // BACK TO WORKOUTS
      n().restoreDraft();
      expect(s().hasInProgressSession, isTrue);
      await n().completeWorkout();
      expect(sets(fri, 'Test Bench'), hasLength(3));
      expect(dayStatus(fri), 'completed');
    });
  });

  group('the day it started', () {
    Future<void> lateNight(String start, String next) async {
      await plan(start);
      await plan(next);
      at(start, '23:15');
      n().startWorkout(push(start));
      at(start, '23:50');
      log(0);
    }

    test('finished after midnight: Friday is done, Saturday still waits',
        () async {
      await lateNight(fri, sat);
      at(sat, '00:20');
      log(1);
      await n().completeWorkout();
      expect(dayStatus(fri), 'completed');
      expect(dayStatus(sat), 'planned');
      expect(sets(fri, 'Test Row'), hasLength(3));
      expect(sets(sat, 'Test Row'), isEmpty);
      expect(row('wlog_$fri'), isNotNull);
      expect(row('wlog_$sat'), isNull);
    });

    test('started after midnight: the new day', () async {
      await plan(fri);
      await plan(sat);
      at(sat, '00:10');
      n().startWorkout(push(sat));
      log(0);
      await n().completeWorkout();
      expect(dayStatus(fri), 'planned');
      expect(dayStatus(sat), 'completed');
    });

    test('a missed Tuesday trained on Thursday is Thursday (a3c8e2)', () async {
      await plan(tue);
      await plan(thu);
      at(thu, '18:00');
      n().startWorkout(push(tue));
      log(0);
      await n().completeWorkout();
      expect(dayStatus(tue), 'planned');
      expect(dayStatus(thu), 'completed');
    });

    test('Sunday finished on Monday completes Sunday\'s week, once', () async {
      for (final d in [mon1, tue, thu, fri]) {
        await plan(d, status: 'completed');
      }
      await freezes(0);
      await lateNight(sun, mon2);
      at(mon2, '00:20');
      await n().completeWorkout();
      expect(progress()['current_streak_weeks'], 1);
      expect(progress()['last_counted_week_key'],
          calendarWeekKey(midnight(sun)));
      final rows = HiveService.instance.healthBox.get('streaks') as List;
      final week = (rows.single as Map);
      expect(week['week_start'], mon1);
      expect(week['workouts_completed'], 5);
    });

    test('the kill switch: dated by the finish, nothing stored', () async {
      await HiveService.instance.configBox
          .put(UnfinishedWorkoutStore.killSwitch, true);
      await lateNight(fri, sat);
      expect(box().get(UnfinishedWorkoutStore.key), isNull);
      at(sat, '08:00');
      expect(n().dropIfOver(), isFalse);
      await n().completeWorkout();
      expect(dayStatus(sat), 'completed');
      expect(dayStatus(fri), 'planned');
    });
  });

  group('the streak and the freeze wait', () {
    setUp(() async {
      await plan(thu, status: 'completed');
      await plan(fri);
      await plan(sat);
    });

    void trainLate() {
      at(fri, '23:15');
      n().startWorkout(push(fri));
      at(fri, '23:50');
      log(0);
    }

    for (final have in [0, 1]) {
      test('midnight with $have in stock: not judged; finished: +1, none used',
          () async {
        await freezes(have);
        trainLate();
        at(sat, '00:00');
        expect(WorkoutRepository.instance.reckonStreakDecayAndPersist(), 1);
        expect(stock(), have);
        at(sat, '00:20');
        await n().completeWorkout();
        await settled();
        expect(WorkoutRepository.instance.currentStreak(), 2);
        expect(stock(), have);
      });

      test('discarded with $have in stock: judged at once', () async {
        await freezes(have);
        trainLate();
        at(sat, '00:30');
        n().cancelWorkout();
        await settled();
        expect(stock(), 0);
        expect(WorkoutRepository.instance.currentStreak(), have);
      });
    }

    test('a LOG that comes too late is no error', () async {
      trainLate();
      at(sat, '02:50');
      final out = LogExerciseController(clock: () => Duration.zero).log(
        exerciseIndex: 1,
        setIndexes: {0},
        logSets: n().logSets,
        readState: s,
      );
      expect(out.kind, LogOutcomeKind.noop);
      expect(s().workoutDay, isNull);
    });

    test('while held no one calls it missed, and it cannot be moved away',
        () async {
      await HiveService.instance.workoutBox.put('schedule_$sat',
          {'date': sat, 'type': 'rest', 'status': 'rest'});
      trainLate();
      CalendarDayStatus friday() => stripWeek(
              WorkoutScheduleReadService.instance.getScheduleForDate, nowWall(),
              heldDay: UnfinishedWorkoutStore.heldDay())[4]
          .status;
      int missed() =>
          WorkoutScheduleReadService.instance.lapseFacts().missedInPhase;
      Object? adherenceMissed() =>
          WorkoutRepository.instance.getWorkoutAdherence(days: 28)['missed'];
      // ignore: deprecated_member_use
      DaySwapRefusal? lock() => SwapService.instance.weekStates(fri)[4].lock;
      at(sat, '00:10');
      expect(friday(), CalendarDayStatus.planned);
      expect(c.read(calendarWeekProvider)[4].status, CalendarDayStatus.planned);
      expect(missed(), 0);
      expect(adherenceMissed(), 0);
      expect(lock(), DaySwapRefusal.started);
      at(sat, '02:50');
      n().dropIfOver();
      expect(friday(), CalendarDayStatus.missed);
      expect(missed(), 1);
      expect(adherenceMissed(), 1);
      expect(lock(), isNull);
    });

    test('an older missed day waits with the held one', () async {
      await plan(thu);
      await freezes(1);
      trainLate();
      at(sat, '00:05');
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
      expect(stock(), 1);
      at(sat, '00:20');
      await n().completeWorkout();
      await settled();
      expect(stock(), 0);
    });

    test('begun before midnight, no set yet: the day waits too', () async {
      await freezes(1);
      at(fri, '23:50');
      n().startWorkout(push(fri));
      at(sat, '00:05');
      WorkoutRepository.instance.reckonStreakDecayAndPersist();
      expect(stock(), 1);
      at(sat, '00:10');
      log(0);
      await n().completeWorkout();
      expect(dayStatus(fri), 'completed');
      expect(stock(), 1);
    });

    test('three hours are over on an open screen: nothing is saved', () async {
      await freezes(1);
      trainLate();
      at(sat, '00:30');
      log(1); // moves the end to 03:30
      at(sat, '03:29');
      expect(n().dropIfOver(), isFalse);
      at(sat, '06:00');
      await n().completeWorkout();
      await settled();
      expect(s().workoutDay, isNull);
      expect(sets(fri, 'Test Bench'), isEmpty);
      expect(dayStatus(fri), 'planned');
      expect(UnfinishedWorkoutStore.missedDay(), fri);
      expect(stock(), 0, reason: 'now judged');
      n().logSets(0, {0});
      expect(box().get(UnfinishedWorkoutStore.key), isNull);
    });

    test('completed another way meanwhile: counted, not held', () async {
      await freezes(1);
      trainLate();
      at(sat, '00:05');
      await plan(fri, status: 'completed');
      expect(UnfinishedWorkoutStore.heldDay(), isNull);
      expect(WorkoutRepository.instance.currentStreak(), 2);
    });

    test('Sunday night: Monday\'s freeze waits, and Sunday is paid first',
        () async {
      for (final d in [fri, sat]) {
        await plan(d, status: 'completed');
      }
      await plan(sun);
      await freezes(0);
      at(sun, '23:15');
      n().startWorkout(push(sun));
      at(sun, '23:50');
      log(0);
      at(mon2, '00:00');
      expect(StreakProgressService.instance.refillIfNewWeek(), isNull);
      expect(progress()['streak_freezes_last_refill'], mon1);
      at(mon2, '00:20');
      await n().completeWorkout();
      await settled();
      expect(progress()['streak_freezes_last_refill'], mon2);
      expect(stock(), 1);
      expect(WorkoutRepository.instance.currentStreak(), 4);
    });

    test('server mode: while held it asks for no judgement and no credit',
        () async {
      SyncFlags.serverFreezeSettleOverrideForTests = null;
      final sent = <Map<String, dynamic>>[];
      settle.resetForTests();
      settle.rpcForTests = (p) async {
        sent.add(p);
        return null;
      };
      settle.timerForTests = (_, _) => Timer(Duration.zero, () {});
      await freezes(1);
      trainLate();
      at(sat, '00:00');
      settle.request('reckon');
      await settle.idle;
      expect(sent.single['p_history_ready'], isFalse);
      expect(sent.single['p_candidates'], isEmpty);

      at(sat, '02:50');
      n().dropIfOver();
      await settled();
      expect(sent.length, greaterThan(1));
      expect(sent.last['p_history_ready'], isTrue);
      expect([for (final x in sent.last['p_candidates'] as List) (x as Map)['d']],
          [fri]);
    });
  });

  test('the observer is the one the store tells', () {
    final src = File('lib/core/services/day_rollover_service.dart')
        .readAsStringSync();
    expect(src,
        contains('UnfinishedWorkoutStore.onHeldDayReleased = _onHeldDayReleased'));
    expect(DayRolloverObserver.instance, isNotNull);
  });
}
