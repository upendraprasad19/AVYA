// First month 5 (plan docs/plans/2026-12-29-first-month-5-sunday-recap.md): the
// aim somebody took in the Sunday recap lives on the phone and reaches
// public.user_weekly_aims; an aim that was taken stands on both sides. The real
// store over real Hive against the stub PostgREST server.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/weekly_aim_store.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/hive_test_setup.dart';
import '../helpers/sync_stub_server.dart';
import '../sync/sync_domain_skip_harness.dart';

const _otherUserId = '6a1b24c3-eeee-ffff-0000-111111111111';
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

const mon = '2031-03-10', next = '2031-03-17';
const protein = WeeklyAim(kind: AimKind.protein, goal: 4);
const push = WeeklyAim(kind: AimKind.workout, goal: 1, day: next, workout: 'Push');
const proteinJson = {'k': 'protein', 'g': 4};
const pushJson = {'k': 'workout', 'g': 1, 'd': next, 'n': 'Push'};
void clock(String at) => setTestClockTo(DateTime.parse('$at:00+05:30'));

void main() {
  final h = SyncHarness();
  late SupabaseClient client;
  late Map<String, dynamic> row;
  late FutureOr<StubRpcReply> Function(StubRequest) reply;
  final store = WeeklyAimStore.instance;

  Future<void> signIn(String uid) => client.auth.setInitialSession(_session(uid));
  Map<String, dynamic> aimsOf(StubRequest r) =>
      Map<String, dynamic>.from((r.body! as Map)['p_aims'] as Map);
  List<Map<String, dynamic>> sent() =>
      [for (final r in h.server.requests) if (r.rpcName == 'record_weekly_aims') aimsOf(r)];

  /// As the migration does it: a stored week stands.
  StubRpcReply server(StubRequest r) {
    row = {...aimsOf(r), ...row};
    return StubRpcReply(200, row);
  }

  Map<String, Object> mine() => {for (final e in store.aims.entries) e.key: e.value.toJson()};
  Future<void> untilSent() async {
    while (sent().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..rpcResponders.clear();
    row = {};
    reply = server;
    h.server.rpcResponders['record_weekly_aims'] = (r) => reply(r);
    client = h.server.client();
    SupabaseService.clientOverrideForTest = client;
    SupabaseService.instance.markInitializedForTest();
    HiveUserSession.debugCurrentUidResolverForTests = () => client.auth.currentSession?.user.id;
    debugAuthUidResolverForTests = () => client.auth.currentSession?.user.id;
    store.debugReset();
    await signIn(kTestUserId);
    clock('${mon}T10:00');
  });

  tearDown(() async {
    resetTestClock();
    AuthNotifier.signOutInProgress = false;
    store.debugReset();
    SupabaseService.instance.resetForTest();
    await h.tearDown();
  });

  test('an aim is on the phone at once, sent once, and stands', () async {
    store.take(mon, protein);
    expect(mine(), {mon: proteinJson}, reason: 'before the server says it');
    await store.sync();
    expect(row, {mon: proteinJson});
    store.take(mon, push);
    expect(mine(), {mon: proteinJson});
    store.take(next, push);
    await store.sync();
    expect(row, {mon: proteinJson, next: pushJson});
    final n = sent().length;
    await store.sync();
    expect(sent(), hasLength(n), reason: 'nothing new, nothing sent');
  });

  test('a new phone asks once per opening, and Home hears of the answer', () async {
    row = {mon: proteinJson};
    var changes = 0;
    void count() => changes++;
    store.revision.addListener(count);
    await store.sync();
    store.revision.removeListener(count);
    expect(mine(), row);
    expect(changes, 1);
    await store.sync();
    expect(sent(), [isEmpty]);
  });

  test('the recap opened again hears of the aim another phone took since', () async {
    await store.sync();
    row = {mon: pushJson};
    await store.sync();
    expect(mine(), isEmpty);
    await store.lookAgain();
    expect(mine(), {mon: pushJson});
    // While another exchange is under way.
    store.debugReset();
    final n = sent().length;
    reply = (r) {
      reply = server;
      unawaited(store.lookAgain());
      return server(r);
    };
    await store.sync();
    expect(sent(), hasLength(n + 2));
    await store.sync();
    expect(sent(), hasLength(n + 2), reason: 'looked once');
  });

  test('a name longer than the server takes is cut, never inside a character', () async {
    store.take(mon, WeeklyAim(kind: AimKind.workout, goal: 1, day: mon, workout: '${'a' * 79}💪💪'));
    expect(store.aims[mon]!.workout, '${'a' * 79}💪');
  });

  test('nothing anywhere: asked once, nothing stored', () async {
    await store.sync();
    await store.sync();
    expect(sent(), hasLength(1));
    expect(HiveService.instance.workoutBox.containsKey(WeeklyAimStore.key), isFalse);
  });

  test('two phones: the aim the server has stands', () async {
    row = {mon: pushJson};
    store.take(mon, protein);
    await store.sync();
    expect(mine(), {mon: pushJson});
  });

  test('an aim taken during the send is kept and sent', () async {
    final gate = Completer<void>();
    var first = true;
    reply = (r) async {
      final out = server(r);
      if (first) {
        first = false;
        await gate.future;
      }
      return out;
    };
    store.take(mon, protein);
    final run = store.sync();
    await untilSent();
    store.take(next, push);
    gate.complete();
    await run;
    expect(row, {mon: proteinJson, next: pushJson});
    expect(mine(), row);
  });

  test('offline: it goes at a later call, not again within a minute', () async {
    reply = (_) => StubRpcReply(500, {'message': 'down'});
    store.take(mon, protein);
    await store.sync();
    final tries = sent().length;
    await store.sync();
    expect(sent(), hasLength(tries));
    expect(mine(), {mon: proteinJson});
    reply = server;
    clock('${mon}T10:02');
    await store.sync();
    expect(row, {mon: proteinJson});
  });

  test('a server without the function is asked once', () async {
    reply = (_) => StubRpcReply(404, {'code': 'PGRST202', 'message': 'no function'});
    store.take(mon, protein);
    await store.sync();
    clock('${mon}T11:00');
    await store.sync();
    expect(sent(), hasLength(1));
    expect(mine(), {mon: proteinJson});
  });

  test('never for another account, and no reply after a sign-out', () async {
    final gate = Completer<void>();
    reply = (r) async {
      await gate.future;
      return StubRpcReply(200, {next: pushJson});
    };
    store.take(mon, protein);
    final run = store.sync();
    await untilSent();
    AuthNotifier.signOutInProgress = true;
    gate.complete();
    await run;
    expect(mine(), {mon: proteinJson});
    AuthNotifier.signOutInProgress = false;
    await signIn(_otherUserId);
    await store.sync();
    expect(sent(), hasLength(1), reason: "the boxes are still the first account's");
  });

  test('nobody signed in: no aim; switched off: nothing is sent', () async {
    await HiveUserSession.closeAll();
    store.take(mon, protein);
    await HiveUserSession.openForUser(kTestUserId);
    expect(mine(), isEmpty);
    await HiveService.instance.configBox.put(WeeklyAimStore.killSwitch, true);
    store.take(mon, protein);
    await store.sync();
    expect(sent(), isEmpty);
    await HiveService.instance.configBox.delete(WeeklyAimStore.killSwitch);
  });

  test('one string in the box; what is no aim is left out', () async {
    store.take(mon, protein);
    expect(HiveService.instance.workoutBox.get(WeeklyAimStore.key), isA<String>());
    for (final bad in ['{', '[]', 7, '{"aims":{"soon":{"k":"protein","g":4}}}']) {
      await HiveService.instance.workoutBox.put(WeeklyAimStore.key, bad);
      expect(mine(), isEmpty);
    }
    for (final bad in [
      null, 4, {'k': 'win', 'g': 1}, {'k': 'protein'}, {'k': 'protein', 'g': 0}, {'k': 'protein', 'g': 8}, {'k': 'protein', 'g': '4'},
    ]) {
      expect(WeeklyAim.of(bad), isNull, reason: '$bad');
    }
    expect(WeeklyAim.of({'k': 'workout', 'g': 1, 'd': 5, 'n': ' '})!.toJson(), {'k': 'workout', 'g': 1});
  });
}
