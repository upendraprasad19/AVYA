// Behavioral contract: AS1c session changes (OI-717) T2, the Active Workout
// notifier with the real box. What the user changed in a session is stored
// as facts in `session_changes_<date>` (workoutBox) when the save marks the
// day done.
//
// Plan: docs/plans/athlete-state-as1c-session-changes.md (D2, D3, D5, D6, T2).
// Writers: ActiveWorkoutNotifier.startWorkout (session fields, slots),
//          swapExercise / addExercise (slot), _persistCompletionWrites (the
//          final entries, the record call), WorkoutWriteService
//          .recordSessionChanges.
// Reader:  session_changes.dart readSessions.
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/session_changes_store_behavioral_test.dart
import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/custom_food_rules.dart'
    show utcInstantStamp;
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/readiness.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/train/services/exercise_move_logic.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';

import '../helpers/hive_test_setup.dart';

const _userB = '7a1b2c3d-1111-2222-3333-444444444444';

class _SeededNotifier extends ActiveWorkoutNotifier {
  _SeededNotifier(this.seed);
  final ActiveWorkoutData seed;
  @override
  ActiveWorkoutData build() => seed;
}

class _Token extends Notifier<String> {
  @override
  String build() => 'A';
  void set(String v) => state = v;
}

final _tokenProvider = NotifierProvider<_Token, String>(_Token.new);

ExerciseData ex(String name,
        {String sets = '3',
        String type = 'weight_reps',
        String? kind,
        String? id}) =>
    ExerciseData(
      name: name,
      sets: sets,
      reps: '8',
      weight: '0kg',
      rest: '90s',
      loggingType: type,
      exerciseType: kind,
      exerciseId: id,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  final events = <String>[];
  var idCounter = 0;

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    events.clear();
    idCounter = 0;
    ActiveWorkoutNotifier.debugSessionIdSource = () => 'sess-${++idCounter}';
    ErrorTelemetry.debugOnLogEventForTests = (op, {message}) {
      events.add(op);
    };
  });

  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    ActiveWorkoutNotifier.debugBeforeMarkGate = null;
    ActiveWorkoutNotifier.debugBetweenExerciseSavesGate = null;
    ActiveWorkoutNotifier.debugBeforeSessionChangesRecord = null;
    ActiveWorkoutNotifier.debugSessionIdSource = () => 'unset';
    WorkoutWriteService.debugMarkCompletedResultForTests = null;
    SyncService.pausedForSimulation = false;
    resetTestClock();
    await tearDownHiveForTests(dir);
  });

  String today() => istDateStr(nowWall());

  Object? stored({String? ist}) => HiveService.instance.workoutBox
      .get(sessionChangesKey(ist ?? today()));

  List<Map<String, dynamic>> sessions({String? ist}) =>
      readSessions(stored(ist: ist));

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWith((ref) => ref.watch(_tokenProvider)),
    ]);
    addTearDown(c.dispose);
    c.listen(activeWorkoutProvider, (_, _) {});
    return c;
  }

  ActiveWorkoutNotifier start(ProviderContainer c, List<ExerciseData> exercises,
      {DateTime? date, ReadinessLevel? readiness}) {
    final n = c.read(activeWorkoutProvider.notifier);
    n.startWorkout(
      WorkoutDayData(
        dayNumber: 1,
        name: 'Push',
        date: date ?? nowWall(),
        exercises: exercises,
      ),
      readiness: readiness,
    );
    return n;
  }

  void logWith(ActiveWorkoutNotifier n, int i, List<int> rows,
      {double kg = 50, int reps = 8}) {
    n.logSets(i, rows.toSet());
    for (final r in rows) {
      n.recordSetValues(i, r, SetInputValues(weight: kg, reps: reps));
    }
  }

  Future<void> waitForKey(String key) async {
    for (var i = 0; i < 400; i++) {
      if (HiveService.instance.workoutBox.get(key) != null) return;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    fail('key $key never written');
  }

  Map<String, dynamic> fin(int? slot, String name,
          {String? id,
          int? sets = 3,
          int checked = 0,
          int warmups = 0,
          int warmupRows = 0,
          int sent = 0,
          bool writeFailed = false,
          String chat = 'none',
          int? chatSets,
          int? chatPlanned}) =>
      {
        'slot': slot,
        'name': name,
        'exercise_id': id,
        'sets': sets,
        'checked': checked,
        'warmups': warmups,
        'warmup_rows': warmupRows,
        'sent': sent,
        'write_failed': writeFailed,
        'chat': chat,
        'chat_sets': chatSets,
        'chat_planned': chatPlanned,
      };

  test('a Red-day session with a move, both kinds of change, sets, warm-ups '
      'and a skipped exercise stores the exact facts', () async {
    final fixed = DateTime.now();
    setTestClockTo(fixed);
    final c = container();
    final n = start(
      c,
      [
        ex('Squat', sets: '4', kind: 'compound', id: 'E1'),
        ex('Squat', sets: '9'), // a duplicated name: dropped before slots
        ex('Curl', kind: 'isolation', id: 'E2'),
        ex('Plank', sets: 'max'),
        ex('Row'),
        ex('Dip'),
      ],
      readiness: ReadinessLevel.red,
    );
    expect(c.read(activeWorkoutProvider).exercises[1].sets, '2');
    // Move Plank to the top.
    final moved = moveExerciseInSession(c.read(activeWorkoutProvider),
        from: 2, to: 0);
    expect(n.applyExerciseMove(moved!), isTrue);
    // [Plank, Squat, Curl, Row, Dip]: remove Row (from the middle), swap Dip
    // (the constructor branch: an empty logging type is resolved), add Lunge.
    n.removeExercise(3);
    expect(
        n.swapExercise(
            3,
            const ExerciseData(
                name: 'Pull Up', sets: '3', loggingType: '', exerciseId: 'E9')),
        SessionExerciseChange.applied);
    expect(
        n.addExercise(const ExerciseData(
            name: 'Lunge', sets: '2', exerciseId: 'E7', plannedSlot: 7)),
        SessionExerciseChange.applied);
    n.addSet(1); // Squat 4 -> 5
    n.removeLastSet(2); // Curl 2 -> 1
    // Squat: one checked warm-up, two checked working rows, one unchecked
    // warm-up row.
    n.toggleWarmUp(1, 0);
    logWith(n, 1, [0, 1, 2]);
    n.toggleWarmUp(1, 4);
    // Curl: a checked row with no values (not saved).
    n.logSets(2, {0});
    logWith(n, 0, [0], kg: 0, reps: 30);
    logWith(n, 3, [0]);
    await n.completeWorkout();

    final stamp = utcInstantStamp(fixed);
    expect(stored(), {
      'type': 'session_changes',
      'v': 1,
      'sessions': [
        {
          'id': 'sess-1',
          'started_at': stamp,
          'completed_at': stamp,
          'readiness': 'red',
          'planned': [
            {'slot': 0, 'name': 'Squat', 'exercise_id': 'E1', 'sets': 4},
            {'slot': 1, 'name': 'Curl', 'exercise_id': 'E2', 'sets': 3},
            {'slot': 2, 'name': 'Plank', 'exercise_id': null, 'sets': null},
            {'slot': 3, 'name': 'Row', 'exercise_id': null, 'sets': 3},
            {'slot': 4, 'name': 'Dip', 'exercise_id': null, 'sets': 3},
          ],
          'readiness_drop': {'slot': 1, 'from': 3, 'to': 2},
          'final': [
            fin(2, 'Plank', sets: null, checked: 1, sent: 1),
            fin(0, 'Squat',
                id: 'E1', sets: 5, checked: 2, warmups: 1, warmupRows: 2, sent: 2),
            fin(1, 'Curl', id: 'E2', sets: 1, checked: 1),
            fin(4, 'Pull Up', id: 'E9', checked: 1, sent: 1),
            fin(null, 'Lunge', id: 'E7', sets: 2),
          ],
        },
      ],
    });
  });

  test('the copyWith branch of a swap keeps the slot too; a non-Red day has '
      'no drop and its readiness', () async {
    final c = container();
    final n = start(c, [ex('A'), ex('B')], readiness: ReadinessLevel.green);
    expect(
        n.swapExercise(1, ex('C', sets: '4')), SessionExerciseChange.applied);
    logWith(n, 0, [0]);
    await n.completeWorkout();
    final s = sessions().single;
    expect(s['readiness'], 'green');
    expect(s['readiness_drop'], isNull);
    expect((s['final'] as List).map((e) => (e as Map)['slot']), [0, 1]);
    expect(((s['final'] as List)[1] as Map)['sets'], 4);
  });

  test('a Red drop on a non-numeric sets text: planned null, from 3', () async {
    final c = container();
    final n = start(c, [ex('A', sets: 'x', kind: 'isolation')],
        readiness: ReadinessLevel.red);
    logWith(n, 0, [0]);
    await n.completeWorkout();
    final s = sessions().single;
    expect(((s['planned'] as List).single as Map)['sets'], isNull);
    expect(s['readiness_drop'], {'slot': 0, 'from': 3, 'to': 2});
  });

  test('the timer tick keeps every session field', () {
    fakeAsync((fa) {
      final c = container();
      final n = start(c, [ex('A'), ex('B')], readiness: ReadinessLevel.red);
      final before = c.read(activeWorkoutProvider);
      fa.elapse(const Duration(seconds: 3));
      final after = c.read(activeWorkoutProvider);
      expect(identical(before, after), isFalse,
          reason: 'the tick rebuilt the state');
      expect(after.sessionId, 'sess-1');
      expect(after.sessionStartedAt, before.sessionStartedAt);
      expect(after.plannedSnapshot, before.plannedSnapshot);
      expect(after.plannedSnapshot, isNotEmpty);
      expect(after.readinessLevel, ReadinessLevel.red);
      expect(after.exercises.map((e) => e.plannedSlot), [0, 1]);
      n.cancelWorkout();
    });
  });

  test('a DISCARD (a new start) mints a new id', () async {
    final c = container();
    start(c, [ex('A')]);
    expect(c.read(activeWorkoutProvider).sessionId, 'sess-1');
    final n = start(c, [ex('A')]);
    expect(c.read(activeWorkoutProvider).sessionId, 'sess-2');
    logWith(n, 0, [0]);
    await n.completeWorkout();
    expect(sessions().single['id'], 'sess-2');
  });

  test('review mode writes nothing again and its buttons still work',
      () async {
    final c = container();
    final n = start(c, [ex('A'), ex('B')]);
    logWith(n, 0, [0]);
    await n.completeWorkout();
    final first = stored();
    n.reopenWorkout();
    n.addSet(1);
    expect(c.read(activeWorkoutProvider).exercises[1].sets, '4');
    n.removeExercise(1);
    expect(c.read(activeWorkoutProvider).exercises.length, 1);
    await n.completeWorkout();
    expect(stored(), first);
    expect(sessions().length, 1);
  });

  test('a session that saves nothing writes nothing (OI-361)', () async {
    final c = container();
    final n = start(c, [ex('A')]);
    n.logSets(0, {0}); // checked, no values
    await n.completeWorkout();
    expect(stored(), isNull);
  });

  test('a state with no session id saves its logs and records nothing',
      () async {
    final c = ProviderContainer(overrides: [
      authUserIdTokenProvider.overrideWithValue('A'),
      activeWorkoutProvider.overrideWith(() => _SeededNotifier(ActiveWorkoutData(
            workoutDay: WorkoutDayData(
                dayNumber: 1, name: 'Push', date: nowWall(), exercises: [ex('A')]),
            exercises: [ex('A')],
            checkedSets: const {'0-0': true},
            setInputValues: const {'0-0': SetInputValues(weight: 40, reps: 5)},
          ))),
    ]);
    addTearDown(c.dispose);
    await c.read(activeWorkoutProvider.notifier).completeWorkout();
    expect(
        HiveService.instance.workoutBox
            .get(WorkoutWriteService.exlogKey(nowWall(), 'A')),
        isNotNull);
    expect(stored(), isNull);
  });

  test('two sessions on one day give two entries, in order', () async {
    final c = container();
    var n = start(c, [ex('A')]);
    logWith(n, 0, [0]);
    await n.completeWorkout();
    n = start(c, [ex('B')]);
    logWith(n, 0, [0]);
    await n.completeWorkout();
    expect(sessions().map((s) => s['id']), ['sess-1', 'sess-2']);
    expect(((sessions()[1]['final'] as List).single as Map)['name'], 'B');
  });

  test('an account switch between two exercise saves stops the loop as '
      'today and records nothing', () async {
    final c = container();
    final n = start(c, [ex('A'), ex('B')]);
    logWith(n, 0, [0]);
    logWith(n, 1, [0]);
    final gate = Completer<void>();
    ActiveWorkoutNotifier.debugBetweenExerciseSavesGate = gate;
    final done = n.completeWorkout();
    await waitForKey(WorkoutWriteService.exlogKey(nowWall(), 'A'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await HiveUserSession.openForUser(_userB);
    c.read(_tokenProvider.notifier).set('B');
    expect(c.read(activeWorkoutProvider).exercises, isEmpty,
        reason: 'the account change reset the session');
    gate.complete();
    await done;
    final boxB = HiveService.instance.workoutBox;
    expect(HiveUserSession.currentOwnerFullId, _userB);
    expect(boxB.get(WorkoutWriteService.exlogKey(nowWall(), 'B')), isNull,
        reason: 'no row of the first account in the second account\'s box');
    expect(boxB.keys.where((k) => '$k'.startsWith(kSessionChangesPrefix)),
        isEmpty);
    await HiveUserSession.openForUser(kTestUserId);
    expect(stored(), isNull);
  });

  test('an account switch before the mark records nothing in either box',
      () async {
    final c = container();
    final n = start(c, [ex('A')]);
    logWith(n, 0, [0]);
    final gate = Completer<void>();
    ActiveWorkoutNotifier.debugBeforeMarkGate = gate;
    final done = n.completeWorkout();
    await waitForKey(WorkoutWriteService.exlogKey(nowWall(), 'A'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await HiveUserSession.openForUser(_userB);
    gate.complete();
    await done;
    expect(
        HiveService.instance.workoutBox.keys
            .where((k) => '$k'.startsWith(kSessionChangesPrefix)),
        isEmpty);
    expect(events, isNot(contains('session_changes_write_failed')),
        reason: 'an account switch is not a failed write: no call');
    await HiveUserSession.openForUser(kTestUserId);
    expect(stored(), isNull);
  });

  test('a failed markCompleted writes no record', () async {
    WorkoutWriteService.debugMarkCompletedResultForTests =
        (_) => WriteResult.fail('forced');
    final c = container();
    final n = start(c, [ex('A')]);
    logWith(n, 0, [0]);
    await n.completeWorkout();
    expect(stored(), isNull);
    expect(events, contains('active_workout_mark_completed_failed'));
  });

  test('a failed logExercise is recorded as write_failed', () async {
    final c = container();
    final n = start(c, [ex('Hold', type: 'timed'), ex('B')]);
    n.logSets(0, {0});
    n.recordSetValues(0, 0, const SetInputValues(durationSeconds: 999999));
    logWith(n, 1, [0]);
    await n.completeWorkout();
    final finals = sessions().single['final'] as List;
    expect((finals[0] as Map)['write_failed'], isTrue);
    expect((finals[0] as Map)['sent'], 1);
    expect((finals[1] as Map)['write_failed'], isFalse);
  });

  test('a swap made during the save appears exactly as the loop sent it',
      () async {
    final c = container();
    final n = start(c, [ex('A'), ex('B')]);
    logWith(n, 0, [0]);
    logWith(n, 1, [0]);
    final gate = Completer<void>();
    ActiveWorkoutNotifier.debugBetweenExerciseSavesGate = gate;
    final done = n.completeWorkout();
    await waitForKey(WorkoutWriteService.exlogKey(nowWall(), 'A'));
    // A was already sent; B not yet.
    expect(n.swapExercise(0, ex('C')), SessionExerciseChange.applied);
    expect(n.swapExercise(1, ex('D')), SessionExerciseChange.applied);
    gate.complete();
    await done;
    final finals = sessions().single['final'] as List;
    expect(finals, [fin(0, 'A', checked: 1, sent: 1), fin(1, 'D')]);
    expect(
        HiveService.instance.workoutBox
            .get(WorkoutWriteService.exlogKey(nowWall(), 'B')),
        isNull);
  });

  test('a past plan day completed today is dated today', () async {
    final c = container();
    final n = start(c, [ex('A')],
        date: nowWall().subtract(const Duration(days: 3)));
    logWith(n, 0, [0]);
    await n.completeWorkout();
    expect(sessions().single['id'], 'sess-1');
    expect(
        stored(
            ist: istDateStr(nowWall().subtract(const Duration(days: 3)))),
        isNull);
  });

  test('a finish across IST midnight is dated the day it started', () async {
    final startAt = DateTime.parse('2026-12-20T18:20:00Z'); // 23:50 IST
    final endAt = DateTime.parse('2026-12-20T18:40:00Z'); // 00:10 IST, 21st
    setTestClockTo(startAt);
    final c = container();
    final n = start(c, [ex('A')], date: startAt);
    logWith(n, 0, [0]);
    setTestClockTo(endAt);
    await n.completeWorkout();
    expect(stored(ist: '2026-12-21'), isNull);
    final s = sessions(ist: '2026-12-20').single;
    expect(s['started_at'], utcInstantStamp(startAt));
    expect(s['completed_at'], utcInstantStamp(endAt));
  });

  test('chat-logged: done, re-opened, and one swapped in', () async {
    Future<void> coachLog(String name, int n) async {
      final r = await WorkoutWriteService.instance.logExercise(
        date: nowWall(),
        exerciseName: name,
        sets: [
          for (var i = 0; i < n; i++)
            ExerciseSet(
                weightKg: 60,
                reps: 8,
                loggedAtMs: DateTime.now().millisecondsSinceEpoch - 120000 + i),
        ],
        source: WriteSource.aiCoach,
      );
      expect(r.success, isTrue, reason: r.errorMessage);
    }

    await coachLog('Bench', 1);
    await coachLog('Squat', 2);
    await coachLog('Dips', 1);
    final c = container();
    final n = start(c, [ex('Bench'), ex('Squat'), ex('Row')]);
    expect(n.reopenChatLogged(1, 'Squat'), isTrue);
    logWith(n, 1, [0]);
    expect(n.swapExercise(2, ex('Dips')), SessionExerciseChange.applied);
    await n.completeWorkout();
    final finals = sessions().single['final'] as List;
    expect(finals[0],
        fin(0, 'Bench', chat: 'done', chatSets: 1, chatPlanned: 3));
    expect(
        finals[1],
        fin(1, 'Squat',
            sets: 1,
            checked: 1,
            sent: 1,
            chat: 'reopened',
            chatSets: 2,
            chatPlanned: 3));
    expect(finals[2],
        fin(2, 'Dips', chat: 'done', chatSets: 1, chatPlanned: 3));
  });

  test('a record step that throws never skips the bookkeeping', () async {
    ActiveWorkoutNotifier.debugBeforeSessionChangesRecord =
        () => throw StateError('boom');
    final c = container();
    final n = start(c, [ex('A')]);
    logWith(n, 0, [0]);
    await n.completeWorkout();
    expect(c.read(activeWorkoutProvider).isSaved, isTrue);
    expect(stored(), isNull);
    expect(events, contains('session_changes_write_failed'));
    expect(events, isNot(contains('completion_bookkeeping_owner_changed')));
    final progress = HiveService.instance.userBox.get('progress');
    expect(progress, isA<Map>(), reason: 'afterCompletion minted progress');
  });

  test('a record that fails never fails the completion', () async {
    // A value of a newer shape: the writer refuses, the day is still done.
    await HiveService.instance.workoutBox
        .put(sessionChangesKey(today()), {'type': 'session_changes', 'v': 2});
    final c = container();
    final n = start(c, [ex('A')]);
    logWith(n, 0, [0]);
    await n.completeWorkout();
    expect(c.read(activeWorkoutProvider).isSaved, isTrue);
    expect(stored(), {'type': 'session_changes', 'v': 2});
    expect(events, contains('session_changes_newer_version'));
    expect(events, contains('session_changes_write_failed'));
    expect(
        HiveService.instance.workoutBox.get(WorkoutWriteService.wlogKey(nowWall())),
        isNotNull);
  });
}
