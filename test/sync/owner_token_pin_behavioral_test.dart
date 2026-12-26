// OI-564 — the owner token pin at the two push sinks that send a user's own
// local data to an endpoint keyed on the TOKEN's user:
//   - `SyncService.pushSnapshotNow` -> `daily-snapshot` (both branches);
//   - `_syncUserPreferences` -> `merge_notification_preferences` RPC
//     (driven through the public `pushUserPreferencesForSyncDomain`).
//
// Run for real over HTTP against a loopback server that records the
// `Authorization` header every request arrived with. The SWAP LEVER is the
// real supabase auth session (`setInitialSession`, or a refresh answer for
// another user); the Hive-side uid (`HiveUserSession`'s test resolver) stays
// the pushing user A throughout, as it does in the app until the swap
// reaches the Hive session.
//
// Tokens are minted unsigned JWTs: gotrue derives `Session.expiresAt` from the
// token's `exp` claim, never from the JSON `expires_at`, so the expiry levers
// (T2, T9) only work with a real `exp`.
//
// Harness note: `SupabaseService.currentUser` is null in a unit test (the
// service is never initialised), so `ensureFreshToken` returns null after ANY
// real refresh. The pin never reads that return value (it decides on
// `currentSession`), so these tests and the app take the same branch.
// `callFunction` DOES read it: after a failed refresh it would see null and
// hard-refresh (and throw), where the app gets the old, still-valid token back.
// T11a/T11b, which need that production answer, set
// `SupabaseService.disableRefreshJoinForTest` (the join and its owner check
// are bypassed, so the refresh path's own answer comes back; no swap happens
// in those tests, so the bypassed owner check would have passed).
//
// Run: flutter test test/sync/owner_token_pin_behavioral_test.dart
@Timeout(Duration(seconds: 120))
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/profile/services/notification_prefs_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/hive_test_setup.dart';

const _userA = kTestUserId;
const _userB = 'bbbbbbbb-2222-4bbb-8bbb-bbbbbbbbbbbb';

String _b64(Map<String, dynamic> m) =>
    base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');

/// An unsigned JWT whose `exp` is [expiresIn] from now (negative = past).
String _jwt(String uid, Duration expiresIn, String tag) {
  final exp =
      DateTime.now().add(expiresIn).millisecondsSinceEpoch ~/ 1000;
  return '${_b64({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${_b64({'sub': uid, 'exp': exp, 'aud': 'authenticated', 'role': 'authenticated', 'tag': tag})}.'
      'sig';
}

Map<String, dynamic> _session(String uid, String token) => <String, dynamic>{
      'access_token': token,
      'token_type': 'bearer',
      'expires_in': 3600,
      'refresh_token': 'refresh-$uid',
      'user': <String, dynamic>{
        'id': uid,
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
      },
    };

class _Req {
  _Req(this.path, this.auth, this.body);
  final String path;
  final String? auth;
  final Object? body;
}

void main() {
  late Directory hiveDir;
  late HttpServer server;
  late SupabaseClient client;
  late List<_Req> requests;
  late List<String> events;
  late List<String> nonFatalReasons;

  // Per-test behaviour of the loopback server.
  late Future<void> Function(_Req r) beforeAnswer;
  late Map<String, dynamic> Function() refreshAnswer;
  late int refreshStatus;
  late List<int> snapshotStatuses;

  final tokenA = _jwt(_userA, const Duration(hours: 1), 'A');
  final tokenB = _jwt(_userB, const Duration(hours: 1), 'B');

  List<_Req> to(String suffix) =>
      requests.where((r) => r.path.endsWith(suffix)).toList();

  Future<void> seatSession(String uid, String token) =>
      client.auth.setInitialSession(jsonEncode(_session(uid, token)));

  setUp(() async {
    hiveDir = await setUpHiveForTests(userId: _userA);
    // AFTER the binding starts: its first `ensureInitialized` installs an
    // HttpOverrides that answers every request 400 without sending it.
    HttpOverrides.global = null;
    HiveUserSession.debugCurrentUidResolverForTests = () => _userA;
    requests = [];
    events = [];
    nonFatalReasons = [];
    beforeAnswer = (_) async {};
    refreshAnswer = () => _session(_userA, tokenA);
    refreshStatus = 200;
    snapshotStatuses = [];
    ErrorTelemetry.debugOnLogEventForTests = (opType, {message}) {
      events.add('$opType:$message');
    };
    ErrorTelemetry.debugOnRecordNonFatalForTests =
        (error, stack, {required reason, extra}) {
      nonFatalReasons.add('$reason:${error.runtimeType}');
    };

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final raw = await utf8.decoder.bind(req).join();
      Object? body;
      try {
        body = raw.isEmpty ? null : jsonDecode(raw);
      } catch (_) {
        body = raw;
      }
      final r = _Req(req.uri.path, req.headers.value('authorization'), body);
      requests.add(r);
      await beforeAnswer(r);
      final res = req.response..headers.contentType = ContentType.json;
      if (r.path.endsWith('/auth/v1/token')) {
        res.statusCode = refreshStatus;
        res.write(refreshStatus == 200
            ? jsonEncode(refreshAnswer())
            : '{"message":"refresh unavailable"}');
      } else if (r.path.endsWith('/functions/v1/daily-snapshot')) {
        final n = to('/functions/v1/daily-snapshot').length;
        final status =
            n <= snapshotStatuses.length ? snapshotStatuses[n - 1] : 200;
        res.statusCode = status;
        res.write(status == 200 ? '{}' : '{"message":"cold start"}');
      } else if (r.path.startsWith('/functions/')) {
        res.statusCode = 200;
        res.write('{}');
      } else if (r.path.startsWith('/rest/v1/rpc/')) {
        res.statusCode = 200;
        res.write('null');
      } else if (req.method == 'POST') {
        res.statusCode = 201;
      } else {
        res.statusCode = 200;
        res.write('[]');
      }
      await res.close();
    });
    client = SupabaseClient('http://127.0.0.1:${server.port}', 'stub-anon-key');
    await seatSession(_userA, tokenA);
    SupabaseService.clientOverrideForTest = client;
    SupabaseService.resetRefreshJoinForTest();
  });

  tearDown(() async {
    SyncService.debugAfterOwnerPinForTests = null;
    ErrorTelemetry.debugOnLogEventForTests = null;
    ErrorTelemetry.debugOnRecordNonFatalForTests = null;
    SupabaseService.disableRefreshJoinForTest = null;
    SupabaseService.clientOverrideForTest = null;
    SupabaseService.resetRefreshJoinForTest();
    HiveUserSession.debugCurrentUidResolverForTests = null;
    try {
      await client.dispose();
    } catch (_) {}
    try {
      await server.close(force: true);
    } catch (_) {}
    try {
      await tearDownHiveForTests(hiveDir);
    } catch (_) {}
  });

  bool stamped() =>
      HiveService.instance.syncBox.get('last_snapshot_sync') != null;

  group('daily-snapshot (pushSnapshotNow)', () {
    test('T1 steady state: one send, under A, stamped, no skip', () async {
      await SyncService.instance.pushSnapshotNow();
      final sent = to('/functions/v1/daily-snapshot');
      expect(sent, hasLength(1));
      expect(sent.single.auth, 'Bearer $tokenA');
      final body = sent.single.body;
      expect(body is Map && body.containsKey('snapshot_json'), isTrue);
      expect(stamped(), isTrue);
      expect(events.where((e) => e.startsWith('owner_token_pin_skip')), isEmpty);
    });

    test('T2 swap inside the token refresh: nothing is sent', () async {
      await seatSession(
          _userA, _jwt(_userA, const Duration(minutes: 2), 'A-near'));
      refreshAnswer = () => _session(_userB, tokenB);
      await SyncService.instance.pushSnapshotNow();
      expect(to('/auth/v1/token'), isNotEmpty,
          reason: 'the lever: the refresh must have run and answered B');
      expect(client.auth.currentSession?.user.id, _userB);
      expect(to('/functions/v1/daily-snapshot'), isEmpty);
      expect(events, ['owner_token_pin_skip:sink=daily-snapshot']);
      expect(stamped(), isFalse);
      expect(nonFatalReasons.where((r) => r.startsWith('push_snapshot')),
          isEmpty,
          reason: 'a skip is not a sync failure');
    });

    test('T3 swap during the cold-start backoff: the re-send is still A',
        () async {
      snapshotStatuses = [503, 200];
      beforeAnswer = (r) async {
        if (r.path.endsWith('/functions/v1/daily-snapshot') &&
            to('/functions/v1/daily-snapshot').length == 1) {
          await seatSession(_userB, tokenB);
        }
      };
      await SyncService.instance.pushSnapshotNow();
      final sent = to('/functions/v1/daily-snapshot');
      expect(sent, hasLength(2), reason: 'the 503 was sent again');
      expect(sent.map((r) => r.auth), everyElement('Bearer $tokenA'));
      expect(client.auth.currentSession?.user.id, _userB);
    });

    test('T4 swap right after the pin: the send carries A', () async {
      SyncService.debugAfterOwnerPinForTests =
          () => seatSession(_userB, tokenB);
      await SyncService.instance.pushSnapshotNow();
      final sent = to('/functions/v1/daily-snapshot');
      expect(sent, hasLength(1));
      expect(sent.single.auth, 'Bearer $tokenA');
    });

    test('T5 no auth session while Hive is open for A: skip, no report',
        () async {
      await client.auth.signOut(scope: SignOutScope.local);
      expect(client.auth.currentSession, isNull);
      requests.clear();
      await SyncService.instance.pushSnapshotNow();
      expect(to('/functions/v1/daily-snapshot'), isEmpty);
      expect(events, ['owner_token_pin_skip:sink=daily-snapshot']);
      expect(nonFatalReasons.where((r) => r.startsWith('push_snapshot')),
          isEmpty);
    });

    test('T7a raw-invoke branch, swap inside the refresh: nothing is sent',
        () async {
      await HiveService.instance.configBox
          .put('disable_pushsnapshot_via_callfunction', true);
      await seatSession(
          _userA, _jwt(_userA, const Duration(minutes: 2), 'A-near'));
      refreshAnswer = () => _session(_userB, tokenB);
      await SyncService.instance.pushSnapshotNow();
      expect(to('/functions/v1/daily-snapshot'), isEmpty);
      expect(events, ['owner_token_pin_skip:sink=daily-snapshot']);
    });

    test('T7b raw-invoke branch, swap after the pin: the send carries A',
        () async {
      await HiveService.instance.configBox
          .put('disable_pushsnapshot_via_callfunction', true);
      SyncService.debugAfterOwnerPinForTests =
          () => seatSession(_userB, tokenB);
      await SyncService.instance.pushSnapshotNow();
      final sent = to('/functions/v1/daily-snapshot');
      expect(sent, hasLength(1));
      expect(sent.single.auth, 'Bearer $tokenA');
    });

    test('T8 kill switch: the old call, so the re-send goes out under B',
        () async {
      await HiveService.instance.configBox.put('disable_owner_token_pin', true);
      snapshotStatuses = [503, 200];
      beforeAnswer = (r) async {
        if (r.path.endsWith('/functions/v1/daily-snapshot') &&
            to('/functions/v1/daily-snapshot').length == 1) {
          await seatSession(_userB, tokenB);
        }
      };
      await SyncService.instance.pushSnapshotNow();
      final sent = to('/functions/v1/daily-snapshot');
      expect(sent, hasLength(2));
      expect(sent.first.auth, 'Bearer $tokenA');
      expect(sent.last.auth, 'Bearer $tokenB',
          reason: 'switch engaged = no pin = the pre-OI-564 behaviour');
    });

    test('T9 token past expiry after a failed refresh: no send, reported',
        () async {
      await seatSession(
          _userA, _jwt(_userA, const Duration(minutes: 2), 'A-near'));
      final expired = _jwt(_userA, const Duration(seconds: -60), 'A-dead');
      refreshAnswer = () => _session(_userA, expired);
      await SyncService.instance.pushSnapshotNow();
      final s = client.auth.currentSession;
      expect(s?.user.id, _userA);
      expect(s?.expiresAt, isNotNull);
      expect(
          DateTime.now().millisecondsSinceEpoch >= s!.expiresAt! * 1000, isTrue,
          reason: 'the lever: the session is A and its token is past exp');
      expect(to('/functions/v1/daily-snapshot'), isEmpty);
      expect(nonFatalReasons, contains('push_snapshot:StateError'));
      expect(events.where((e) => e.startsWith('owner_token_pin_skip')), isEmpty,
          reason: 'an expired token is an auth failure, not an owner skip');
      expect(stamped(), isFalse);
    });

    test(
        'T10 the Hive-side uid follows the swap too: the check compares with '
        'the user the snapshot was compiled for, not the live uid', () async {
      // In the app `_liveUserId` IS the session's user, so a check against it
      // compares the session with itself. Here the resolver follows the auth
      // session (as production does), so only the captured `userId` differs.
      HiveUserSession.debugCurrentUidResolverForTests =
          () => client.auth.currentSession?.user.id;
      await seatSession(
          _userA, _jwt(_userA, const Duration(minutes: 2), 'A-near'));
      refreshAnswer = () => _session(_userB, tokenB);
      await SyncService.instance.pushSnapshotNow();
      expect(client.auth.currentSession?.user.id, _userB);
      expect(to('/functions/v1/daily-snapshot'), isEmpty);
      expect(events, ['owner_token_pin_skip:sink=daily-snapshot']);
    });

    test(
        'T11a a token with 45 s left after a failed refresh is NOT pinned '
        '(it would die during the ~20 s backoff; gotrue aborts inside 30 s)',
        () async {
      await seatSession(
          _userA, _jwt(_userA, const Duration(seconds: 45), 'A-45s'));
      refreshStatus = 503;
      SupabaseService.disableRefreshJoinForTest = true; // header: harness note
      await SyncService.instance.pushSnapshotNow();
      expect(to('/auth/v1/token'), isNotEmpty,
          reason: 'the lever: a refresh was tried and failed');
      expect(client.auth.currentSession?.user.id, _userA,
          reason: 'a 5xx refresh failure keeps the session');
      expect(to('/functions/v1/daily-snapshot'), isEmpty);
      expect(nonFatalReasons, contains('push_snapshot:StateError'));
      expect(events.where((e) => e.startsWith('owner_token_pin_skip')), isEmpty);
    });

    test('T11b a token with 90 s left after a failed refresh IS pinned and sent',
        () async {
      final token90 = _jwt(_userA, const Duration(seconds: 90), 'A-90s');
      await seatSession(_userA, token90);
      refreshStatus = 503;
      SupabaseService.disableRefreshJoinForTest = true; // header: harness note
      await SyncService.instance.pushSnapshotNow();
      expect(to('/auth/v1/token'), isNotEmpty);
      final sent = to('/functions/v1/daily-snapshot');
      expect(sent, hasLength(1),
          reason: 'the minimum life must not refuse a token that lasts the '
              'backoff');
      expect(sent.single.auth, 'Bearer $token90');
    });
  });

  group('merge_notification_preferences (pushUserPreferencesForSyncDomain)',
      () {
    const rpcPath = '/rest/v1/rpc/merge_notification_preferences';

    setUp(() async {
      await HiveService.instance.userBox.put(NotificationPrefsRepository.hiveKey,
          <String, dynamic>{
            'streak_alerts': <String, dynamic>{'enabled': false},
          });
      // A populated preferences map makes the method send its
      // `user_preferences` upsert BEFORE the RPC: the real await window.
      await HiveService.instance.userBox
          .put('preferences', <String, dynamic>{'motivational_style': 'drill'});
    });

    test('P1 steady state: one RPC under A', () async {
      await SyncService.instance.pushUserPreferencesForSyncDomain();
      final sent = to(rpcPath);
      expect(sent, hasLength(1));
      expect(sent.single.auth, 'Bearer $tokenA');
      final body = sent.single.body;
      expect(body is Map && body.containsKey('p_prefs'), isTrue);
      expect(events.where((e) => e.startsWith('owner_token_pin_skip')), isEmpty);
    });

    test('P2 swap while the upsert is in flight: no RPC', () async {
      beforeAnswer = (r) async {
        if (r.path.endsWith('/rest/v1/user_preferences')) {
          await seatSession(_userB, tokenB);
        }
      };
      await SyncService.instance.pushUserPreferencesForSyncDomain();
      expect(to('/rest/v1/user_preferences'), hasLength(1),
          reason: 'the lever: the upsert went out first');
      expect(to(rpcPath), isEmpty);
      expect(
          events, ['owner_token_pin_skip:sink=merge_notification_preferences']);
    });

    test('P3 swap right after the pin: the RPC carries A', () async {
      SyncService.debugAfterOwnerPinForTests =
          () => seatSession(_userB, tokenB);
      await SyncService.instance.pushUserPreferencesForSyncDomain();
      final sent = to(rpcPath);
      expect(sent, hasLength(1));
      expect(sent.single.auth, 'Bearer $tokenA');
    });

    test('P4 kill switch: the old call, so the RPC goes out under B',
        () async {
      await HiveService.instance.configBox.put('disable_owner_token_pin', true);
      beforeAnswer = (r) async {
        if (r.path.endsWith('/rest/v1/user_preferences')) {
          await seatSession(_userB, tokenB);
        }
      };
      await SyncService.instance.pushUserPreferencesForSyncDomain();
      final sent = to(rpcPath);
      expect(sent, hasLength(1));
      expect(sent.single.auth, 'Bearer $tokenB');
    });

    test('P5 token past exp after the refresh: no RPC, reported', () async {
      await seatSession(
          _userA, _jwt(_userA, const Duration(minutes: 2), 'A-near'));
      final expired = _jwt(_userA, const Duration(seconds: -60), 'A-dead');
      refreshAnswer = () => _session(_userA, expired);
      await SyncService.instance.pushUserPreferencesForSyncDomain();
      expect(client.auth.currentSession?.accessToken, expired,
          reason: 'the lever: the refresh answered a dead token for A');
      expect(to('/rest/v1/user_preferences'), hasLength(1),
          reason: 'the upsert carries user_id and is not pinned');
      expect(to(rpcPath), isEmpty);
      expect(nonFatalReasons, contains('upsert_user_preferences:StateError'));
      expect(events.where((e) => e.startsWith('owner_token_pin_skip')), isEmpty);
    });
  });
}
