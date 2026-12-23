@Timeout(Duration(minutes: 3))
library;

// AS1c session changes sync (OI-718): the cloud copy of the session changes
// store, through the REAL SyncService and WorkoutWriteService against the stub
// server. Plan: docs/plans/athlete-state-as1c-session-changes-sync.md (T2 to T8).
//
// Run: TZ=Asia/Kolkata flutter test test/sync/session_changes_sync_test.dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:icanbefitter/core/services/delayed_push.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync/sync_skip_index.dart';
import 'package:icanbefitter/core/services/sync_domains/workouts_sync_domain.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import 'sync_domain_skip_harness.dart';

const _table = 'user_session_changes';
const _marker = 'cloud_restored_session_changes';
const _switch = 'disable_session_changes_sync';
const _day = '2026-12-20';
const _otherUser = '7a1b2c3d-1111-2222-3333-444444444444';

String _id(int n) =>
    '3f2b8c1e-0a4d-4e6f-9b7a-${n.toRadixString(16).padLeft(12, '0')}';

String _at(int minute, {String day = _day}) =>
    '${day}T05:${minute.toString().padLeft(2, '0')}:00.000Z';

Map<String, dynamic> _session(
  int n, {
  int minute = 1,
  String day = _day,
  Map<String, dynamic> extra = const {},
}) => {
  ...buildSession(
    id: _id(n),
    startedAt: '${day}T04:00:00.000Z',
    completedAt: _at(minute, day: day),
    readiness: 'red',
    planned: [
      plannedEntry(slot: 0, name: 'Squat', exerciseId: 'E1', setsText: '3'),
    ],
    readinessDrop: readinessDropEntry(slot: 0, from: 3, to: 2),
    finals: [
      finalEntry(
        slot: 0,
        name: 'Squat',
        exerciseId: 'E1',
        setsText: '2',
        checked: 2,
        warmups: 0,
        warmupRows: 0,
        sent: 2,
        writeFailed: false,
        chat: kChatNone,
        chatSets: null,
        chatPlanned: null,
      ),
    ],
  ),
  ...extra,
};

Map<String, dynamic> _dayValue(List<Map<String, dynamic>> sessions) {
  Object? v;
  for (final s in sessions) {
    v = withSession(v, s);
  }
  return v! as Map<String, dynamic>;
}

Map<String, dynamic> _cloud(
  Map<String, dynamic> session, {
  String day = _day,
  Map<String, dynamic> over = const {},
}) => {
  'user_id': kTestUserId,
  'id': session['id'],
  'session_date': day,
  'shape_version': 1,
  'payload': session,
  'created_at': '2026-12-20T06:00:00+00:00',
  ...over,
};

/// Every map plain and comparable (Hive hands back `Map<dynamic, dynamic>`).
Object? _plain(Object? v) => jsonDecode(jsonEncode(v));

void main() {
  final h = SyncHarness();
  final events = <String>[];
  final messages = <String>[];

  Box<dynamic> box() => HiveService.instance.workoutBox;
  Object? stored([String day = _day]) => box().get(sessionChangesKey(day));
  List<String> ids([String day = _day]) =>
      readSessions(stored(day)).map((s) => s['id'] as String).toList();
  Iterable<StubRequest> reads() =>
      h.server.requests.where((r) => r.table == _table && r.method == 'GET');
  List<Map<String, dynamic>> sent() => [
    for (final w in h.server.writesTo(_table)) ...w.rows,
  ];
  Future<void> push() => SyncService.instance.pushSessionChangesForSyncDomain();
  Future<void> restore() =>
      SyncService.instance.restoreSessionChangesIfOwed(kTestUserId);
  Map<String, String> index() =>
      SyncSkipIndex.readIndex(box(), SyncSkipDomain.sessionChanges.indexKey);

  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..failWritesTo.clear()
      ..pagedTables.clear()
      ..readReplies.clear()
      ..reshuffleTies = false;
    events.clear();
    messages.clear();
    ErrorTelemetry.debugOnLogEventForTests = (op, {message}) {
      events.add(op);
      if (message != null) messages.add('$op|$message');
    };
  });
  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    SyncService.pausedForSimulation = false;
    expect(h.server.pagedErrors, isEmpty);
    await h.tearDown();
  });

  group('T2 the push', () {
    test('push / skip / edit / retry / kill-switch contract', () async {
      await expectSkipContract(
        h: h,
        domain: SyncSkipDomain.sessionChanges,
        table: _table,
        seed: () => box().put(
          sessionChangesKey(_day),
          _dayValue([_session(1), _session(2)]),
        ),
        runPass: push,
        editOne: (gen) => box().put(
          sessionChangesKey(_day),
          _dayValue([
            _session(1, extra: {'readiness': 'g$gen'}),
            _session(2),
          ]),
        ),
      );
    });

    test(
      'one row per session, on the (user_id, id) conflict, no created_at',
      () async {
        await box().put(
          sessionChangesKey(_day),
          _dayValue([_session(1), _session(2, minute: 2)]),
        );
        await push();
        final writes = h.server.writesTo(_table);
        expect(writes, hasLength(2));
        for (final w in writes) {
          expect(w.query['on_conflict'], 'user_id,id');
          expect(w.query.containsKey('select'), isFalse);
        }
        expect(sent().map((r) => r['id']), [_id(1), _id(2)]);
        expect(sent().first, {
          'user_id': kTestUserId,
          'id': _id(1),
          'session_date': _day,
          'shape_version': 1,
          'payload': _plain(_session(1)),
        });
      },
    );

    test('syncWorkoutDataNow and weeklyFullSync each send a session', () async {
      await box().put(sessionChangesKey(_day), _dayValue([_session(1)]));
      await SyncService.instance.syncWorkoutDataNow();
      expect(sent().map((r) => r['id']), [_id(1)]);

      h.server.clear();
      await box().put(
        sessionChangesKey('2026-12-21'),
        _dayValue([_session(2, day: '2026-12-21')]),
      );
      await SyncService.instance.weeklyFullSync();
      expect(sent().map((r) => (r['id'], r['session_date'])), [
        (_id(2), '2026-12-21'),
      ]);
    });

    test('a version 2 day, a value of another type and a foreign key send '
        'nothing', () async {
      await box().put(sessionChangesKey(_day), {
        ..._dayValue([_session(1)]),
        'v': 2,
      });
      await box().put('session_changes_2026-12-21', 'x');
      await box().put(_marker, 1);
      await push();
      expect(sent(), isEmpty);
    });

    test('a session that cannot be sent is reported once per app run and its '
        'neighbour is sent', () async {
      await box().put(
        sessionChangesKey(_day),
        _dayValue([
          _session(1, extra: {'id': 'NOT-A-UUID-1'}),
          _session(2, extra: {'pad': 'a' * 33000}),
          _session(3),
        ]),
      );
      await push();
      await push();
      expect(sent().map((r) => r['id']), [_id(3)]);
      expect(
        messages.where((m) => m.startsWith('session_changes_not_pushed')),
        unorderedEquals([
          'session_changes_not_pushed|id',
          'session_changes_not_pushed|size',
        ]),
      );
      expect(ids(), hasLength(3), reason: 'the device keeps them');
    });

    test('a write that fails while another account opens ends the pass '
        'quietly (its box is closed)', () async {
      await box().put(sessionChangesKey(_day), _dayValue([_session(1)]));
      await box().put(
        sessionChangesKey('2026-12-21'),
        _dayValue([_session(2, day: '2026-12-21')]),
      );
      h.server.failWritesTo.add(_table);
      final hold = h.server.hold(_table);
      final run = push();
      await hold.arrived;
      await HiveUserSession.openForUser(_otherUser);
      HiveUserSession.debugCurrentUidResolverForTests = () => _otherUser;
      hold.release();
      await expectLater(run, completes);
      expect(h.server.writesTo(_table), hasLength(1));
    });

    test('an account change during a push writes no fingerprint', () async {
      await box().put(
        sessionChangesKey(_day),
        _dayValue([_session(1), _session(2)]),
      );
      final workoutBox = box();
      h.server.beforeWrite[_table] = (_) async {
        HiveUserSession.debugCurrentUidResolverForTests = () => _otherUser;
      };
      addTearDown(() => h.server.beforeWrite.remove(_table));
      await push();
      expect(
        h.server.writesTo(_table),
        hasLength(1),
        reason: 'the pass stops after the row in flight',
      );
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      expect(
        SyncSkipIndex.readIndex(
          workoutBox,
          SyncSkipDomain.sessionChanges.indexKey,
        ),
        isEmpty,
      );
    });
  });

  group('T3 the record fires the push', () {
    // The push waits for the writes to stop (scale 2b): 30 ms here, not 30 s.
    setUp(() => DelayedPush.debugScale = 0.001);
    tearDown(() => DelayedPush.debugScale = 1);

    Future<void> record(int n) async {
      final r = await WorkoutWriteService.instance.recordSessionChanges(
        date: utcDateOfIstDateStr(_day)!,
        session: _session(n),
        expectedOwner: kTestUserId,
      );
      expect(r.success, isTrue, reason: r.errorMessage);
    }

    Future<void> until(bool Function() done) async {
      final sw = Stopwatch()..start();
      while (!done()) {
        if (sw.elapsed > const Duration(seconds: 15)) fail('timed out');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    test('a record is sent without any other write', () async {
      await record(1);
      await until(() => sent().isNotEmpty);
      expect(sent().single['id'], _id(1));
    });

    test(
      'a record made while a pass is running is sent by the trailing pass',
      () async {
        await record(1);
        final hold = h.server.hold(_table);
        await hold.arrived;
        await record(2);
        hold.release();
        await until(() => sent().any((r) => r['id'] == _id(2)));
      },
    );
  });

  group('T4 the round trip', () {
    test('what device A sent comes back equal on device B, which then sends '
        'nothing', () async {
      final a = _dayValue([_session(1), _session(2, minute: 2)]);
      final b = _dayValue([_session(3, day: '2026-12-22')]);
      await box().put(sessionChangesKey(_day), a);
      await box().put(sessionChangesKey('2026-12-22'), b);
      await push();
      final rows = [
        for (final r in sent())
          {...r, 'created_at': '2026-12-22T07:00:00+00:00'},
      ];
      expect(rows, hasLength(3));

      await box().clear();
      h.server
        ..clear()
        ..pagedTables[_table] = rows;
      await restore();
      expect(_plain(stored()), _plain(a));
      expect(_plain(stored('2026-12-22')), _plain(b));
      await push();
      expect(sent(), isEmpty, reason: 'the content is the cloud\'s');
      expect(index().keys.toSet(), {_id(1), _id(2), _id(3)});
    });
  });

  group('T5 the restore is owed until it succeeded once', () {
    test('owed: restores and sets the marker; then no read', () async {
      h.server.pagedTables[_table] = [_cloud(_session(1))];
      await restore();
      expect(ids(), [_id(1)]);
      expect(box().get(_marker), kSessionChangesVersion);
      h.server.clear();
      await restore();
      expect(reads(), isEmpty);
    });

    test('no rows in the cloud still settles it', () async {
      h.server.pagedTables[_table] = [];
      await restore();
      expect(box().get(_marker), 1);
      expect(stored(), isNull);
    });

    test('a lower marker version restores again', () async {
      h.server.pagedTables[_table] = [_cloud(_session(1))];
      await box().put(_marker, 0);
      await restore();
      expect(ids(), [_id(1)]);
      expect(box().get(_marker), 1);
    });

    test('a failed read leaves it owed, is reported, never throws; the next '
        'launch restores', () async {
      h.server.readReplies[_table] = const StubReadReply(401, {
        'message': 'JWT expired',
        'code': 'PGRST303',
      });
      await restore();
      expect(box().containsKey(_marker), isFalse);
      expect(
        h.server.requests
            .where((r) => r.functionName == 'log-client-error')
            .map((r) => (r.body! as Map)['op_type']),
        contains('restore_session_changes'),
      );
      h.server.readReplies.clear();
      h.server.pagedTables[_table] = [_cloud(_session(1))];
      await restore();
      expect(ids(), [_id(1)]);
      expect(box().get(_marker), 1);
    });

    test(
      'a day that cannot be written leaves it owed; the other day lands',
      () async {
        h.server.pagedTables[_table] = [
          _cloud(_session(1)),
          _cloud(_session(2, day: '2026-12-21'), day: '2026-12-21'),
        ];
        WorkoutWriteService.debugFailSessionMergeForTests = {_day};
        addTearDown(
          () => WorkoutWriteService.debugFailSessionMergeForTests = const {},
        );
        await restore();
        expect(stored(), isNull);
        expect(ids('2026-12-21'), [_id(2)]);
        expect(box().containsKey(_marker), isFalse);
        WorkoutWriteService.debugFailSessionMergeForTests = const {};
        await restore();
        expect(ids(), [_id(1)]);
        expect(box().get(_marker), 1);
      },
    );

    test(
      'an account change during the read writes nothing and no marker',
      () async {
        h.server.pagedTables[_table] = [_cloud(_session(1))];
        final workoutBox = box();
        final hold = h.server.hold(_table, method: 'GET');
        final run = restore();
        await hold.arrived;
        HiveUserSession.debugCurrentUidResolverForTests = () => _otherUser;
        hold.release();
        await run;
        HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
        expect(workoutBox.containsKey(_marker), isFalse);
        expect(workoutBox.containsKey(sessionChangesKey(_day)), isFalse);
      },
    );

    test('an account change during an EMPTY read sets no marker', () async {
      h.server.pagedTables[_table] = [];
      final workoutBox = box();
      final hold = h.server.hold(_table, method: 'GET');
      final run = restore();
      await hold.arrived;
      HiveUserSession.debugCurrentUidResolverForTests = () => _otherUser;
      hold.release();
      await run;
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      expect(workoutBox.containsKey(_marker), isFalse);
    });

    test('an account change after the last merge sets no marker', () async {
      h.server.pagedTables[_table] = [_cloud(_session(1))];
      final workoutBox = box();
      final sub = workoutBox
          .watch(key: sessionChangesKey(_day))
          .listen(
            (_) =>
                HiveUserSession.debugCurrentUidResolverForTests = () =>
                    _otherUser,
          );
      addTearDown(sub.cancel);
      await restore();
      HiveUserSession.debugCurrentUidResolverForTests = () => kTestUserId;
      expect(ids(), [_id(1)], reason: 'the merge itself had finished');
      expect(workoutBox.containsKey(_marker), isFalse);
      expect(index(), isEmpty);
    });

    // The live user stays the same in the next three: only the open Hive
    // session tells them apart.
    test('another Hive session open: no read', () async {
      h.server.pagedTables[_table] = [_cloud(_session(1))];
      await HiveUserSession.openForUser(_otherUser);
      await restore();
      expect(reads(), isEmpty);
    });

    test('the Hive session changes during an EMPTY read: no marker in the '
        'new box', () async {
      h.server.pagedTables[_table] = [];
      final hold = h.server.hold(_table, method: 'GET');
      final run = restore();
      await hold.arrived;
      await HiveUserSession.openForUser(_otherUser);
      hold.release();
      await run;
      HiveUserSession.debugCurrentUidResolverForTests = () => _otherUser;
      expect(box().containsKey(_marker), isFalse);
    });

    test('a switch away and back during the read leaves it owed', () async {
      h.server.pagedTables[_table] = [];
      final hold = h.server.hold(_table, method: 'GET');
      final run = restore();
      await hold.arrived;
      await HiveUserSession.openForUser(_otherUser);
      await HiveUserSession.openForUser(kTestUserId);
      hold.release();
      await run;
      expect(box().containsKey(_marker), isFalse);
    });

    test('a marker of a later build is respected', () async {
      await box().put(_marker, kSessionChangesVersion + 1);
      await restore();
      expect(reads(), isEmpty);
    });

    test('a token about to expire is refreshed before the read', () async {
      h.server.pagedTables[_table] = [];
      String part(Object o) =>
          base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
      // Inside ensureFreshToken's five minutes, outside the SDK's own margin.
      final exp =
          DateTime.now()
              .add(const Duration(minutes: 3))
              .millisecondsSinceEpoch ~/
          1000;
      await SupabaseService.instance.client.auth.setInitialSession(
        jsonEncode({
          'access_token':
              '${part({'alg': 'none', 'typ': 'JWT'})}.'
              '${part({'sub': kTestUserId, 'exp': exp})}.sig',
          'token_type': 'bearer',
          'expires_in': 180,
          'refresh_token': 'r',
          'user': {
            'id': kTestUserId,
            'aud': 'authenticated',
            'created_at': '2026-01-01T00:00:00Z',
            'app_metadata': <String, dynamic>{},
            'user_metadata': <String, dynamic>{},
          },
        }),
      );
      await restore();
      final paths = h.server.requests.map((r) => r.path).toList();
      final refresh = paths.indexWhere((p) => p.contains('/auth/v1/token'));
      final read = paths.indexWhere((p) => p.contains(_table));
      expect(refresh, greaterThanOrEqualTo(0), reason: '$paths');
      expect(read, greaterThan(refresh), reason: '$paths');
    });

    test(
      'a day a newer build owns counts as done and is not touched',
      () async {
        final newer = {
          'type': 'session_changes',
          'v': 2,
          'sessions': <Object?>[],
        };
        await box().put(sessionChangesKey(_day), newer);
        h.server.pagedTables[_table] = [_cloud(_session(1))];
        await restore();
        expect(stored(), newer);
        expect(box().get(_marker), 1);
        expect(index(), isEmpty);
      },
    );

    test('the workouts sync domain restores and pushes it', () async {
      h.server.pagedTables[_table] = [_cloud(_session(1))];
      await WorkoutsSyncDomain().restore();
      expect(ids(), [_id(1)]);
      await box().put(
        sessionChangesKey('2026-12-21'),
        _dayValue([_session(2, day: '2026-12-21')]),
      );
      await WorkoutsSyncDomain().push();
      expect(sent().map((r) => r['id']), contains(_id(2)));
    });

    test('nothing is read during a simulation', () async {
      SyncService.pausedForSimulation = true;
      h.server.pagedTables[_table] = [_cloud(_session(1))];
      await restore();
      expect(reads(), isEmpty);
      expect(box().containsKey(_marker), isFalse);
    });
  });

  group('T6 the merge', () {
    test(
      'a record made while the read is out is kept beside the cloud one',
      () async {
        h.server.pagedTables[_table] = [_cloud(_session(1))];
        final hold = h.server.hold(_table, method: 'GET');
        final run = restore();
        await hold.arrived;
        final rec = WorkoutWriteService.instance.recordSessionChanges(
          date: utcDateOfIstDateStr(_day)!,
          session: _session(2, minute: 2),
          expectedOwner: kTestUserId,
        );
        hold.release();
        await Future.wait([run, rec]);
        expect(ids(), [_id(1), _id(2)]);
      },
    );

    test(
      'the merge waits for a save of the same day (one date lock)',
      () async {
        final order = <String>[];
        final mark = WorkoutWriteService.instance
            .markCompleted(
              date: utcDateOfIstDateStr(_day)!,
              workoutName: 'Push',
              durationSec: 60,
            )
            .then((r) {
              expect(r.success, isTrue, reason: r.errorMessage);
              order.add('mark');
            });
        final merge = WorkoutWriteService.instance
            .mergeRestoredSessionChanges(
              istDate: _day,
              sessions: [_session(1)],
              expectedOwner: kTestUserId,
            )
            .then((r) {
              expect(r.merged, isTrue);
              order.add('merge');
            });
        await Future.wait([mark, merge]).timeout(const Duration(seconds: 10));
        expect(order, ['mark', 'merge']);
      },
    );

    test('merges and a record started together all land', () async {
      final merge = WorkoutWriteService.instance.mergeRestoredSessionChanges(
        istDate: _day,
        sessions: [_session(1)],
        expectedOwner: kTestUserId,
      );
      final rec = WorkoutWriteService.instance.recordSessionChanges(
        date: utcDateOfIstDateStr(_day)!,
        session: _session(2, minute: 2),
        expectedOwner: kTestUserId,
      );
      final rec2 = WorkoutWriteService.instance.mergeRestoredSessionChanges(
        istDate: _day,
        sessions: [_session(3, minute: 3)],
        expectedOwner: kTestUserId,
      );
      await Future.wait([merge, rec, rec2]);
      expect(ids(), [_id(1), _id(2), _id(3)]);
    });

    test('nothing to add writes nothing', () async {
      await box().put(sessionChangesKey(_day), _dayValue([_session(1)]));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      var puts = 0;
      final sub = box()
          .watch(key: sessionChangesKey(_day))
          .listen((_) => puts++);
      addTearDown(sub.cancel);
      final r = await WorkoutWriteService.instance.mergeRestoredSessionChanges(
        istDate: _day,
        sessions: [_session(1)],
        expectedOwner: kTestUserId,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(r.merged, isTrue);
      expect(puts, 0);
    });

    test('another owner writes nothing and is not a merge', () async {
      final r = await WorkoutWriteService.instance.mergeRestoredSessionChanges(
        istDate: _day,
        sessions: [_session(1)],
        expectedOwner: _otherUser,
      );
      expect(r.merged, isFalse);
      expect(r.addedIds, isEmpty);
      expect(stored(), isNull);
    });

    test('a held session that differs from the cloud is kept, and the next '
        'pass sends it', () async {
      final mine = _session(1, extra: {'readiness': 'green'});
      await box().put(sessionChangesKey(_day), _dayValue([mine]));
      h.server.pagedTables[_table] = [
        _cloud(_session(1)),
        _cloud(_session(2, minute: 2)),
      ];
      await restore();
      expect(_plain(readSessions(stored()).first), _plain(mine));
      expect(index().keys, [_id(2)]);
      h.server.clear();
      await push();
      expect(sent().map((r) => r['id']), [_id(1)]);
    });

    test('with the hash skip off no fingerprint is recorded', () async {
      await HiveService.instance.configBox.put(
        SyncSkipDomain.sessionChanges.killSwitchKey,
        true,
      );
      h.server.pagedTables[_table] = [_cloud(_session(1))];
      await restore();
      expect(ids(), [_id(1)]);
      expect(index(), isEmpty);
    });

    test('the merge itself fires no push', () async {
      h.server.pagedTables[_table] = [_cloud(_session(1))];
      await restore();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(
        h.server.requests.where((r) => r.isWrite && r.table == _table),
        isEmpty,
      );
    });
  });

  group('T7 bad rows', () {
    test('the good row lands; one event says how many were skipped; the '
        'restore is done', () async {
      h.server.pagedTables[_table] = [
        _cloud(_session(1)),
        _cloud(_session(2), over: {'shape_version': 2}),
        _cloud(_session(3), over: {'payload': 'x'}),
      ];
      await restore();
      expect(ids(), [_id(1)]);
      expect(messages, contains('session_changes_restore_skipped|2'));
      expect(
        events.where((e) => e == 'session_changes_restore_skipped'),
        hasLength(1),
      );
      expect(box().get(_marker), 1);
    });

    test('no event when nothing was skipped', () async {
      h.server.pagedTables[_table] = [_cloud(_session(1))];
      await restore();
      expect(events, isNot(contains('session_changes_restore_skipped')));
    });
  });

  group('T8 the kill switch', () {
    test('on: no write, no read, the record still stored; off again: the '
        'restore is still owed', () async {
      await HiveService.instance.configBox.put(_switch, true);
      h.server.pagedTables[_table] = [_cloud(_session(1))];
      final r = await WorkoutWriteService.instance.recordSessionChanges(
        date: utcDateOfIstDateStr(_day)!,
        session: _session(2, minute: 2),
        expectedOwner: kTestUserId,
      );
      expect(r.success, isTrue);
      await SyncService.instance.syncWorkoutDataNow();
      await SyncService.instance.weeklyFullSync();
      await push();
      await restore();
      await SyncService.instance.restoreSessionChangesForSyncDomain();
      expect(h.server.requests.where((q) => q.table == _table), isEmpty);
      expect(ids(), [_id(2)]);
      expect(box().containsKey(_marker), isFalse);

      await HiveService.instance.configBox.delete(_switch);
      await restore();
      expect(ids(), [_id(1), _id(2)]);
    });
  });
}
