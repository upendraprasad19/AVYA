@Timeout(Duration(minutes: 3))
library;

// OI-526 gap 2 (data-safety half): the late sign-out teardown gate.
//
// `AuthNotifier.signOut()` abandons its teardown at a 20 s ceiling and the
// teardown keeps running. This file pins the counter it reads
// (`AuthSessionEpoch`), the three pure decisions it asks
// (`isWipeSuperseded`, `isClearSuperseded`, `isAuthOrUnbindSuperseded`) and
// the one place the counter is attached (`SupabaseService._doInitialize`).
//
// (a) the truth table, every timeline row of the plan as a named row;
// (b) the pure attach against a fake stream;
// (c) the attach against a REAL SupabaseClient over a stub HTTP client, so an
//     SDK upgrade that stops emitting `signedIn` (or emits it twice) is caught;
// (d) presence: the attach is wired in `_doInitialize`, in its own try/catch.
//
// Plan: docs/plans/oi208-signout-ceiling.md. Run:
//   flutter test test/contracts/auth_session_epoch_test.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icanbefitter/core/services/auth_session_epoch.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/hive_test_setup.dart';

const _a = '5f0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _b = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';

/// The decision inputs, with the "nothing happened" defaults: a normal
/// sign-out of A, nothing moved since the start.
class _R {
  _R({
    this.epoch0 = 0,
    this.ownerAtStart = _a,
    this.departing = _a,
    this.epochNow = 0,
    this.genNow = 3,
    this.ownerNow = _a,
    this.authNow = _a,
  });
  final int epoch0, epochNow, genNow;
  static const int gen0 = 3;
  final String? ownerAtStart, departing, ownerNow, authNow;

  bool wipe() => isWipeSuperseded(
        epoch0: epoch0,
        gen0: gen0,
        ownerAtStart: ownerAtStart,
        departingUid: departing,
        epochNow: epochNow,
        genNow: genNow,
        ownerNow: ownerNow,
        authUidNow: authNow,
      );
  bool clear() => isClearSuperseded(
        epoch0: epoch0,
        gen0: gen0,
        ownerAtStart: ownerAtStart,
        departingUid: departing,
        epochNow: epochNow,
        genNow: genNow,
        ownerNow: ownerNow,
        authUidNow: authNow,
      );
  bool auth() => isAuthOrUnbindSuperseded(
        epoch0: epoch0,
        ownerAtStart: ownerAtStart,
        departingUid: departing,
        epochNow: epochNow,
        ownerNow: ownerNow,
        authUidNow: authNow,
      );
}

AuthState _event(AuthChangeEvent e) => AuthState(e, null);

void main() {
  tearDown(() {
    AuthSessionEpoch.debugResetForTests();
  });

  group('(a) the three decisions: every timeline row', () {
    // Each row: name, inputs, expected [wipe, clear, authOrUnbind].
    final rows = <String, (_R, List<bool>)>{
      '1 A signs out, nothing else happens': (_R(), [false, false, false]),
      '2 the wipe already ran (owner gone, session still A)':
          (_R(ownerNow: null), [false, false, false]),
      "3 A's first open was in flight at capture (generation moved, no sign-in)":
          (_R(genNow: 4), [false, false, false]),
      '4 B opened with no signedIn seen (owner B)': (
        _R(ownerNow: _b, authNow: _b, genNow: 4),
        [true, true, true]
      ),
      '5 B signed in, open pending (owner A, auth B)': (
        _R(epochNow: 1, authNow: _b),
        // the wipe still targets A; the clear is skipped; auth.signOut and
        // unbind are skipped (the epoch moved)
        [false, true, true]
      ),
      '6 owner null, auth B, B boxes open, generation unmoved': (
        _R(ownerNow: null, epochNow: 1, authNow: _b),
        [false, true, true]
      ),
      '7 B opened after B signed in': (
        _R(epochNow: 1, genNow: 4, ownerNow: _b, authNow: _b),
        [true, true, true]
      ),
      '8 A signed in again, same-owner early return (no generation move)': (
        _R(epochNow: 1, authNow: _a),
        [true, true, true]
      ),
      '9 A signed in again and a new session opened': (
        _R(epochNow: 1, genNow: 4, authNow: _a),
        [true, true, true]
      ),
      '10 A re-signed-in then signs out (a new teardown captured later)':
          (_R(epoch0: 1, epochNow: 1, genNow: 3), [false, false, false]),
      '11 a spurious signedIn (same user, nothing opened): all skipped, accepted':
          (_R(epochNow: 1), [true, true, true]),
      '12 sign-out while signed out (nothing owned, nobody authenticated)': (
        _R(
            ownerAtStart: null,
            departing: null,
            ownerNow: null,
            authNow: null),
        [false, false, false]
      ),
      '13 departing null, owner null at start, B opens later (all skipped)': (
        _R(
            ownerAtStart: null,
            departing: null,
            ownerNow: _b,
            authNow: _b,
            epochNow: 1,
            genNow: 4),
        [true, true, true]
      ),
      '15 departing B, owner A at start and now: A\'s wipe runs': (
        _R(departing: _b, ownerAtStart: _a, ownerNow: _a, authNow: _b),
        [false, false, false]
      ),
      '16 stale owner: owner A, auth gone, nothing moved':
          (_R(authNow: null), [false, false, false]),
      // Round-4 rows.
      'R4a departing B / owner A at start / owner B now: the wipe must run': (
        _R(departing: _b, ownerAtStart: _a, ownerNow: _b, authNow: _b),
        [false, false, false]
      ),
      'R4b departing B / owner A / auth A again: superseded (two identities)':
          (
        _R(
            departing: _b,
            ownerAtStart: _a,
            ownerNow: _a,
            epochNow: 1,
            authNow: _a),
        [true, true, true]
      ),
      'R4c the session is gone at the clear step, epoch unmoved: the clear runs':
          (_R(authNow: null, ownerNow: _a), [false, false, false]),
      'R4f a new sign-in and a new session opened, nobody authenticated now (openedAfterSignIn alone)':
          (
        _R(epochNow: 1, genNow: 4, ownerNow: _a, authNow: null),
        [true, true, true]
      ),
      'R4e nobody owned or authenticated at the start, signed in then out again: only auth/unbind skip':
          (
        _R(
            ownerAtStart: null,
            departing: null,
            ownerNow: null,
            epochNow: 1,
            authNow: null),
        [false, false, true]
      ),
      'R4d departing null and B authenticated now: the clear and auth/unbind are skipped':
          (
        _R(departing: null, ownerAtStart: null, ownerNow: null, authNow: _b),
        [false, true, true]
      ),
      'B1 the client already holds B, the epoch listener has not run (one microtask lag): clear and auth/unbind skip, the wipe of A runs':
          (_R(authNow: _b), [false, true, true]),
      'B2 departing B / owner A / B signs in again, owner unchanged: the two-identity sameUserBack (departing term)':
          (
        _R(
            departing: _b,
            ownerAtStart: _a,
            ownerNow: _a,
            epochNow: 1,
            authNow: _b),
        [true, true, true]
      ),
    };

    rows.forEach((name, row) {
      test(name, () {
        final r = row.$1;
        final want = row.$2;
        expect(r.wipe(), want[0], reason: 'isWipeSuperseded');
        expect(r.clear(), want[1], reason: 'isClearSuperseded');
        expect(r.auth(), want[2], reason: 'isAuthOrUnbindSuperseded');
      });
    });

    test('a bare generation change is NOT enough for any decision', () {
      final r = _R(genNow: 9);
      expect([r.wipe(), r.clear(), r.auth()], [false, false, false]);
    });

    test('the clear is a superset of the wipe decision', () {
      for (final row in rows.values) {
        final r = row.$1;
        if (r.wipe()) expect(r.clear(), isTrue);
      }
    });
  });

  group('TeardownGate fails open and reads live values', () {
    test('a resolver that throws means: nothing is superseded', () {
      AuthSessionEpoch.debugAuthUidResolver = () => throw StateError('boom');
      // capture() must not throw either
      final gate = TeardownGate.capture();
      expect(gate.wipeSuperseded(), isFalse);
      expect(gate.clearSuperseded(), isFalse);
      expect(gate.authOrUnbindSuperseded(), isFalse);
      expect(gate.wipeStillCurrent(), isTrue);
      expect(gate.clearStillCurrent(), isTrue);
    });

    test('the callbacks are the decisions with the polarity inverted', () {
      AuthSessionEpoch.debugAuthUidResolver = () => _a;
      final gate = TeardownGate.capture();
      expect(gate.wipeStillCurrent(), isTrue);
      expect(gate.clearStillCurrent(), isTrue);
      AuthSessionEpoch.debugBump(); // a new sign-in, same user
      expect(gate.wipeSuperseded(), isTrue);
      expect(gate.wipeStillCurrent(), isFalse);
      expect(gate.clearStillCurrent(), isFalse);
    });

    test('the callbacks read LIVE values, not the values at creation', () {
      AuthSessionEpoch.debugAuthUidResolver = () => _a;
      final gate = TeardownGate.capture();
      final cb = gate.clearStillCurrent; // taken BEFORE anything moves
      final proceed = cb;
      expect(proceed(), isTrue);
      AuthSessionEpoch.debugAuthUidResolver = () => _b; // B signs in
      expect(proceed(), isFalse,
          reason: 'a closure over creation-time values would still say true');
    });

    test('capture takes the epoch and the departing uid at the call', () {
      AuthSessionEpoch.debugAuthUidResolver = () => _b;
      AuthSessionEpoch.debugBump();
      final gate = TeardownGate.capture();
      expect(gate.epoch0, 1);
      expect(gate.departingUid, _b);
      AuthSessionEpoch.debugBump();
      expect(gate.epoch0, 1, reason: 'captured, not live');
    });
  });

  group('(b) attachAuthSessionEpoch against a fake stream', () {
    test('signedIn and passwordRecovery bump; the rest do not', () async {
      final c = StreamController<AuthState>(sync: true);
      final sub = attachAuthSessionEpoch(c.stream);
      for (final e in [
        AuthChangeEvent.initialSession,
        AuthChangeEvent.tokenRefreshed,
        AuthChangeEvent.signedOut,
        AuthChangeEvent.userUpdated,
        AuthChangeEvent.mfaChallengeVerified,
      ]) {
        c.add(_event(e));
      }
      expect(AuthSessionEpoch.current, 0);
      c.add(_event(AuthChangeEvent.signedIn));
      expect(AuthSessionEpoch.current, 1);
      c.add(_event(AuthChangeEvent.passwordRecovery));
      expect(AuthSessionEpoch.current, 2);
      await sub.cancel();
      await c.close();
    });

    test('an error event neither ends the subscription nor escapes', () async {
      final c = StreamController<AuthState>(sync: true);
      final errors = <Object>[];
      final sub = attachAuthSessionEpoch(c.stream, onError: errors.add);
      c.addError(StateError('refresh failed'));
      c.add(_event(AuthChangeEvent.signedIn));
      expect(errors, hasLength(1));
      expect(AuthSessionEpoch.current, 1);
      await sub.cancel();
      await c.close();
    });

    test('an onError that throws is swallowed', () async {
      final c = StreamController<AuthState>(sync: true);
      final sub = attachAuthSessionEpoch(c.stream,
          onError: (_) => throw StateError('sink broke'));
      c.addError(StateError('x'));
      c.add(_event(AuthChangeEvent.signedIn));
      expect(AuthSessionEpoch.current, 1);
      await sub.cancel();
      await c.close();
    });
  });

  group('(c) a REAL SupabaseClient emits exactly one signedIn per sign-in', () {
    late SupabaseClient client;
    late StreamSubscription<AuthState> sub;

    setUp(() {
      client = SupabaseClient(
        'https://fake-project.supabase.co',
        'fake-anon-key',
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/auth/v1/token')) {
            return http.Response(
                jsonEncode({
                  'access_token': 'fake-access-token',
                  'token_type': 'bearer',
                  'expires_in': 3600,
                  'refresh_token': 'fake-refresh-token',
                  'user': {
                    'id': _b,
                    'aud': 'authenticated',
                    'email': 'b@example.com',
                    'app_metadata': <String, dynamic>{},
                    'user_metadata': <String, dynamic>{},
                    'created_at': '2026-01-01T00:00:00Z',
                  },
                }),
                200,
                headers: {'content-type': 'application/json'});
          }
          return http.Response('{}', 404,
              headers: {'content-type': 'application/json'});
        }),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      // Attach FIRST, as `_doInitialize` does, then drive a real sign-in.
      sub = attachAuthSessionEpoch(client.auth.onAuthStateChange);
    });

    tearDown(() async {
      await sub.cancel();
      await client.dispose();
    });

    test('signInWithPassword bumps the epoch once, signOut does not', () async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final before = AuthSessionEpoch.current;
      await client.auth
          .signInWithPassword(email: 'b@example.com', password: 'pw-123456');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(AuthSessionEpoch.current, before + 1,
          reason: 'one sign-in, one bump (an SDK change shows here)');
      await client.auth.signOut().catchError((Object _) {});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(AuthSessionEpoch.current, before + 1,
          reason: 'signedOut is not a new sign-in');
    });
  });

  group('(d) the attach is wired in _doInitialize, in its own try/catch', () {
    final src = File('lib/core/services/supabase_service.dart')
        .readAsStringSync();

    test('called after _initialized = true, next to the cross-tab attach', () {
      final init = src.indexOf('Future<void> _doInitialize()');
      final end = src.indexOf('\n  }\n', init);
      final body = src.substring(init, end);
      final flag = body.indexOf('_initialized = true;');
      final cross = body.indexOf('_attachCrossTabSignOutReload();');
      final epoch = body.indexOf('_attachAuthSessionEpoch();');
      expect(flag, greaterThan(0));
      expect(cross, greaterThan(flag));
      expect(epoch, greaterThan(cross),
          reason: 'the adjacent pinned line stays where it was');
    });

    test('the attach has its OWN try/catch and calls the pure attach', () {
      final m = src.indexOf('void _attachAuthSessionEpoch()');
      expect(m, greaterThan(0));
      final body = src.substring(m, src.indexOf('\n  }\n', m));
      expect(body, contains('try {'));
      expect(body, contains('attachAuthSessionEpoch('));
      expect(body, contains('Supabase.instance.client.auth.onAuthStateChange'),
          reason: 'it must listen to the real auth stream');
      expect(body, contains('onError:'));
      expect(body, contains('} catch (e, st) {'));
    });

    test('the exact adjacent lines other tests slice on are intact', () {
      expect(src,
          contains('ownSignOutRunning: () => AuthNotifier.signOutInProgress,'));
      expect(src, contains('attachCrossTabSignOutReload('));
    });
  });

  group('HiveUserSession.sessionOpenGeneration', () {
    late Directory tempDir;
    setUp(() async {
      tempDir = await setUpHiveForTests();
    });
    tearDown(() async {
      await tearDownHiveForTests(tempDir);
    });

    test('moves on a new session, not on a same-owner open', () async {
      final g0 = HiveUserSession.sessionOpenGeneration;
      await HiveUserSession.openForUser(kTestUserId); // same owner: no-op
      expect(HiveUserSession.sessionOpenGeneration, g0,
          reason: 'a same-owner early return must not move it');
      await HiveUserSession.openForUser(_b); // a different user
      expect(HiveUserSession.sessionOpenGeneration, g0 + 1);
      await HiveUserSession.openForUser(_b);
      expect(HiveUserSession.sessionOpenGeneration, g0 + 1);
    });

    test('is bumped where the owner is assigned, not at the start of the open',
        () async {
      final g0 = HiveUserSession.sessionOpenGeneration;
      int? seenInFlight;
      HiveUserSession.debugTeardownStepHookForTests = (root) async {
        seenInFlight ??= HiveUserSession.sessionOpenGeneration;
      };
      try {
        await HiveUserSession.openForUser(_b);
      } finally {
        HiveUserSession.debugTeardownStepHookForTests = null;
      }
      expect(seenInFlight, g0,
          reason: 'the open was in flight (closing A): nothing has moved yet');
      expect(HiveUserSession.sessionOpenGeneration, g0 + 1);
    });

    test('capture falls back to the owner when the auth uid read throws',
        () {
      AuthSessionEpoch.debugAuthUidResolver =
          () => throw StateError('boom');
      final gate = TeardownGate.capture();
      expect(gate.ownerAtStart, kTestUserId);
      expect(gate.departingUid, kTestUserId,
          reason: 'one failing read must not blank the other values');
      expect(gate.off, isFalse);
    });

    test('does not move when the wipe empties the session', () async {
      final g0 = HiveUserSession.sessionOpenGeneration;
      await HiveUserSession.deleteAllFilesForCurrentUser();
      expect(HiveUserSession.sessionOpenGeneration, g0);
    });
  });
}
