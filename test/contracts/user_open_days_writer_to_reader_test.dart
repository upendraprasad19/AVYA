// 7d1a04: a normal open of AVYA recorded nothing, so `users.last_active_at`
// went stale and nobody could count who came back. Drives the real recorder
// against the stub PostgREST server with a signed-in stub session.
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/deleted_account_watch.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/open_day_recorder.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/dart_source_scan.dart';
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

void main() {
  final h = SyncHarness();
  late SupabaseClient client;
  final recorder = OpenDayRecorder.instance;
  late FutureOr<StubRpcReply> Function(StubRequest) reply;

  Future<void> signIn(String uid) => client.auth.setInitialSession(_session(uid));
  void lifecycle(AppLifecycleState s) =>
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(s);
  // 10:00 UTC = 15:30 IST on 10 March.
  var clock = DateTime.utc(2031, 3, 10, 10);
  void at(DateTime t) {
    clock = t;
    setTestClockTo(t);
  }

  setUp(() async {
    await h.setUp();
    h.server
      ..clear()
      ..rpcResponders.clear();
    reply = (_) => StubRpcReply(200, true);
    h.server.rpcResponders['record_open_day'] = (r) => reply(r);
    client = h.server.client();
    SupabaseService.clientOverrideForTest = client;
    SupabaseService.instance.markInitializedForTest();
    HiveUserSession.debugCurrentUidResolverForTests = () => client.auth.currentSession?.user.id;
    debugAuthUidResolverForTests = () => client.auth.currentSession?.user.id;
    recorder.debugReset();
    await signIn(kTestUserId);
    lifecycle(AppLifecycleState.resumed);
    at(DateTime.utc(2031, 3, 10, 10));
  });

  tearDown(() async {
    resetTestClock();
    AuthNotifier.signOutInProgress = false;
    recorder.debugReset();
    SupabaseService.instance.resetForTest();
    await h.tearDown();
  });

  List<Map<String, dynamic>> calls() => [
        for (final r in h.server.requests)
          if (r.rpcName == 'record_open_day') Map<String, dynamic>.from(r.body! as Map),
      ];
  List<String> days() => [for (final c in calls()) c['p_opened_on'] as String];
  Map? record([String uid = kTestUserId]) =>
      HiveService.instance.syncBox.get('$kOpenDaysKeyPrefix$uid') as Map?;
  StubRpcReply refused(String code, [int status = 400]) =>
      StubRpcReply(status, {'code': code, 'message': 'stub'});

  /// Two days waiting (10th and 11th), the clock past the retry gap.
  Future<void> twoPending() async {
    reply = (_) => refused('XX000', 500);
    await recorder.seen();
    at(DateTime.utc(2031, 3, 11, 10));
    await recorder.seen();
    expect((record()!['pending'] as Map).keys, ['2031-03-10', '2031-03-11']);
    h.server.clear();
    at(clock.add(const Duration(seconds: 61)));
  }

  test('five opens in one day record it once, with platform and version', () async {
    for (var i = 0; i < 5; i++) {
      await recorder.seen();
    }
    expect(days(), ['2031-03-10']);
    final c = calls().single;
    expect(c['p_opened_at'], '2031-03-10T10:00:00.000Z');
    expect(c['p_platform'], 'android');
    expect(c['p_app_version'], isNotEmpty);
    expect(c.keys, hasLength(4), reason: 'nothing else is sent, no user id');
    expect(record()!['sent'], '2031-03-10');
    expect(record()!['pending'], isEmpty);
  });

  test('00:10 IST is the new day: a resume after it records it', () async {
    at(DateTime.utc(2031, 3, 10, 18, 20)); // 23:50 IST, the 10th
    await recorder.seen();
    at(DateTime.utc(2031, 3, 10, 18, 40)); // 00:10 IST, the 11th
    await recorder.seen();
    expect(days(), ['2031-03-10', '2031-03-11']);
  });

  test('offline: the day is sent later under its own date, oldest first', () async {
    reply = (_) => refused('XX000', 500);
    await recorder.seen();
    expect(record()!['sent'], isNull);
    reply = (_) => StubRpcReply(200, true);
    h.server.clear();
    at(DateTime.utc(2031, 3, 12, 5));
    await recorder.seen();
    expect(days(), ['2031-03-10', '2031-03-12']);
    expect(calls().first['p_opened_at'], '2031-03-10T10:00:00.000Z');
    expect(record()!['pending'], isEmpty);
  });

  test('a reply that is not yes keeps the day', () async {
    reply = (_) => StubRpcReply(200, false);
    await recorder.seen();
    expect(record()!['sent'], isNull);
    expect((record()!['pending'] as Map).keys, ['2031-03-10']);
  });

  test('a failed send waits a minute before the next one', () async {
    reply = (_) => refused('XX000', 500);
    await recorder.seen();
    await recorder.seen();
    expect(days(), hasLength(1));
    at(clock.add(const Duration(seconds: 61)));
    await recorder.seen();
    expect(days(), hasLength(2));
  });

  test('a server error with two days waiting: one request, not one per day', () async {
    await twoPending();
    await recorder.seen();
    expect(days(), ['2031-03-10']);
  });

  test('no answer: the run ends, both days wait, the next account is not held back', () async {
    await twoPending();
    recorder.debugSendTimeout = const Duration(milliseconds: 200);
    final gate = Completer<void>();
    addTearDown(gate.complete);
    reply = (_) async {
      await gate.future;
      return StubRpcReply(200, true);
    };
    await recorder.seen().timeout(const Duration(seconds: 10));
    await recorder.seen().timeout(const Duration(seconds: 10));
    expect(days(), ['2031-03-10'], reason: 'one request, then the retry gap');
    expect((record()!['pending'] as Map).keys, ['2031-03-10', '2031-03-11']);
    reply = (_) => StubRpcReply(200, true);
    h.server.clear();
    await signIn(_otherUserId);
    await recorder.seen();
    expect(days(), ['2031-03-11'], reason: "one account's failure is its own");
  });

  test('a switch with two days waiting: the second is never sent under the new account', () async {
    await twoPending();
    final gate = Completer<void>();
    var first = true;
    reply = (_) async {
      if (first) {
        first = false;
        await gate.future;
      }
      return StubRpcReply(200, true);
    };
    final run = recorder.seen();
    while (calls().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await signIn(_otherUserId);
    final again = recorder.seen();
    gate.complete();
    await Future.wait([run, again]);
    final sent = [
      for (final r in h.server.requests)
        if (r.rpcName == 'record_open_day')
          '${(jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(r.headers['authorization']!.split('.')[1])))) as Map)['sub']} ${(r.body! as Map)['p_opened_on']}',
    ];
    expect(sent, ['$kTestUserId 2031-03-10', '$_otherUserId 2031-03-11']);
  });

  test('a refused date is tried again an hour later', () async {
    reply = (_) => refused('22023');
    await recorder.seen();
    reply = (_) => StubRpcReply(200, true);
    at(clock.add(const Duration(minutes: 59)));
    await recorder.seen();
    expect(days(), hasLength(1));
    at(clock.add(const Duration(minutes: 2)));
    await recorder.seen();
    expect(days(), ['2031-03-10', '2031-03-10']);
    expect(record()!['sent'], '2031-03-10');
  });

  test('while this phone deletes its account: nothing is sent or written', () async {
    DeletedAccountWatch.ownDeletionStarted();
    addTearDown(() => DeletedAccountWatch.ownDeletionEnded(accountGone: true));
    await recorder.seen();
    expect(calls(), isEmpty);
    expect(record(), isNull);
    DeletedAccountWatch.ownDeletionEnded(accountGone: false);
    await recorder.seen();
    expect(days(), ['2031-03-10']);
  });

  test('a refused date is dropped and not sent again', () async {
    reply = (_) => refused('22023');
    await recorder.seen();
    await recorder.seen();
    expect(days(), hasLength(1));
    expect(record()!['pending'], isEmpty);
    expect(record()!['sent'], isNull);
  });

  test('a server without the function: one request, then quiet', () async {
    reply = (_) => refused('PGRST202', 404);
    await recorder.seen();
    at(clock.add(const Duration(days: 1)));
    await recorder.seen();
    expect(days(), hasLength(1));
    expect((record()!['pending'] as Map).keys, ['2031-03-10', '2031-03-11']);
  });

  test('a day older than the server takes is dropped without a request', () async {
    reply = (_) => refused('XX000', 500);
    await recorder.seen();
    reply = (_) => StubRpcReply(200, true);
    h.server.clear();
    at(DateTime.utc(2031, 3, 18, 10)); // eight days on
    await recorder.seen();
    expect(days(), ['2031-03-18']);
    expect(record()!['pending'], isEmpty);
  });

  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.detached,
  ]) {
    test('not on screen (${state.name}): nothing', () async {
      lifecycle(state);
      await recorder.seen();
      expect(calls(), isEmpty);
      expect(record(), isNull);
      lifecycle(AppLifecycleState.resumed);
      await recorder.seen();
      expect(days(), ['2031-03-10'], reason: 'the same fixture, on screen');
    });
  }

  test('nobody signed in: nothing', () async {
    SupabaseService.clientOverrideForTest = h.server.client();
    await recorder.seen();
    expect(calls(), isEmpty);
  });

  test('switched off: nothing', () async {
    await HiveService.instance.configBox.put('disable_open_day_record', true);
    await recorder.seen();
    expect(calls(), isEmpty);
    expect(record(), isNull);
  });

  test('during a sign-out: nothing, and a late reply does not bring the record back', () async {
    final gate = Completer<void>();
    reply = (_) async {
      await gate.future;
      return StubRpcReply(200, true);
    };
    final run = recorder.seen();
    while (calls().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    AuthNotifier.signOutInProgress = true;
    await HiveService.instance.syncBox.delete('$kOpenDaysKeyPrefix$kTestUserId');
    gate.complete();
    await run;
    expect(record(), isNull);
    await recorder.seen();
    expect(calls(), hasLength(1));
  });

  test('two accounts on one phone: each gets only its own days', () async {
    reply = (_) => refused('XX000', 500);
    await recorder.seen(); // A's 10th stays pending
    reply = (_) => StubRpcReply(200, true);
    h.server.clear();
    at(DateTime.utc(2031, 3, 11, 10));
    await signIn(_otherUserId);
    await recorder.seen();
    expect(days(), ['2031-03-11']);
    expect((record()!['pending'] as Map).keys, ['2031-03-10']);
    h.server.clear();
    await signIn(kTestUserId);
    await recorder.seen();
    expect(days(), ['2031-03-10', '2031-03-11']);
  });

  test('a switch while a send is out: the old record is left, the new account follows', () async {
    final gate = Completer<void>();
    var first = true;
    reply = (_) async {
      if (first) {
        first = false;
        await gate.future;
      }
      return StubRpcReply(200, true);
    };
    final run = recorder.seen();
    while (calls().isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await signIn(_otherUserId);
    final again = recorder.seen();
    gate.complete();
    await Future.wait([run, again]);
    expect(record()!['sent'], isNull, reason: 'not written under another account');
    expect(record(_otherUserId)!['sent'], '2031-03-10');
    expect(calls(), hasLength(2));
    final tokens = [
      for (final r in h.server.requests)
        if (r.rpcName == 'record_open_day')
          (jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(r.headers['authorization']!.split('.')[1])))) as Map)['sub'],
    ];
    expect(tokens, [kTestUserId, _otherUserId]);
  });

  group('the cold start', () {
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 300));

    test('a listener attached after the saved session records once', () async {
      final sub = attachOpenDayRecorder(client.auth.onAuthStateChange);
      addTearDown(sub.cancel);
      await settle();
      expect(days(), ['2031-03-10']);
    });

    test('a sign-in records; a stream error throws nothing', () async {
      final states = StreamController<AuthState>();
      final sub = attachOpenDayRecorder(states.stream);
      addTearDown(sub.cancel);
      states.addError(const AuthException('offline'));
      await settle();
      expect(calls(), isEmpty);
      states.add(AuthState(AuthChangeEvent.tokenRefreshed, client.auth.currentSession));
      await settle();
      expect(calls(), isEmpty, reason: 'a background refresh is not an open');
      states.add(AuthState(AuthChangeEvent.signedIn, client.auth.currentSession));
      await settle();
      expect(days(), ['2031-03-10']);
    });
  });

  group('the callers (source: presence only)', () {
    String src(String path) => stripDartComments(File(path).readAsStringSync());

    test('nothing but the screen calls the recorder', () {
      final users = [
        for (final f in Directory('lib').listSync(recursive: true))
          if (f is File &&
              f.path.endsWith('.dart') &&
              !f.path.endsWith('open_day_recorder.dart') &&
              RegExp(r'OpenDayRecorder|attachOpenDayRecorder\(').hasMatch(src(f.path)))
            f.path,
      ]..sort();
      expect(users, [
        'lib/app.dart',
        'lib/core/services/supabase_service.dart',
        'lib/features/onboarding/providers/onboarding_provider.dart',
      ], reason: 'no timer, sync, push or background path may record a day');
    });

    test('resume, cold start and onboarding call it', () {
      expect(src('lib/app.dart'),
          matches(RegExp(r'AppLifecycleListener\(onResume: \(\) \{[^}]*OpenDayRecorder\.instance\.seen\(\)')));
      expect(src('lib/core/services/supabase_service.dart'),
          matches(RegExp(r'_attachProgressPhotoFileSweep\(\);\s+_attachOpenDayRecorder\(\);')));
      expect(src('lib/features/onboarding/providers/onboarding_provider.dart'),
          contains('unawaited(OpenDayRecorder.instance.seen());'));
    });

    test('the send is bound to the account, and the web asks the browser', () {
      expect(src('lib/core/services/open_day_recorder.dart'),
          contains(".setHeader('Authorization', bearer)"));
      final web = src('lib/core/services/app_on_screen_web.dart');
      expect(web, contains("visibilityState == 'visible'"));
      expect(web, contains("addEventListener(\n    'visibilitychange'"));
    });
  });
}
