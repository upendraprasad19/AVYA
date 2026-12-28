@Timeout(Duration(minutes: 3))
library;

// OI-782 (docs/plans/lost-sets.md, diagnose c7d18e). On 2026-12-12 a restore
// brought the summaries of the workouts without their sets. The migrator that
// runs right after it made ONE set out of each total ("70 kg x 20"), the next
// push sent that as the truth, and the server deleted the real sets.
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
const _cloudId = '0a1b2c3d-0000-5000-8000-000000000abc';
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
  int setWrites() => h.server.writesTo('workout_log_sets').length;

  /// What an older build left: the row with one set made out of the totals.
  Future<void> collapse() async {
    final config = HiveService.instance.configBox;
    await config.put('disable_exlog_keep_sets', true);
    cloud(sets: []);
    await restore();
    await ExlogKeyMigrator.runIfNeeded();
    await config.delete('disable_exlog_keep_sets');
    expect(reps(), [20], reason: 'precondition: one set of all the reps');
  }

  for (final (what, arrange) in [
    ('the read of the sets fails',
        () => h.server.readReplies['workout_log_sets'] = _down),
    ('the read of the sets comes back empty',
        () => h.server.pagedTables['workout_log_sets'] = []),
  ]) {
    test('$what: the totals stay totals and no single set is sent', () async {
      cloud();
      arrange();
      await restore();
      await ExlogKeyMigrator.runIfNeeded();
      expect(row().containsKey('sets'), isFalse);
      expect(row()['set_number'], 3);
      expect(row()['reps_completed'], 20);

      // Even when it is pushed (a changed row), it says what it is.
      await HiveService.instance.workoutBox
          .put(key, {...row(), 'has_warmup_sets': true});
      h.server.clear();
      await push();
      expect(counts(), [3]);
      expect(setWrites(), 0);
    });
  }

  test('the next restore puts the sets back, and nothing is sent', () async {
    cloud();
    h.server.readReplies['workout_log_sets'] = _down;
    await restore();
    await ExlogKeyMigrator.runIfNeeded();
    h.server.readReplies.remove('workout_log_sets');
    h.server.clear();
    await restore();
    expect(reps(), [8, 6, 6]);
    await push();
    expect(counts(), isEmpty);
    expect(setWrites(), 0);
  });

  test('a row an older build made one set of gets its sets back', () async {
    await collapse();
    cloud();
    await restore();
    expect(reps(), [8, 6, 6]);
    expect(row()['set_number'], 3);
  });

  test('sets that came only in part replace nothing', () async {
    await collapse();
    cloud(sets: [8, 6]);
    await restore();
    expect(reps(), [20]);
  });

  test('what the user changed or logged here wins', () async {
    final box = HiveService.instance.workoutBox;
    await collapse();
    cloud();
    final collapsed = Map<String, dynamic>.from(row());
    for (final mine in [
      {...collapsed, 'reps_completed': 12},
      {...collapsed, 'weight_kg': 72.5},
      {...collapsed, 'workout_log_id': 'wlog_$_day'},
      {...collapsed, 'set_number': 2}..remove('sets'),
      {
        ...collapsed,
        'sets': [
          {'weight_kg': 70.0, 'reps': 20, 'set_number': 1},
        ],
      },
      {
        ...collapsed,
        'sets': [
          {'weight_kg': 70.0, 'reps': 10},
          {'weight_kg': 70.0, 'reps': 10},
        ],
      },
    ]) {
      await box.put(key, mine);
      await restore();
      expect(row(), mine);
    }
  });

  test('a log of one set is left alone, however often it is restored',
      () async {
    final box = HiveService.instance.workoutBox;
    h.server.pagedTables['workout_log_exercises'] = [_summary(sets: 1)];
    h.server.pagedTables['workout_log_sets'] = _sets([20]);
    await restore();
    final mine = {
      ...row(),
      'sets': [
        {'weight_kg': 70.0, 'reps': 20, 'logged_at_ms': 1},
      ],
    };
    await box.put(key, mine);
    await restore();
    expect(row(), mine);
  });

  test('under an old key: moved to its own key, unchanged', () async {
    final box = HiveService.instance.workoutBox;
    cloud(sets: []);
    await restore();
    final whole = Map<String, dynamic>.from(row());
    await box.delete(key);
    await box.put('exlog_${_day}_999999', whole);
    await ExlogKeyMigrator.runIfNeeded();
    expect(box.containsKey('exlog_${_day}_999999'), isFalse);
    expect(row(), whole);
  });

  test('beside another row of the same lift: both are left as they are',
      () async {
    final box = HiveService.instance.workoutBox;
    cloud(sets: []);
    await restore();
    // The other row is the older one, so it comes first in its group.
    final whole = {...row(), 'updated_at_ms': 5};
    await box.put(key, whole);
    final other = {
      ...whole,
      'updated_at_ms': 1,
      'sets': [
        {'weight_kg': 60.0, 'reps': 5},
      ],
      'set_number': 1,
      'reps_completed': 5,
    };
    await box.put('exlog_${_day}_999999', other);
    await ExlogKeyMigrator.runIfNeeded();
    expect(row(), whole);
    expect(row('exlog_${_day}_999999'), other);
  });

  test('switched off: one set made out of the totals, as before', () async {
    await HiveService.instance.configBox.put('disable_exlog_keep_sets', true);
    cloud(sets: []);
    await restore();
    await ExlogKeyMigrator.runIfNeeded();
    expect(reps(), [20]);
    h.server.clear();
    await push();
    expect(counts(), [1], reason: 'the loss of 2026-12-12');
    cloud();
    await restore();
    expect(reps(), [20], reason: 'and it stays');
  });

  test('a restored row without its sets, and what is none', () {
    final r = {'workout_log_id': _cloudId, 'set_number': 3};
    expect(isRestoredWithoutItsSets(r), isTrue);
    expect(isRestoredWithoutItsSets({...r, 'sets': []}), isTrue);
    for (final no in [
      {...r, 'set_number': 1},
      {...r, 'workout_log_id': 'wlog_$_day'},
      {...r, 'workout_log_id': ''},
      {...r, 'workout_log_id': 'x$_cloudId'},
      {...r, 'workout_log_id': '${_cloudId}0'},
      {'set_number': 3},
      {...r, 'sets': [{}]},
      {...r, 'sets_detail': [{}]},
    ]) {
      expect(isRestoredWithoutItsSets(no), isFalse, reason: '$no');
    }
  });

  test('a timed lift: the made-up set held no seconds, a real one does', () {
    final cloudRow = {
      'workout_log_id': _cloudId,
      'set_number': 2,
      'reps': 0,
      'weight_kg': null,
    };
    Map local(Map set) => {
          'workout_log_id': _cloudId,
          'set_number': 1,
          'reps_completed': 0,
          'weight_kg': 0.0,
          'sets': [
            {'weight_kg': 0.0, 'reps': 0, ...set},
          ],
        };
    bool back(Map set) => cloudHasItsSets(
        local: local(set), cloud: cloudRow, restoredSets: const [{}, {}]);
    expect(back(const {}), isTrue);
    expect(back(const {'duration_sec': 40}), isFalse);
    expect(back(const {'duration_seconds': 40}), isFalse);
    expect(back(const {'distance_km': 1.2}), isFalse);
  });
}
