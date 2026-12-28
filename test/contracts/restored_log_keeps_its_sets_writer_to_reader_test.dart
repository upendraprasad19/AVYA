@Timeout(Duration(minutes: 3))
library;

// OI-782 (docs/plans/lost-sets.md, diagnose c7d18e). On 2026-12-12 a restore
// brought the summaries of the workouts without their sets. The migrator that
// runs right after it made ONE set out of each total ("70 kg x 20"), the next
// push sent that as the truth, and the server deleted the real sets. A log is
// restored with all its sets now, or not at all.
// restore -> ExlogKeyMigrator -> push, on the real SyncService.

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/exlog_key_migrator.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/sync/exlog_push_tracker.dart';
import 'package:icanbefitter/core/services/sync/exlog_restore_rules.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import '../sync/sync_domain_skip_harness.dart';

const _day = '2026-09-01';
const _lift = 'Lat Pulldown';
const _down = StubReadReply(500, {'message': 'stub', 'code': 'XX000'});

Map<String, dynamic> _summary({int sets = 3, int reps = 20, num kg = 70}) => {
      'id': '00000000-0000-4000-8000-000000001000',
      'user_id': kTestUserId,
      'workout_log_id': SyncService.workoutLogIdForDate(_day),
      'exercise_id': _lift,
      'exercise_name': _lift,
      'set_number': sets,
      'weight_kg': kg,
      'reps': reps,
      'duration_seconds': 0,
      'logging_type': 'weight_reps',
      'is_pr': true,
      'completed_at': '${_day}T10:00:00+00:00',
      'created_at': '${_day}T10:00:00+00:00',
      'deleted_at': null,
    };

List<Map<String, dynamic>> _sets(List<int> reps) => [
      for (var i = 0; i < reps.length; i++)
        {
          'id': '00000000-0000-4000-8000-00000000200$i',
          'user_id': kTestUserId,
          'workout_log_id': SyncService.workoutLogIdForDate(_day),
          'exercise_id': _lift,
          'set_number': i + 1,
          'weight_kg': 70,
          'reps': reps[i],
          'completed_at': '${_day}T10:00:00+00:00',
          'created_at': '${_day}T10:00:00+00:00',
        },
    ];

void main() {
  final h = SyncHarness();
  final key = WorkoutWriteService.exlogKey(DateTime.parse(_day), _lift);
  setUp(() async {
    await h.setUp();
    h.server.clear();
  });
  tearDown(() async {
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    ErrorTelemetry.debugOnLogEventForTests = null;
    await HiveService.instance.configBox.delete('disable_exlog_keep_sets');
    await h.tearDown();
  });

  void cloud({List<int> sets = const [8, 6, 6], int? count}) {
    h.server.pagedTables['workout_log_exercises'] = [
      _summary(sets: count ?? 3),
    ];
    h.server.pagedTables['workout_log_sets'] = _sets(sets);
  }

  Future<void> restore() async {
    await SyncService.instance
        .restoreExerciseLogsForSyncDomain(since: '2020-01-01T00:00:00Z');
    await ExlogPushState.debugAwaitExlogFollowUpsIfCreated(
        timeout: const Duration(seconds: 5));
  }

  Future<void> push() => SyncService.instance.pushExerciseLogsForSyncDomain();
  Map row([String? k]) => HiveService.instance.workoutBox.get(k ?? key) as Map;
  List<Object?> reps() => [
        for (final s in (row()['sets'] as List).cast<Map>()) s['reps'],
      ];
  // Every set count sent for the lift, and every per-set row.
  List<Object?> counts() => [
        for (final w in h.server.writesTo('workout_log_exercises'))
          for (final r in w.body is List ? w.body! as List : [w.body])
            if (r is Map) r['set_number'],
      ];
  // What was sent about one exercise.
  List<Object?> sentOf(String name) => [
        for (final t in ['workout_log_exercises', 'workout_log_sets'])
          for (final w in h.server.writesTo(t))
            if ('${w.body}'.contains(name)) w.body,
      ];

  Map<String, dynamic> other([String name = 'Face Pull', int hour = 9]) => {
        ..._summary(sets: 1, reps: 5, kg: 40),
        'id': '00000000-0000-4000-8000-00000000300$hour',
        'exercise_id': name,
        'exercise_name': name,
        'completed_at': '${_day}T0$hour:00:00+00:00',
      };
  bool has(String name) => HiveService.instance.workoutBox
      .containsKey(WorkoutWriteService.exlogKey(DateTime.parse(_day), name));

  late List<String> failed;
  setUp(() {
    failed = [];
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (e, st, {required reason, extra}) => failed.add(reason);
  });

  for (final (what, arrange) in [
    ('the read of the sets fails',
        () => h.server.readReplies['workout_log_sets'] = _down),
    ('the read of the sets comes back empty',
        () => h.server.pagedTables['workout_log_sets'] = []),
  ]) {
    test('$what: the log is not stored or sent, it counts as failed, and the '
        'next restore brings it whole', () async {
      cloud();
      final logs = h.server.pagedTables['workout_log_exercises']!;
      h.server.pagedTables['workout_log_exercises'] = [...logs, other()];
      arrange();
      await restore();
      expect(has(_lift), isFalse);
      expect(has('Face Pull'), isTrue, reason: 'one set, so it is whole');
      expect(failed, contains('restore_exercise_logs'));
      await ExlogKeyMigrator.runIfNeeded();
      h.server.clear();
      await push();
      expect(sentOf(_lift), isEmpty);

      h.server.readReplies.remove('workout_log_sets');
      cloud();
      h.server.clear();
      failed.clear();
      await restore();
      expect(failed, isEmpty);
      expect(reps(), [8, 6, 6]);
      await push();
      expect(sentOf(_lift), isEmpty);
    });
  }

  test('sets of one log missing: only that one waits, and it is reported',
      () async {
    final said = <String>[];
    ErrorTelemetry.debugOnLogEventForTests = (op, {message}) {
      if (op == 'exlog_left_without_sets') said.add('$message');
    };
    cloud(sets: [8, 6]); // the third did not come
    await restore();
    expect(said, ['logs=1'], reason: 'it is the only one');
    said.clear();
    // One restored before it and one after.
    final logs = h.server.pagedTables['workout_log_exercises']!;
    h.server.pagedTables['workout_log_exercises'] = [
      other('Curl', 8),
      ...logs,
      other(),
    ];
    h.server.clear();
    await restore();
    expect(has(_lift), isFalse);
    expect((has('Curl'), has('Face Pull')), (true, true));
    expect(failed, isEmpty);
    expect(said, ['logs=1']);
    await ExlogKeyMigrator.runIfNeeded();
    await push();
    expect(sentOf(_lift), isEmpty,
        reason: 'the server would delete the set that did not come');
    cloud();
    await restore();
    expect(reps(), [8, 6, 6]);
    expect(said, ['logs=1']);
  });

  test('a log of one set needs none to come, and an account without a log of '
      'several sets has no failure', () async {
    h.server.pagedTables['workout_log_exercises'] = [other()];
    h.server.pagedTables['workout_log_sets'] = [];
    await restore();
    expect(has('Face Pull'), isTrue);
    expect(failed, isEmpty);
  });

  test('a deleted log of several sets is no failure', () async {
    h.server.pagedTables['workout_log_exercises'] = [
      {..._summary(), 'deleted_at': '${_day}T11:00:00+00:00'},
    ];
    h.server.pagedTables['workout_log_sets'] = [];
    for (final older in [false, true]) {
      await HiveService.instance.configBox
          .put('disable_exlog_restore_dedupe', older);
      await restore();
      expect(failed, isEmpty);
      expect(has(_lift), isFalse);
    }
  });

  test('a log of this device is not touched when its sets do not come',
      () async {
    cloud();
    await restore();
    final before = Map<String, dynamic>.from(row());
    final said = <String>[];
    ErrorTelemetry.debugOnLogEventForTests = (op, {message}) => said.add(op);
    for (final came in [<int>[8], <int>[]]) {
      cloud(sets: came);
      await restore();
      expect(row(), before);
      expect(failed, isEmpty, reason: 'nothing is missing on this device');
      expect(said, isNot(contains('exlog_left_without_sets')));
    }
  });

  test('a log of this device under the day of its last edit moves to its day '
      'and keeps its sets, whatever comes', () async {
    // Restored under the old rules: the key is the day of `completed_at`.
    final edited = WorkoutWriteService.exlogKey(DateTime.parse('2026-09-03'), _lift);
    cloud();
    await restore();
    await HiveService.instance.workoutBox
        .put(edited, {...row(), 'id': edited, 'date': '2026-09-03'});
    await HiveService.instance.workoutBox.delete(key);
    h.server.pagedTables['workout_log_exercises'] = [
      {..._summary(), 'completed_at': '2026-09-03T10:00:00+00:00'},
    ];
    h.server.pagedTables['workout_log_sets'] = [];
    await restore();
    expect(HiveService.instance.workoutBox.containsKey(edited), isFalse);
    expect(reps(), [8, 6, 6]);
    expect(failed, isEmpty);
  });

  test('under the older restore rules a log without its sets waits too',
      () async {
    await HiveService.instance.configBox
        .put('disable_exlog_restore_dedupe', true);
    addTearDown(() => HiveService.instance.configBox
        .delete('disable_exlog_restore_dedupe'));
    cloud(sets: [8]);
    await restore();
    expect(has(_lift), isFalse);
  });

  test('switched off: one set made out of the totals, as before', () async {
    await HiveService.instance.configBox.put('disable_exlog_keep_sets', true);
    final said = <String>[];
    ErrorTelemetry.debugOnLogEventForTests = (op, {message}) => said.add(op);
    for (final arrange in [
      () => h.server.pagedTables['workout_log_sets'] = [],
      () => h.server.readReplies['workout_log_sets'] = _down,
    ]) {
      await HiveService.instance.workoutBox.clear();
      await HiveService.instance.configBox.delete('exlog_key_migration_v8');
      cloud();
      arrange();
      failed.clear();
      await restore();
      expect(failed, isNot(contains('restore_exercise_logs')));
      expect(has(_lift), isTrue);
      await ExlogKeyMigrator.runIfNeeded();
      expect(reps(), [20]);
      h.server.clear();
      await push();
      expect(counts(), [1], reason: 'the loss of 2026-12-12');
    }
    expect(said, isNot(contains('exlog_left_without_sets')));
  });

  test('which summaries lack their sets', () {
    for (final (count, came, want) in [
      (3, 0, true), (3, 2, true), (3, 3, false), (3, 4, false), //
      (2, 1, true), (1, 0, false), (0, 0, false), (null, 0, false),
    ]) {
      expect(lacksItsSets({'set_number': count}, came), want,
          reason: '$came of $count');
    }
  });
}
