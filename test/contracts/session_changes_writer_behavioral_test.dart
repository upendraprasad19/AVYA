// Behavioral contract: AS1c session changes (OI-717) T3, the writer
// `WorkoutWriteService.recordSessionChanges` with the real box.
// Plan: docs/plans/athlete-state-as1c-session-changes.md (D5, T3).
//
// Run: TZ=Asia/Kolkata flutter test test/contracts/session_changes_writer_behavioral_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_write_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/train/services/session_changes.dart';

import '../helpers/hive_test_setup.dart';

const _date = '2026-12-20';

Map<String, dynamic> _session(String id, String completedAt,
        {Map<String, dynamic> extra = const {}}) =>
    {
      ...buildSession(
        id: id,
        startedAt: '2026-12-20T04:00:00.000Z',
        completedAt: completedAt,
        readiness: null,
        planned: [
          plannedEntry(slot: 0, name: 'Squat', exerciseId: null, setsText: '3'),
        ],
        readinessDrop: null,
        finals: const [],
      ),
      ...extra,
    };

String _at(int minute) =>
    '2026-12-20T05:${minute.toString().padLeft(2, '0')}:00.000Z';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  final events = <String>[];

  setUp(() async {
    dir = await setUpHiveForTests();
    SyncService.pausedForSimulation = true;
    events.clear();
    ErrorTelemetry.debugOnLogEventForTests = (op, {message}) => events.add(op);
  });

  tearDown(() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    SyncService.pausedForSimulation = false;
    await tearDownHiveForTests(dir);
  });

  DateTime day() => utcDateOfIstDateStr(_date)!;
  Object? stored() =>
      HiveService.instance.workoutBox.get(sessionChangesKey(_date));
  List<String> ids() =>
      readSessions(stored()).map((s) => s['id'] as String).toList();

  Future<bool> record(Map<String, dynamic> s, {String? owner = kTestUserId}) async =>
      (await WorkoutWriteService.instance.recordSessionChanges(
              date: day(), session: s, expectedOwner: owner))
          .success;

  test('a new id adds, the same id replaces', () async {
    expect(await record(_session('a', _at(1))), isTrue);
    expect(await record(_session('b', _at(2))), isTrue);
    expect(ids(), ['a', 'b']);
    expect(await record(_session('a', _at(3), extra: {'readiness': 'red'})),
        isTrue);
    expect(ids(), ['b', 'a']);
    expect((stored()! as Map)['sessions'] as List, hasLength(2));
    expect(readSessions(stored()).last['readiness'], 'red');
  });

  test('the 11th session drops the oldest; a late older one is dropped',
      () async {
    for (var i = 0; i < 11; i++) {
      expect(await record(_session('s$i', _at(i))), isTrue);
    }
    expect(ids(), [for (var i = 1; i <= 10; i++) 's$i']);
    expect(await record(_session('old', '2026-12-20T04:59:00.000Z')), isTrue);
    expect(ids(), [for (var i = 1; i <= 10; i++) 's$i']);
  });

  test('stamps in two ISO forms order by instant, then id', () async {
    expect(await record(_session('late', '2026-12-20T05:30:00.001Z')), isTrue);
    expect(await record(_session('early', '2026-12-20T11:00:00.000+05:30')),
        isTrue);
    expect(await record(_session('b', '2026-12-20T05:30:00.000Z')), isTrue);
    expect(ids(), ['b', 'early', 'late']);
  });

  test('a value of a newer version is never rewritten', () async {
    final newer = {
      'type': 'session_changes',
      'v': 2,
      'sessions': [
        {'id': 'x'}
      ],
    };
    await HiveService.instance.workoutBox.put(sessionChangesKey(_date), newer);
    expect(await record(_session('a', _at(1))), isFalse);
    expect(stored(), newer);
    expect(events, contains('session_changes_newer_version'));
  });

  test('the record waits for a markCompleted of the same day (one date lock)',
      () async {
    final order = <String>[];
    final mark = WorkoutWriteService.instance
        .markCompleted(date: day(), workoutName: 'Push', durationSec: 60)
        .then((r) {
      expect(r.success, isTrue, reason: r.errorMessage);
      order.add('mark');
    });
    final rec = record(_session('a', _at(1))).then((ok) {
      expect(ok, isTrue);
      order.add('record');
    });
    await Future.wait([mark, rec]).timeout(const Duration(seconds: 10));
    expect(order, ['mark', 'record']);
  });

  test('an unreadable entry is carried through and not counted', () async {
    const junk = {'id': 'broken'};
    await HiveService.instance.workoutBox.put(sessionChangesKey(_date), {
      'type': 'session_changes',
      'v': 1,
      'sessions': [junk],
    });
    for (var i = 0; i < 10; i++) {
      expect(await record(_session('s$i', _at(i))), isTrue);
    }
    final all = (stored()! as Map)['sessions'] as List;
    expect(all, hasLength(11));
    expect(all.first, junk);
    expect(ids(), hasLength(10));
  });

  test('another owner, or none, is refused and nothing is written', () async {
    expect(await record(_session('a', _at(1)), owner: 'someone-else'), isFalse);
    expect(await record(_session('a', _at(1)), owner: null), isFalse);
    expect(stored(), isNull);
    // After a real switch, the first account's expected owner is refused.
    await HiveUserSession.openForUser('7a1b2c3d-1111-2222-3333-444444444444');
    expect(await record(_session('a', _at(1))), isFalse);
    expect(stored(), isNull);
  });

  test('unknown keys are kept at the top level and in a replaced session',
      () async {
    await HiveService.instance.workoutBox.put(sessionChangesKey(_date), {
      'type': 'session_changes',
      'v': 1,
      'top_x': 1,
      'sessions': [
        _session('a', _at(1), extra: {'sess_x': 2})
      ],
    });
    expect(await record(_session('a', _at(2))), isTrue);
    expect((stored()! as Map)['top_x'], 1);
    expect(readSessions(stored()).single['sess_x'], 2);
  });

  test('an unreadable session is refused; a failed put returns fail and '
      'does not throw', () async {
    expect(await record({'id': 'no-lists', 'completed_at': _at(1)}), isFalse);
    expect(stored(), isNull);
    // Hive cannot write an Object: the put throws inside the writer.
    expect(await record(_session('a', _at(1), extra: {'bad': Object()})),
        isFalse);
    expect(stored(), isNull);
  });

  test('fires the workout push once, after its put (OI-718)', () async {
    // What it sends is proven in test/sync/session_changes_sync_test.dart (T3).
    final src = File('lib/core/services/workout_write_service.dart')
        .readAsStringSync();
    final start = src.indexOf('Future<WriteResult> recordSessionChanges(');
    final end = src.indexOf('debugFailSessionMergeForTests', start);
    expect(start, greaterThan(0));
    final body = src.substring(start, end);
    final put = body.indexOf('await box.put(key, withSession(stored, session))');
    final fire =
        body.indexOf('unawaited(SyncService.instance.syncWorkoutData());');
    expect(put, greaterThan(0));
    expect(fire, greaterThan(put));
    expect('SyncService'.allMatches(body), hasLength(1));
    expect(body.contains('_acquireLock(dateStr)'), isTrue);
  });
}
