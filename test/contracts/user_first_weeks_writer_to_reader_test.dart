// First month 4 (plan docs/plans/2026-12-29-first-month-4-first-week.md): the
// steps of a new account's first week live on the phone and reach
// public.user_first_weeks; the first day of each stands on both sides. The real
// store over real Hive against the stub PostgREST server.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/first_week_store.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/ai_coach/repositories/coach_interaction_repository.dart';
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

const mon = '2031-03-10', tue = '2031-03-11';
void clock(String at) => setTestClockTo(DateTime.parse('$at:00+05:30'));

void main() {
  final h = SyncHarness();
  late SupabaseClient client;
  late Map<String, dynamic> row;
  late FutureOr<StubRpcReply> Function(StubRequest) reply;
  final store = FirstWeekStore.instance;

  Future<void> signIn(String uid) => client.auth.setInitialSession(_session(uid));
  Map<String, dynamic> marksOf(StubRequest r) =>
      Map<String, dynamic>.from((r.body! as Map)['p_marks'] as Map);
  List<Map<String, dynamic>> sent() =>
      [for (final r in h.server.requests) if (r.rpcName == 'record_first_week') marksOf(r)];

  /// As the migration does it: the first day stands, a row only with `started`.
  StubRpcReply server(StubRequest r) {
    final p = marksOf(r);
    if (row.isNotEmpty || p.containsKey('started')) {
      row = {
        for (final k in {...p.keys, ...row.keys}) k: ([?p[k] as String?, ?row[k] as String?]..sort()).first,
      };
    }
    return StubRpcReply(200, row);
  }

  Future<void> profile(String at) => HiveService.instance.userBox
      .put('profile', {'id': 'A', 'onboarding_completed_at': at});

  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..rpcResponders.clear();
    row = {};
    reply = server;
    h.server.rpcResponders['record_first_week'] = (r) => reply(r);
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

  test('sign-up starts it, each step is kept with its first day and sent once', () async {
    store.begin();
    expect(store.marks, {'started': mon}, reason: 'on the phone at once');
    await store.sync();
    clock('${tue}T10:00');
    store.begin();
    expect(store.marks, {'started': mon});
    store.mark([FirstWeekMark.meal, FirstWeekMark.started]);
    expect(store.marks, {'started': mon, 'meal': tue}, reason: 'before the server says it');
    await store.sync();
    expect(row, {'started': mon, 'meal': tue});
    final n = sent().length;
    clock('2031-03-12T10:00');
    store.mark([FirstWeekMark.meal]);
    await store.sync();
    expect(sent(), hasLength(n), reason: 'nothing new, nothing sent');
    expect(store.marks, {'started': mon, 'meal': tue});
  });

  test('an account from before has no first week', () async {
    await profile('2030-12-01T10:00:00Z');
    store.mark([FirstWeekMark.meal]);
    await store.sync();
    expect(store.marks, isEmpty);
    expect(sent(), isEmpty);
  });

  test('a question to the coach is a step', () async {
    store.begin();
    await CoachInteractionRepository.instance.saveUserMessagePending(userMessage: 'Hello', mode: 'quick');
    expect(store.marks, {'started': mon, 'coach': mon});
  });

  test('a new phone asks once for the marks of a new account', () async {
    await profile('2031-03-05T10:00:00Z');
    row = {'started': '2031-03-05', 'time_asked': '2031-03-05'};
    var changes = 0;
    void count() => changes++;
    store.revision.addListener(count);
    await store.sync();
    store.revision.removeListener(count);
    expect(store.marks, row);
    expect(changes, 1, reason: 'Home hears of it');
    await store.sync();
    expect(sent(), [isEmpty]);
  });

  test('a new account that has none is asked about once per opening', () async {
    await profile('2031-03-05T10:00:00Z');
    await store.sync();
    await store.sync();
    expect(sent(), hasLength(1));
    expect(store.marks, isEmpty);
  });

  test('two phones: the first day of each step', () async {
    store.begin();
    await store.sync();
    row = {'started': mon, 'workout': mon};
    clock('${tue}T10:00');
    store.mark([FirstWeekMark.workout, FirstWeekMark.meal]);
    row['meal'] = '2031-03-12';
    await store.sync();
    expect(store.marks, {'started': mon, 'workout': mon, 'meal': tue}, reason: 'also when the later one came first');
    expect(row, store.marks);
  });

  test('a step made during the send is kept and sent', () async {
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
    store.begin();
    final run = store.sync();
    while (sent().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    store.mark([FirstWeekMark.coach]);
    gate.complete();
    await run;
    expect(row, {'started': mon, 'coach': mon});
    expect(store.marks, row);
  });

  test('offline: it goes at a later call, not again within a minute', () async {
    reply = (_) => StubRpcReply(500, {'message': 'down'});
    store.begin();
    await store.sync();
    final tries = sent().length;
    await store.sync();
    expect(sent(), hasLength(tries));
    reply = server;
    clock('${mon}T10:02');
    await store.sync();
    expect(row, {'started': mon});
  });

  test('a server without the function is asked once', () async {
    reply = (_) => StubRpcReply(404, {'code': 'PGRST202', 'message': 'no function'});
    store.begin();
    await store.sync();
    clock('${mon}T11:00');
    await store.sync();
    expect(sent(), hasLength(1));
    expect(store.marks, {'started': mon});
  });

  test('never for another account, and no reply after a sign-out', () async {
    final gate = Completer<void>();
    reply = (r) async {
      await gate.future;
      return StubRpcReply(200, {'started': '2031-01-01'});
    };
    store.begin();
    final run = store.sync();
    while (sent().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    AuthNotifier.signOutInProgress = true;
    gate.complete();
    await run;
    expect(store.marks, {'started': mon});
    await store.sync();
    AuthNotifier.signOutInProgress = false;
    await signIn(_otherUserId);
    await store.sync();
    expect(sent(), hasLength(1), reason: "the boxes are still the first account's");
  });

  test('switched off, or nobody signed in: nothing begins', () async {
    await HiveService.instance.configBox.put(FirstWeekStore.killSwitch, true);
    store.begin();
    expect(store.marks, isEmpty);
    await HiveService.instance.configBox.delete(FirstWeekStore.killSwitch);
    await HiveUserSession.closeAll();
    store.begin();
    store.mark([FirstWeekMark.meal]);
    await HiveUserSession.openForUser(kTestUserId);
    expect(store.marks, isEmpty);
  });

  test('a young account on another phone: the server answers before anybody asks to notify', () async {
    await profile('2031-03-09T10:00:00Z');
    expect(store.takeNotifyAsk(signedUp: true), isFalse);
    row = {'started': mon};
    await store.sync();
    expect(store.takeNotifyAsk(signedUp: true), isFalse, reason: 'in its first week, the time is open');
    store.mark([FirstWeekMark.timeAsked]);
    expect(store.takeNotifyAsk(signedUp: true), isTrue);
    await store.sync();

    store.debugReset();
    row = {};
    await HiveService.instance.workoutBox.delete(FirstWeekStore.key);
    expect(store.takeNotifyAsk(signedUp: true), isFalse);
    final was = store.revision.value;
    await store.sync();
    expect(store.revision.value, was + 1, reason: 'Home hears that there is no first week');
    expect(store.takeNotifyAsk(signedUp: true), isTrue);
  });

  test('one string in the box; what cannot be read is no first week', () async {
    store.begin();
    expect(HiveService.instance.workoutBox.get(FirstWeekStore.key), isA<String>());
    for (final bad in ['{', '[]', 7, '{"marks":{"started":"soon"}}']) {
      await HiveService.instance.workoutBox.put(FirstWeekStore.key, bad);
      expect(store.marks, isEmpty);
    }
  });

  test('the splash screen, or Home after a sign-in, asks to notify once: whom', () async {
    var fresh = true;
    bool asks({bool signedUp = true}) {
      if (fresh) store.debugReset();
      return store.takeNotifyAsk(signedUp: signedUp);
    }

    expect(asks(), isTrue, reason: 'an account from before');
    expect(asks(signedUp: false), isFalse, reason: 'still in the questions');
    store.begin();
    expect(asks(), isFalse, reason: 'Home asks after the time');
    store.mark([FirstWeekMark.timeAsked]);
    expect(asks(), isTrue);
    await HiveService.instance.workoutBox.put(FirstWeekStore.key, '{"marks":{"started":"$mon"}}');
    clock('2031-03-16T23:59');
    expect(asks(), isFalse, reason: 'day seven');
    clock('2031-03-17T00:01');
    expect(asks(), isTrue);
    await HiveUserSession.closeAll();
    expect(asks(), isFalse, reason: 'nobody signed in');
    fresh = false;
    await HiveUserSession.openForUser(kTestUserId);
    expect(asks(), isTrue, reason: 'signed in after the splash screen');
    expect(asks(), isFalse, reason: 'once in a run');
    fresh = true;
    await HiveUserSession.closeAll();
    await HiveService.instance.configBox.put(FirstWeekStore.killSwitch, true);
    expect(asks(), isTrue, reason: 'as before');
    fresh = false;
    expect(asks(), isFalse, reason: 'switched off too: once');
    await HiveService.instance.configBox.delete(FirstWeekStore.killSwitch);
    await HiveUserSession.openForUser(kTestUserId);
  });
}
