@Timeout(Duration(minutes: 5))
library;

// OI-393 (diagnose f3b8a2): a device that does not hold today's log of an
// exercise and logs a set of it used to push `set_number` 1, and the trigger of
// migration 155 deleted the sets another device had written. Now such a log
// carries `cloud_unread`, and the push reads the cloud's day first and adds its
// sets. Real writer, real push, the stub server. The stub has no trigger: the
// tests read the `set_number` of every summary sent, above which it deletes.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/pending_exlog_deletes.dart';
import 'package:icanbefitter/core/services/sync/exlog_push_tracker.dart';
import 'package:icanbefitter/core/services/sync/exlog_restore_rules.dart';
import 'package:icanbefitter/core/services/sync_retry_controller.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import '../sync/sync_domain_skip_harness.dart';

const _wle = 'workout_log_exercises';
const _wls = 'workout_log_sets';
const _day = '2026-09-02';
const _name = 'Lat Pulldown';
final _date = DateTime.utc(2026, 9, 2, 6);

Map<String, dynamic> _summary(List<(double, int)> sets,
        {String name = _name, String day = _day, int? count, String? at, String? deletedAt}) =>
    {
      'id': 'sum-$name-$day-${count ?? sets.length}',
      'user_id': kTestUserId,
      'workout_log_id': SyncService.workoutLogIdForDate(day),
      'exercise_id': name,
      'exercise_name': name,
      'set_number': count ?? sets.length,
      'weight_kg': 70.0,
      'reps': sets.fold<int>(0, (a, s) => a + s.$2),
      'duration_seconds': 0,
      'distance_km': null,
      'logging_type': 'weight_reps',
      'is_pr': false,
      'completed_at': at ?? '${day}T05:00:00+00:00',
      'created_at': at ?? '${day}T05:00:00+00:00',
      'deleted_at': deletedAt,
    };

List<Map<String, dynamic>> _sets(List<(double, int)> sets, {String name = _name, String day = _day}) => [
      for (final (i, s) in sets.indexed)
        {
          'id': 'set-$name-$day-$i',
          'user_id': kTestUserId,
          'workout_log_id': SyncService.workoutLogIdForDate(day),
          'exercise_id': name,
          'set_number': i + 1,
          'weight_kg': s.$1,
          'reps': s.$2,
          'duration_secs': null,
          'distance_km': null,
          'completed_at': '${day}T05:00:00+00:00',
          'created_at': '${day}T05:00:00+00:00',
        },
    ];

void main() {
  final h = SyncHarness();
  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..readReplies.clear()
      ..writeFailers.clear();
    h.server.pagedTables[_wle] = [];
    h.server.pagedTables[_wls] = [];
  });
  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    WorkoutWriteService.onCloudSetsAdded = null;
    HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
    await h.tearDown();
  });

  final box = () => HiveService.instance.workoutBox;
  final key = WorkoutWriteService.exlogKey(_date, _name);
  Map row([String? k]) => box().get(k ?? key) as Map;
  List<(double, int)> held([String? k]) => [
        for (final s in row(k)['sets'] as List)
          (((s as Map)['weight_kg'] as num).toDouble(), (s['reps'] as num).toInt()),
      ];

  void cloud(List<(double, int)> sets, {int? count, int? came, String? at, String? deletedAt}) {
    h.server.pagedTables[_wle] = [_summary(sets, count: count, at: at, deletedAt: deletedAt)];
    h.server.pagedTables[_wls] = _sets(sets).take(came ?? sets.length).toList();
  }

  Future<void> log(double w, int reps, {int? atMs, String name = _name}) async {
    final r = await WorkoutWriteService.instance.logExercise(
        date: _date,
        exerciseName: name,
        sets: [ExerciseSet(weightKg: w, reps: reps, loggedAtMs: atMs)],
        source: WriteSource.activeWorkout);
    expect(r.success, isTrue, reason: '${r.errorMessage}');
  }

  Future<void> settle() async {
    await SyncService.instance.pushExerciseLogsForSyncDomain().timeout(const Duration(minutes: 1));
    await ExlogPushState.debugAwaitExlogFollowUpsIfCreated(timeout: const Duration(seconds: 10));
    await SyncService.instance.pushExerciseLogsForSyncDomain().timeout(const Duration(minutes: 1));
  }

  /// The set counts the summary pushes sent, in order: the trigger deletes every
  /// set above each of them.
  List<int> sentCounts([String name = _name]) => [
        for (final r in h.server.writesTo(_wle))
          if (r.method == 'POST')
            for (final m in r.rows)
              if (m['exercise_id'] == name) (m['set_number'] as num).toInt(),
      ];
  List<(int, double, int)> sentSets() => [
        for (final m in h.server.writesTo(_wls).last.rows)
          ((m['set_number'] as num).toInt(), (m['weight_kg'] as num).toDouble(), (m['reps'] as num).toInt()),
      ];

  test('a set logged where the log of the other device is missing adds to it', () async {
    cloud([(60, 10), (65, 8), (70, 6)]);
    // The log's id is the day's, the same for every account.
    h.server.pagedTables[_wls]!.insert(0, {..._sets([(999, 1)]).single, 'id': 'x', 'user_id': 'somebody-else'});
    h.server.pagedTables[_wle]!.insert(0, {
      ..._summary([(999, 1)], count: 9, at: DateTime.now().toUtc().toIso8601String()),
      'user_id': 'somebody-else',
    });
    await log(50, 12);
    await settle();
    expect(sentCounts(), isNotEmpty);
    expect(sentCounts().toSet(), {4}, reason: 'one count below 4 deletes sets in the cloud');
    expect(sentSets(), [(1, 60, 10), (2, 65, 8), (3, 70, 6), (4, 50, 12)]);
    expect(held(), [(60, 10), (65, 8), (70, 6), (50, 12)]);
    expect(row()['set_number'], 4);
    expect(row()['reps_completed'], 36);
    expect(row()['weight_kg'], 70);
    expect(row()['volume_kg'], 60 * 10 + 65 * 8 + 70 * 6 + 50 * 12);
    expect(row().containsKey('cloud_unread'), isFalse);
  });

  test('the cloud is asked once: later sets are pushed as they are', () async {
    cloud([(60, 10)]);
    await log(50, 12, atMs: 1);
    await settle();
    // The cloud now holds this device's own sets as well.
    cloud([(60, 10), (50, 12)]);
    h.server.clear();
    await log(55, 12, atMs: 200000);
    await settle();
    expect(held(), [(60, 10), (50, 12), (55, 12)]);
    expect(sentCounts().toSet(), {3});
    expect(h.server.requests.where((r) => r.method == 'GET' && r.table == _wls), isEmpty);
  });

  test('nothing in the cloud: the log is pushed as it is, in the same pass', () async {
    await log(50, 12);
    await settle();
    expect(sentCounts().toSet(), {1});
    expect(row().containsKey('cloud_unread'), isFalse);
  });

  test('the cloud cannot be read: nothing is pushed until it can', () async {
    cloud([(60, 10), (65, 8)]);
    h.server.readReplies[_wls] = const StubReadReply(504, 'upstream request timeout');
    final outages = SyncRetryController.instance.retryableFailureSeq;
    await log(50, 12);
    await settle();
    expect(sentCounts(), isEmpty);
    expect(SyncRetryController.instance.retryableFailureSeq, greaterThan(outages), reason: 'the retry sends it');
    expect(held(), [(50, 12)]);
    await log(55, 11);
    await settle();
    expect(sentCounts(), isEmpty, reason: 'one more set does not take the mark off');
    h.server.readReplies.remove(_wls);
    await settle();
    expect(sentCounts().toSet(), {4});
  });

  test('the other device is still sending its sets: wait; after a day take what is there', () async {
    final now = DateTime.now().toUtc();
    cloud([(60, 10), (65, 8)], came: 1, at: now.subtract(const Duration(minutes: 1)).toIso8601String());
    await log(50, 12);
    await settle();
    expect(sentCounts(), isEmpty);
    expect(await SyncService.instance.flushForSignOut(), isFalse, reason: 'the sign-out says that a log is unsent');
    SyncService.instance.stayedSignedIn();
    expect(SyncService.instance.hasUnsentPushes, isTrue);
    await settle();
    h.server.clear();
    await SyncService.instance.pushExerciseLogsForSyncDomain();
    await ExlogPushState.debugAwaitExlogFollowUpsIfCreated(timeout: const Duration(seconds: 10));
    expect(h.server.requests.where((r) => r.method == 'GET' && r.table == _wle), hasLength(1),
        reason: 'waiting calls for no pass of its own');
    cloud([(60, 10), (65, 8)], came: 1, at: now.subtract(const Duration(days: 2)).toIso8601String());
    await settle();
    expect(held(), [(60, 10), (50, 12)]);
    expect(sentCounts().toSet(), {2});
  });

  test('a summary of one set without its set row counts as that set', () async {
    cloud([(70, 9)], came: 0);
    await log(50, 12);
    await settle();
    expect(held(), [(70, 9), (50, 12)]);
  });

  test('what the user deleted stays deleted: tombstones, and a delete still queued', () async {
    cloud([(60, 10)], deletedAt: '${_day}T06:00:00+00:00');
    await log(50, 12);
    await settle();
    expect(held(), [(50, 12)]);

    // The delete has not reached the cloud (its write fails) when the exercise
    // is logged again.
    await WorkoutWriteService.instance.deleteLog(logKey: key, source: WriteSource.editSheet);
    cloud([(60, 10)]);
    h.server.writeFailers[_wle] =
        (r) => r.method == 'PATCH' ? {'message': 'no', 'code': 'XX000'} : null;
    expect(PendingExlogDeletes.read(), isNotEmpty);
    await log(40, 15);
    h.server.clear();
    h.server.readReplies[_wle] = const StubReadReply(500, {'message': 'down'});
    await settle();
    // Another device logged it anew after that delete: that one counts.
    cloud([(30, 20)], at: DateTime.now().add(const Duration(minutes: 1)).toUtc().toIso8601String());
    h.server.readReplies.clear();
    await settle();
    expect(held(), [(30, 20), (40, 15)]);
  });

  test('a row older than a delete that still waits is not added', () async {
    await log(50, 12);
    await settle();
    h.server.writeFailers[_wle] =
        (r) => r.method == 'PATCH' ? {'message': 'no', 'code': 'XX000'} : null;
    await WorkoutWriteService.instance.deleteLog(logKey: key, source: WriteSource.editSheet);
    expect(PendingExlogDeletes.read(), isNotEmpty);
    // Written in the very millisecond of the delete: the drain takes it, too.
    final at = PendingExlogDeletes.read().single['deleted_at_ms'] as int;
    cloud([(50, 12)], at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true).toIso8601String());
    // An older delete of the same log queued after it does not count.
    await PendingExlogDeletes.add(
        workoutLogId: SyncService.workoutLogIdForDate(_day), exerciseId: _name, setNumber: 7, deletedAtMs: 1000);
    await log(40, 15);
    await settle();
    expect(held(), [(40, 15)]);
  });

  test('addCloudSets leaves a log without the mark alone (another pass was faster)', () async {
    await log(50, 12);
    await settle();
    expect(await WorkoutWriteService.instance.addCloudSets(key, [{'weight_kg': 60, 'reps': 10}]), isFalse);
    expect(held(), [(50, 12)]);
  });

  test('a log moved onto a day the device did not know asks for that day', () async {
    await log(50, 12);
    await settle();
    const to = '2026-09-04';
    h.server.pagedTables[_wle] = [_summary([(60, 10), (65, 8)], day: to)];
    h.server.pagedTables[_wls] = _sets([(60, 10), (65, 8)], day: to);
    h.server.clear();
    await WorkoutWriteService.instance.moveExerciseLogs(fromDate: _day, toDate: to);
    await settle();
    expect(held(WorkoutWriteService.exlogKey(DateTime.utc(2026, 9, 4), _name)), [(60, 10), (65, 8), (50, 12)]);
    expect(sentCounts().toSet(), {3});
  });

  test('a log deleted or moved away before its first push leaves the sets of the other device', () async {
    h.server.readReplies[_wle] = const StubReadReply(500, {'message': 'down'});
    await log(50, 12);
    await WorkoutWriteService.instance.deleteLog(logKey: key, source: WriteSource.editSheet);
    expect(PendingExlogDeletes.read(), isEmpty);
    await log(50, 12);
    await WorkoutWriteService.instance.moveExerciseLogs(fromDate: _day, toDate: '2026-09-04');
    expect(PendingExlogDeletes.read(), isEmpty);
    h.server.readReplies.clear();
    await settle();
    await WorkoutWriteService.instance.deleteLog(
        logKey: WorkoutWriteService.exlogKey(DateTime.utc(2026, 9, 4), _name), source: WriteSource.editSheet);
    expect(PendingExlogDeletes.read(), hasLength(1), reason: 'pushed by now');
  });

  test('a timed exercise: the seconds and the km of the other device count too', () async {
    const run = 'Treadmill Run';
    h.server.pagedTables[_wle] = [
      {..._summary([(0, 0), (0, 0)], name: run), 'logging_type': 'cardio', 'duration_seconds': 900, 'distance_km': 2.5},
    ];
    h.server.pagedTables[_wls] = [
      for (final (i, s) in _sets([(0, 0), (0, 0)], name: run).indexed)
        {...s, 'duration_secs': i == 0 ? 600 : 300, 'distance_km': i == 0 ? 2.0 : 0.5},
    ];
    final r = await WorkoutWriteService.instance.logExercise(
        date: _date,
        exerciseName: run,
        sets: [const ExerciseSet(weightKg: 0, reps: 0, durationSec: 120)],
        loggingTypeHint: 'cardio',
        source: WriteSource.activeWorkout);
    expect(r.success, isTrue);
    await settle();
    final sent = h.server.writesTo(_wle).last.rows.single;
    expect((sent['set_number'], sent['duration_seconds'], sent['distance_km']), (3, 1020, 2.5));
  });

  test('two exercises of one day: each gets its own sets, one read for both', () async {
    h.server.pagedTables[_wle] = [_summary([(60, 10), (65, 8)]), _summary([(20, 15)], name: 'Barbell Curl')];
    h.server.pagedTables[_wls] = [..._sets([(60, 10), (65, 8)]), ..._sets([(20, 15)], name: 'Barbell Curl')];
    h.server.readReplies[_wle] = const StubReadReply(500, {'message': 'down'});
    await log(50, 12);
    await log(22.5, 12, name: 'Barbell Curl');
    await settle();
    h.server.readReplies.clear();
    h.server.clear();
    final said = <String>[];
    ErrorTelemetry.debugOnLogEventForTests = (op, {message}) {
      if (op == 'exlog_cloud_sets_added') said.add('$message');
    };
    var told = 0;
    WorkoutWriteService.onCloudSetsAdded = () => told++;
    await settle();
    expect(held(), [(60, 10), (65, 8), (50, 12)]);
    expect(held(WorkoutWriteService.exlogKey(_date, 'Barbell Curl')), [(20, 15), (22.5, 12)]);
    expect(h.server.requests.where((r) => r.method == 'GET' && r.table == _wls), hasLength(1));
    expect(told, 1, reason: 'the screens are told, once');
    expect(said, ['logs=2']);
  });

  test('two days that cannot be read: the second is not tried', () async {
    h.server.readReplies[_wle] = const StubReadReply(500, {'message': 'down'});
    await log(50, 12);
    await WorkoutWriteService.instance.logExercise(
        date: DateTime.utc(2026, 9, 3, 6),
        exerciseName: _name,
        sets: [const ExerciseSet(weightKg: 50, reps: 12)],
        source: WriteSource.activeWorkout);
    await settle();
    h.server.clear();
    await SyncService.instance.pushExerciseLogsForSyncDomain();
    expect(h.server.requests.where((r) => r.method == 'GET' && r.table == _wle), hasLength(1));
    h.server.readReplies.clear();
    await settle();
    expect(sentCounts(), hasLength(2));
  });

  test('an edit before the first push keeps the mark, and the other sets', () async {
    cloud([(60, 10)]);
    h.server.readReplies[_wle] = const StubReadReply(500, {'message': 'down'});
    await log(50, 12);
    await settle();
    await WorkoutWriteService.instance.editLog(logKey: key, source: WriteSource.editSheet, updates: {
      'sets_detail': [
        {'set_number': 1, 'weight_kg': 52.5, 'reps': 11},
      ],
    });
    h.server.readReplies.remove(_wle);
    await settle();
    expect(held(), [(60, 10), (52.5, 11)]);
    expect(sentSets(), [(1, 60, 10), (2, 52.5, 11)]);
  });

  test('a restored log carries no mark and is not read again', () async {
    cloud([(60, 10), (65, 8)]);
    await SyncService.instance.restoreExerciseLogsForSyncDomain(since: '2020-01-01T00:00:00Z');
    h.server.clear();
    await log(50, 12);
    await settle();
    expect(held(), [(60, 10), (65, 8), (50, 12)]);
    expect(sentCounts().toSet(), {3});
  });

  test('switched off: pushed as before, and the mark goes', () async {
    await HiveService.instance.configBox.put('disable_exlog_add_to_cloud', true);
    cloud([(60, 10), (65, 8)]);
    await log(50, 12);
    await settle();
    expect(sentCounts().toSet(), {1});
    // A log marked before the switch was set is pushed too.
    await box().put(key, {...row(), 'cloud_unread': true, 'updated_at_ms': 1});
    await settle();
    expect(row().containsKey('cloud_unread'), isFalse);
    h.server.clear();
    await log(50, 12, name: 'Barbell Curl');
    final curl = WorkoutWriteService.exlogKey(_date, 'Barbell Curl');
    expect(row(curl).containsKey('cloud_unread'), isFalse);
    await WorkoutWriteService.instance.deleteLog(logKey: curl, source: WriteSource.editSheet);
    expect(PendingExlogDeletes.read(), hasLength(1), reason: 'the queue as before');
    await WorkoutWriteService.instance.moveExerciseLogs(fromDate: _day, toDate: '2026-09-04');
    expect(row(WorkoutWriteService.exlogKey(DateTime.utc(2026, 9, 4), _name)).containsKey('cloud_unread'), isFalse);
  });

  test('a set the other device adds between the two reads is waited for', () async {
    cloud([(60, 10), (65, 8)]);
    h.server.readReplies[_wle] = const StubReadReply(500, {'message': 'down'});
    await log(50, 12);
    await settle();
    h.server.readReplies.clear();
    final hold = h.server.hold(_wls, method: 'GET');
    final pass = SyncService.instance.pushExerciseLogsForSyncDomain();
    await hold.arrived; // two sets were read
    final now = DateTime.now().toUtc().toIso8601String();
    cloud([(60, 10), (65, 8), (70, 6)], at: now);
    hold.release();
    await pass;
    expect(held(), [(50, 12)]);
    await settle();
    expect(held(), [(60, 10), (65, 8), (70, 6), (50, 12)]);
    expect(sentCounts().toSet(), {4});
  });

  test('another account signs in while the day is read: nothing is written', () async {
    cloud([(60, 10)]);
    h.server.readReplies[_wle] = const StubReadReply(500, {'message': 'down'});
    await log(50, 12);
    await settle();
    h.server.readReplies.clear();
    final hold = h.server.hold(_wle, method: 'GET');
    final pass = SyncService.instance.pushExerciseLogsForSyncDomain();
    await hold.arrived;
    HiveUserSession.debugCurrentUidResolverForTests = () => '00000000-0000-4000-8000-00000000beef';
    hold.release();
    await pass;
    expect(held(), [(50, 12)]);
    expect(row()['cloud_unread'], isTrue);
  });

  test('no sets come into a log while it is being moved', () async {
    await log(50, 12);
    final to = WorkoutWriteService.exlogKey(DateTime.utc(2026, 9, 4), _name);
    final joins = <Future<bool>>[];
    // Between the put on the new day and the delete on the old one.
    final sub = box().watch(key: to).listen((_) {
      if (box().containsKey(key)) {
        joins.add(WorkoutWriteService.instance.addCloudSets(key, [{'weight_kg': 60, 'reps': 10}]));
      }
    });
    await WorkoutWriteService.instance.moveExerciseLogs(fromDate: _day, toDate: '2026-09-04');
    await pumpEventQueue();
    await sub.cancel();
    expect(joins, hasLength(1), reason: 'the window exists');
    expect(await joins.single, isFalse);
    expect(box().containsKey(key), isFalse);
    expect(PendingExlogDeletes.read(), isEmpty);
    // Over: a log made there again takes sets as ever.
    await log(50, 12);
    expect(await WorkoutWriteService.instance.addCloudSets(key, [{'weight_kg': 60, 'reps': 10}]), isTrue);
  });

  test('a move whose put fails leaves the log on its old day', () async {
    await log(50, 12);
    // A value Hive cannot store: the put fails, as on a full disk.
    row()['bad'] = Object();
    await expectLater(
        WorkoutWriteService.instance.moveExerciseLogs(fromDate: _day, toDate: '2026-09-04'), throwsA(anything));
    expect(box().containsKey(WorkoutWriteService.exlogKey(DateTime.utc(2026, 9, 4), _name)), isFalse);
    expect(box().containsKey(key), isTrue);
  });

  test('the join is one step, and an edit that waited for its turn keeps it', () async {
    h.server.readReplies[_wle] = const StubReadReply(500, {'message': 'down'});
    await log(50, 12);
    final edit = WorkoutWriteService.instance
        .editLog(logKey: key, source: WriteSource.editSheet, updates: {'notes': 'slow'});
    final join = WorkoutWriteService.instance.addCloudSets(key, [{'weight_kg': 60, 'reps': 10}]);
    expect(held(), [(60, 10), (50, 12)], reason: 'nothing is awaited before the put');
    await Future.wait([edit, join]);
    expect(held(), [(60, 10), (50, 12)]);
    expect((row()['notes'], row().containsKey('cloud_unread')), ('slow', false));
  });

  test('one log that cannot be written: the other joins, and the screens are told', () async {
    h.server.pagedTables[_wle] = [_summary([(60, 10)]), _summary([(20, 15)], name: 'Barbell Curl')];
    h.server.pagedTables[_wls] = [..._sets([(60, 10)]), ..._sets([(20, 15)], name: 'Barbell Curl')];
    h.server.readReplies[_wle] = const StubReadReply(500, {'message': 'down'});
    await log(50, 12);
    await log(22.5, 12, name: 'Barbell Curl');
    await settle();
    row()['bad'] = Object();
    h.server.readReplies.clear();
    var told = 0;
    WorkoutWriteService.onCloudSetsAdded = () => told++;
    await SyncService.instance.pushExerciseLogsForSyncDomain();
    expect(held(WorkoutWriteService.exlogKey(_date, 'Barbell Curl')), [(20, 15), (22.5, 12)]);
    expect(told, 1);
  });

  test('a move that ends does not open the logs of another one', () async {
    await log(50, 12);
    final to = WorkoutWriteService.exlogKey(DateTime.utc(2026, 9, 4), _name);
    final joins = <Future<bool>>[];
    // Between this move's put and its delete, one of a day without logs is over.
    final sub = box().watch(key: to).listen((_) async {
      await WorkoutWriteService.instance.moveExerciseLogs(fromDate: '2026-01-01', toDate: '2026-01-02');
      if (box().containsKey(key)) {
        joins.add(WorkoutWriteService.instance.addCloudSets(key, [{'weight_kg': 60, 'reps': 10}]));
      }
    });
    await WorkoutWriteService.instance.moveExerciseLogs(fromDate: _day, toDate: '2026-09-04');
    await pumpEventQueue();
    await sub.cancel();
    expect(joins, hasLength(1), reason: 'the window exists');
    expect(await joins.single, isFalse);
  });

  test('an edit says how many sets IT stored, whatever came in since', () async {
    h.server.readReplies[_wle] = const StubReadReply(500, {'message': 'down'});
    await log(50, 12);
    final joins = <Future<bool>>[];
    final sub = box().watch(key: key).listen((_) {
      if (joins.isEmpty) {
        joins.add(WorkoutWriteService.instance.addCloudSets(key, [{'weight_kg': 60, 'reps': 10}]));
      }
    });
    final r = await WorkoutWriteService.instance
        .editLog(logKey: key, source: WriteSource.editSheet, updates: {'notes': 'slow'});
    await pumpEventQueue();
    await sub.cancel();
    expect(r.setCount, 1);
    expect(row()['set_number'], 2);
  });

  test('an edit of a list read before the sets came in is refused', () async {
    cloud([(60, 10), (65, 8)]);
    await log(50, 12);
    await settle();
    final r = await WorkoutWriteService.instance.editLog(
        logKey: key,
        source: WriteSource.editSheet,
        setsWhenRead: 1,
        updates: {
          'sets_detail': [
            {'set_number': 1, 'weight_kg': 52.5, 'reps': 11},
          ],
        });
    expect((r.success, r.code), (false, 'sets_changed'));
    expect(held(), [(60, 10), (65, 8), (50, 12)]);
  });

  test('the app tells the workout screens, and takes the callback back (source)', () {
    final app = File('lib/app.dart').readAsStringSync();
    expect(app, contains("invalidateWorkoutSurfaces(ref.invalidate, source: 'cloud_sets');"));
    expect(app, contains('WorkoutWriteService.onCloudSetsAdded = null;'));
  });

  test('cloudSetsToAdd: the rule by itself', () {
    final now = DateTime.utc(2026, 9, 2, 12);
    final s = _summary([(60, 10), (65, 8)]);
    expect(cloudSetsToAdd(null, const [], now: now), isEmpty);
    expect(cloudSetsToAdd(s, _sets([(60, 10)]), now: now), isNull, reason: 'one set is still to come');
    final all = cloudSetsToAdd(s, _sets([(65, 8), (60, 10), (99, 1)]), now: now)!;
    expect(all.length, 2, reason: 'the summary says two');
    expect(all.first['logged_at_ms'], lessThan(DateTime.utc(2026, 9, 2, 5).millisecondsSinceEpoch - 60000),
        reason: 'or an equal set logged here within the minute counts as a double tap');
    expect(cloudSetsToAdd({...s, 'completed_at': '2026-09-20T05:00:00Z'}, const [], now: now), isEmpty,
        reason: 'a clock far ahead is not waited for');
    final nothing = {...s, 'set_number': 0, 'reps': null, 'weight_kg': null};
    expect(cloudSetsToAdd(nothing, const [], now: now), isEmpty, reason: 'no made-up set of 0 x 0');
  });
}
