// First month 2a-1 (plan docs/plans/2026-12-29-first-month-2a1-day-cards.md):
// what Home shows for the coming workout days reaches the server, for the right
// account, and only when it changed. Drives the real recorder over real Hive
// against the stub PostgREST server.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/day_card_recorder.dart';
import 'package:icanbefitter/core/services/deleted_account_watch.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/finisher_safety.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_estimate.dart';
import 'package:icanbefitter/shared/services/pro_phase_advance.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/dart_source_scan.dart';
import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import '../sync/sync_domain_skip_harness.dart';

const _otherUserId = '6a1b24c3-eeee-ffff-0000-111111111111';
const _fixture = 'supabase/functions/_shared/testdata/day_cards_fixture.json';

String _session(String uid) {
  final expiry = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
  String part(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return jsonEncode({
    'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'exp': expiry, 'sub': uid})}.sig',
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': expiry,
    'refresh_token': 'refresh-1',
    'user': {
      'id': uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'created_at': '2026-01-01T00:00:00Z',
    },
  });
}

Map<String, dynamic> _lift(String name) => {
      'exercise_id': 'none-$name',
      'exercise_name': name,
      'logging_type': 'weight_reps',
      'sets': 3,
      'reps': '8-10',
      'rest_seconds': 90,
    };

Map<String, dynamic> _move(String name, int seconds) => {
      'exercise_name': name,
      'logging_type': 'timed',
      'sets': 1,
      'reps': '${seconds}s',
      'rest_seconds': 0,
    };

Map<String, dynamic> _day(String date, String name,
        {String type = 'workout', String status = 'planned', List<String> lifts = const ['Bench Press', 'Row']}) =>
    {
      'date': date,
      'type': type,
      'status': status,
      'workout_name': name,
      'exercises': [for (final l in lifts) _lift(l)],
      // Running in place is hidden for a knee, the walk stays.
      'warmup': [_move('Jumping Jacks', 300), _move('High Knees', 300), _move('Arm Circles', 60)],
    };

void main() {
  final h = SyncHarness();
  late SupabaseClient client;
  final recorder = DayCardRecorder.instance;
  late FutureOr<StubRpcReply> Function(StubRequest) reply;

  Future<void> signIn(String uid) => client.auth.setInitialSession(_session(uid));
  Future<void> put(Map<String, dynamic> row) =>
      HiveService.instance.workoutBox.put('schedule_${row['date']}', row);
  Future<void> profile(List<String> injuries) =>
      HiveService.instance.userBox.put('profile', <String, dynamic>{'injuries': injuries});
  List<StubRequest> requests() =>
      [for (final r in h.server.requests) if (r.rpcName == 'record_day_cards') r];
  List<Map<String, dynamic>> sent() => [
        for (final r in requests())
          Map<String, dynamic>.from((r.body! as Map)['p_days'] as Map),
      ];

  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..rpcResponders.clear();
    reply = (_) => StubRpcReply(200, true);
    h.server.rpcResponders['record_day_cards'] = (r) => reply(r);
    client = h.server.client();
    SupabaseService.clientOverrideForTest = client;
    SupabaseService.instance.markInitializedForTest();
    HiveUserSession.debugCurrentUidResolverForTests = () => client.auth.currentSession?.user.id;
    debugAuthUidResolverForTests = () => client.auth.currentSession?.user.id;
    recorder.debugReset();
    await signIn(kTestUserId);
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    setTestClockTo(DateTime.utc(2031, 3, 10, 10)); // Monday, 15:30 IST
    await profile(const []);
    await put(_day('2031-03-10', 'Push'));
    await put(_day('2031-03-12', 'Pull', lifts: const ['Deadlift']));
  });

  tearDown(() async {
    resetTestClock();
    AuthNotifier.signOutInProgress = false;
    recorder.debugReset();
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    SupabaseService.instance.resetForTest();
    await h.tearDown();
  });

  test('name, minutes and first exercise of each day to do', () async {
    await recorder.refresh();
    final days = sent().single;
    expect(days.keys, ['2031-03-10', '2031-03-12']);
    expect(days['2031-03-10'], {'w': 'Push', 'm': isPositive, 'x': 'Bench Press'});
    expect((days['2031-03-12'] as Map)['x'], 'Deadlift');
    expect((requests().single.body! as Map).keys, ['p_days'], reason: 'no user id');
  });

  test('the minutes are Home\'s, with what an injury hides', () async {
    int home(List<String> injuries) => homeShownMinutes(
        WorkoutScheduleReadService.instance.getScheduleForDate(DateTime(2031, 3, 10)),
        FinisherShowContext({...injuries}));
    expect(home(['knee']), isNot(home([])), reason: 'the fixture day must tell them apart');
    await recorder.refresh();
    await profile(['knee']);
    await recorder.refresh();
    expect([for (final d in sent()) (d['2031-03-10'] as Map)['m']], [home([]), home(['knee'])]);
  });

  test('only days Home draws as a workout to do, 14 of them', () async {
    await put(_day('2031-03-09', 'Yesterday'));
    await put(_day('2031-03-11', 'Rest', type: 'rest', status: 'rest'));
    await put(_day('2031-03-13', 'Done', status: 'completed')..['completed_at'] = '2031-03-13T08:00:00');
    await put(_day('2031-03-18', 'Early', status: 'completed')..['completed_at'] = '2031-03-10T08:00:00');
    await put(_day('2031-03-14', 'Moved', status: 'moved'));
    await put(_day('2031-03-15', 'Skipped', status: 'skipped'));
    await put(_day('2031-03-16', 'Mine', type: 'custom_template'));
    await put(_day('2031-03-23', 'Last'));
    await put(_day('2031-03-24', 'Too far'));
    await put(_day('2031-03-17', '  '));
    await put(_day('2031-03-19', 'Sick')..['reason'] = 'sick');
    await recorder.refresh();
    expect({for (final e in sent().single.entries) e.key: (e.value as Map)['w']}, {
      '2031-03-10': 'Push',
      '2031-03-12': 'Pull',
      '2031-03-16': 'Mine',
      // Done before its day: Home draws it as still to do.
      '2031-03-18': 'Early',
      '2031-03-23': 'Last',
    });
  });

  test('nothing to do is sent too, so old days go', () async {
    await recorder.refresh();
    await HiveService.instance.workoutBox.deleteAll(['schedule_2031-03-10', 'schedule_2031-03-12']);
    await recorder.refresh();
    expect(sent().last, isEmpty);
    expect(sent(), hasLength(2));
  });

  test('long names are cut whole and still fit the table', () async {
    for (var i = 10; i < 24; i++) {
      await put(_day('2031-03-$i', 'प' * 79 + '💪💪', lifts: ['a${'💪' * 60}']));
    }
    await recorder.refresh();
    final days = sent().single;
    expect(days, hasLength(14));
    expect((days['2031-03-10'] as Map)['w'], 'प' * 79);
    expect((days['2031-03-10'] as Map)['x'], 'a${'💪' * 39}');
    // jsonb prints a space after each : and ,
    final asText = const JsonEncoder().convert(days).replaceAll('":', '": ').replaceAll(',"', ', "');
    expect(utf8.encode(asText).length, lessThanOrEqualTo(8192));
  });

  test('control characters are blanks, so they cannot fill the table', () async {
    await put(_day('2031-03-10', 'Pu\u0001sh', lifts: ['\n\t', 'Row']));
    await recorder.refresh();
    expect((sent().single['2031-03-10'] as Map)['w'], 'Pu sh');
    expect((sent().single['2031-03-10'] as Map).containsKey('x'), isFalse);
  });

  test('a new account: onboarding made the plan, no restore ever settles', () async {
    SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
    await recorder.refresh();
    expect(requests(), isEmpty);
    recorder.planMadeHere();
    await recorder.refresh();
    expect(sent().single.keys, ['2031-03-10', '2031-03-12']);

    // The next account on this phone is not covered by it.
    await signIn(_otherUserId);
    await recorder.refresh();
    expect(requests(), hasLength(1), reason: 'the boxes are still the first account\'s');
    await HiveUserSession.openForUser(_otherUserId);
    await profile(const []);
    await put(_day('2031-03-10', 'Legs'));
    await recorder.refresh();
    expect(requests(), hasLength(1));
  });

  test('a call that finds nobody signed in does not block the next one', () async {
    await client.auth.signOut(scope: SignOutScope.local);
    await recorder.refresh();
    await signIn(kTestUserId);
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    await recorder.refresh();
    expect(sent(), hasLength(1));
  });

  test('signed in again: sent again, another phone may have sent meanwhile', () async {
    await recorder.refresh();
    await HiveUserSession.closeAll();
    await HiveUserSession.openForUser(kTestUserId);
    SyncService.instance.debugSetRestoreSettledUserIdForTest(kTestUserId);
    await recorder.refresh();
    expect(sent(), hasLength(2));
    expect(sent().last, sent().first);
  });

  test('a day without exercises or with a broken list still has its name', () async {
    await put({..._day('2031-03-10', 'Push'), 'exercises': ['junk', {'name': 'Dips'}]});
    await put(_day('2031-03-12', 'Pull', lifts: const []));
    await recorder.refresh();
    expect((sent().single['2031-03-10'] as Map)['x'], 'Dips');
    expect((sent().single['2031-03-12'] as Map).containsKey('x'), isFalse);
  });

  test('sent once while nothing changes, again after a swap and on a new day', () async {
    await recorder.refresh();
    await recorder.refresh();
    expect(sent(), hasLength(1));
    await put(_day('2031-03-10', 'Push', lifts: const ['Incline Press', 'Row']));
    await recorder.refresh();
    expect((sent().last['2031-03-10'] as Map)['x'], 'Incline Press');
    setTestClockTo(DateTime.utc(2031, 3, 10, 19)); // 00:30 IST, Tuesday
    await recorder.refresh();
    expect(sent().last.keys, ['2031-03-12']);
    expect(sent(), hasLength(3));
  });

  test('a call during a run goes round again', () async {
    final gate = Completer<void>();
    reply = (_) async {
      await gate.future;
      return StubRpcReply(200, true);
    };
    final first = recorder.refresh();
    while (requests().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await put(_day('2031-03-10', 'Legs'));
    final second = recorder.refresh();
    expect(requests(), hasLength(1), reason: 'one at a time');
    gate.complete();
    await Future.wait([first, second]);
    expect([for (final d in sent()) (d['2031-03-10'] as Map)['w']], ['Push', 'Legs']);
  });

  group('nothing is sent', () {
    Future<void> expectSilent() async {
      await recorder.refresh();
      expect(requests(), isEmpty);
    }

    test('on web', () async {
      recorder.debugIsWeb = true;
      await expectSilent();
    });
    test('with the switch off', () async {
      await HiveService.instance.configBox.put('disable_day_cards', true);
      await expectSilent();
    });
    test('signed out', () async {
      await client.auth.signOut(scope: SignOutScope.local);
      await expectSilent();
    });
    test('while a sign-out runs', () async {
      AuthNotifier.signOutInProgress = true;
      await expectSilent();
    });
    test('before this run\'s restore came back', () async {
      SyncService.instance.debugSetRestoreSettledUserIdForTest(null);
      await expectSilent();
    });
    test('while a phase is being built', () async {
      debugSetPhaseBuildRunning(kTestUserId, true);
      addTearDown(() => debugSetPhaseBuildRunning(kTestUserId, false));
      await expectSilent();
    });
    test('without a readable profile', () async {
      await HiveService.instance.userBox.delete('profile');
      await expectSilent();
    });
    test('when the open boxes are another account\'s', () async {
      await signIn(_otherUserId);
      SyncService.instance.debugSetRestoreSettledUserIdForTest(_otherUserId);
      await expectSilent();
    });
    test('when the account changes while the token is fetched', () async {
      final run = recorder.refresh();
      await signIn(_otherUserId);
      await run;
      expect(requests(), isEmpty);
    });
    test('when a sign-out starts while the token is fetched', () async {
      final run = recorder.refresh();
      AuthNotifier.signOutInProgress = true;
      await run;
      expect(requests(), isEmpty);
    });
  });

  test('a failure waits a minute, then the same days go again', () async {
    reply = (_) => StubRpcReply(500, {'code': 'XX000', 'message': 'stub'});
    await recorder.refresh();
    await recorder.refresh();
    expect(requests(), hasLength(1));
    reply = (_) => StubRpcReply(200, true);
    setTestClockTo(DateTime.utc(2031, 3, 10, 10, 1, 1));
    await recorder.refresh();
    await recorder.refresh();
    expect(requests(), hasLength(2));
  });

  test('a reply that is not yes does not count', () async {
    reply = (_) => StubRpcReply(200, false);
    await recorder.refresh();
    setTestClockTo(DateTime.utc(2031, 3, 10, 10, 1, 1));
    await recorder.refresh();
    expect(requests(), hasLength(2));
  });

  test('a server without the function is not asked again', () async {
    reply = (_) => StubRpcReply(404, {'code': 'PGRST202', 'message': 'stub'});
    await recorder.refresh();
    setTestClockTo(DateTime.utc(2031, 3, 10, 11));
    await recorder.refresh();
    expect(requests(), hasLength(1));
  });

  test('the request carries this account\'s own token', () async {
    await recorder.refresh();
    expect(stripDartComments(File('lib/core/services/day_card_recorder.dart').readAsStringSync()),
        contains(".setHeader('Authorization', bearer)"));
    expect(stripDartComments(File('lib/core/services/day_card_recorder.dart').readAsStringSync()),
        contains('DeletedAccountWatch.ownDeletionRunning'));
    expect(DeletedAccountWatch.ownDeletionRunning, isFalse);
  });

  test('the shared fixture: what the message will read (2a-2)', () {
    final f = jsonDecode(File(_fixture).readAsStringSync()) as Map<String, dynamic>;
    final rows = Map<String, dynamic>.from(f['rows'] as Map);
    final days = dayCardsOf(
        (d) => rows[istDateStr(d)] == null ? null : Map<String, dynamic>.from(rows[istDateStr(d)] as Map),
        DateTime(2031, 3, 10),
        const FinisherShowContext({}));
    expect(days, f['days']);
  });

  test('presence: resume, leaving the screen and the end of the restore call it', () {
    final app = stripDartComments(File('lib/app.dart').readAsStringSync());
    expect(app, matches(RegExp(r'OpenDayRecorder\.instance\.seen\(\)\);\s*_refreshDayCards\(\);\s*\}, onHide: _refreshDayCards\);')));
    expect(app, contains('restoreCompletedTick.addListener(_refreshDayCards)'));
    expect(app, contains('restoreCompletedTick.removeListener(_refreshDayCards)'));
    final onboarding = stripDartComments(
        File('lib/features/onboarding/providers/onboarding_provider.dart').readAsStringSync());
    expect(onboarding, matches(RegExp(r'DayCardRecorder\.instance\.planMadeHere\(\);\s*'
        r'void sendDays\(\) => unawaited\(DayCardRecorder\.instance\.refresh\(\)\);\s*'
        r'unawaited\(cloudCatchUp\.then\(\(_\) => sendDays\(\),\s*onError:')));
    expect(app, matches(RegExp(r'void _refreshDayCards\(\) \{\s*unawaited\(DayCardRecorder\.instance\.refresh\(\)\);\s*unawaited\(_bringSickDays\(\)\);\s*\}')));
  });
}
