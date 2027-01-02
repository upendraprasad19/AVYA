@Timeout(Duration(minutes: 5))
library;

// OI-208 piece C2 - BEHAVIOURAL, through the REAL `AuthNotifier.signOut()` with
// real Hive and a real `SupabaseClient` over a stub HTTP client (the C1
// harness): what the caller is TOLD when the teardown outlives its ceiling, is
// skipped by the OI-526 gate, or finishes cleanly.
//
// Short REAL ceilings (`AuthNotifier.debugSignOutCeilings`): real Hive I/O does
// not run under fake time (CLAUDE.md 4.9); the pure table and the fakeAsync
// flows are in test/contracts/sign_out_runner_test.dart.
//
// Wedges: the `/auth/v1/logout` response (after gotrue already removed the
// session, which is why a wedge there leaves the session GONE) and
// `debugTeardownStepHook` (awaited BEFORE a step, so a wedge there leaves the
// session PRESENT). Every wedge is released in tearDown or Hive close hangs.
//
// Plan: docs/plans/oi208-signout-outcome.md
// Run: flutter test test/contracts/signout_outcome_behavioral_test.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:icanbefitter/core/services/auth_session_epoch.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/services/template_identity.dart';
import 'package:icanbefitter/features/auth/models/sign_out_outcome.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/hive_test_setup.dart';

const _a = kTestUserId;
const _b = '6a0a13b2-aaaa-bbbb-cccc-dddddddddddd';
const _roots = HiveUserSession.userScopedBoxRoots;
const _json = {'content-type': 'application/json'};

class _SpyNotifier extends AuthNotifier {
  int unbinds = 0;
  int recoveryCalls = 0;

  /// What the recovery's release does; null = returns at once.
  Future<void> Function()? releaseBehavior;

  @override
  Future<void> unbindSessionIdentity() async {
    unbinds++;
  }

  @override
  Future<void> releaseIdentityForRecovery() async {
    recoveryCalls++;
    await releaseBehavior?.call();
  }
}

void main() {
  late Directory tempDir;
  late ProviderContainer container;
  late SupabaseClient client;
  late List<String> trace;
  late List<String> events;
  late String? authUid;
  Completer<void>? logoutGate;

  /// Scale 2b: held writes of rows, and which tables they were for.
  Completer<void>? writeGate;
  final writes = <String>[];
  final cleanups = <Completer<void>>[];

  String nameOf(String root, String user) =>
      HiveUserSession.namespacedBoxName(root, user);

  Completer<void> wedge() {
    final c = Completer<void>();
    cleanups.add(c);
    return c;
  }

  setUp(() async {
    tempDir = await setUpHiveForTests(); // opens A
    trace = <String>[];
    events = <String>[];
    authUid = _a;
    logoutGate = null;
    writeGate = null;
    writes.clear();
    AuthNotifier.debugResetRunStateForTests();
    AuthNotifier.debugSignOutCeilings = (
      ceiling: const Duration(milliseconds: 400),
      recovery: const Duration(milliseconds: 300),
    );
    debugAuthUidResolverForTests = () => authUid;
    HiveUserSession.debugCurrentUidResolverForTests = () => authUid;
    AuthSessionEpoch.debugResetForTests();
    // The harness `authUid` never changes when `auth.signOut()` removes the
    // client session, so the epoch's resolver reads null once the session is
    // gone (otherwise every clean finish would classify as notSignedOut).
    AuthSessionEpoch.debugAuthUidResolver =
        () => client.auth.currentSession == null && authUid == _a ? null : authUid;
    AuthNotifier.debugTeardownTrace = trace;
    ErrorTelemetry.debugOnLogEventForTests =
        (op, {message}) => events.add('$op|${message ?? ''}');

    for (final r in _roots) {
      await Hive.box(nameOf(r, _a)).put('row', 'A data');
    }
    await HiveUserSession.openForUser(_b);
    for (final r in _roots) {
      await Hive.box(nameOf(r, _b)).put('row', 'B data');
    }
    await HiveUserSession.openForUser(_a);

    client = SupabaseClient(
      'https://fake-project.supabase.co',
      'fake-anon-key',
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/auth/v1/token')) {
          return http.Response(
              jsonEncode({
                'access_token': 'fake-access-token',
                'token_type': 'bearer',
                'expires_in': 3600,
                'refresh_token': 'fake-refresh-token',
                'user': {
                  'id': _a,
                  'aud': 'authenticated',
                  'email': 'a@example.com',
                  'app_metadata': <String, dynamic>{},
                  'user_metadata': <String, dynamic>{},
                  'created_at': '2026-01-01T00:00:00Z',
                },
              }),
              200,
              headers: _json);
        }
        if (path.endsWith('/auth/v1/logout')) {
          final gate = logoutGate;
          if (gate != null) await gate.future;
          return http.Response('', 204);
        }
        if (request.method != 'GET' && path.contains('/rest/v1/')) {
          writes.add(path.split('/').last);
          await writeGate?.future;
        }
        return http.Response('{}', 404, headers: _json);
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await client.auth
        .signInWithPassword(email: 'a@example.com', password: 'pw-123456');
    SupabaseService.clientOverrideForTest = client;
    expect(client.auth.currentSession, isNotNull);

    container = ProviderContainer(overrides: [
      authNotifierProvider.overrideWith(_SpyNotifier.new),
    ]);
  });

  tearDown(() async {
    for (final c in cleanups) {
      if (!c.isCompleted) c.complete();
    }
    cleanups.clear();
    final g = logoutGate;
    if (g != null && !g.isCompleted) g.complete();
    // Let any late teardown finish its steps before the boxes close.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    AuthNotifier.debugTeardownStepHook = null;
    AuthNotifier.debugTeardownTrace = null;
    AuthNotifier.debugResetRunStateForTests();
    ErrorTelemetry.debugOnLogEventForTests = null;
    HiveUserSession.debugTeardownStepHookForTests = null;
    HiveUserSession.debugCurrentUidResolverForTests = null;
    HiveUserSession.debugResetHardeningCacheForTests();
    AuthSessionEpoch.debugResetForTests();
    SupabaseService.clientOverrideForTest = null;
    container.dispose();
    await client.dispose();
    await tearDownHiveForTests(tempDir);
  });

  _SpyNotifier notifier() =>
      container.read(authNotifierProvider.notifier) as _SpyNotifier;

  Future<SignOutOutcome> signOut() => notifier().signOut().timeout(
      const Duration(seconds: 20),
      onTimeout: () => throw StateError('HUNG: signOut'));

  Future<void> until(bool Function() cond, String what) async {
    final end = DateTime.now().add(const Duration(seconds: 10));
    while (!cond()) {
      if (DateTime.now().isAfter(end)) throw StateError('HUNG: $what');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  dynamic row(String root, String user) {
    final n = nameOf(root, user);
    return Hive.isBoxOpen(n) ? Hive.box(n).get('row') : null;
  }

  bool allRows(String user, String want) =>
      _roots.every((r) => row(r, user) == want);

  Future<void> openB() async {
    authUid = _b;
    await HiveUserSession.openForUser(_b);
  }

  test('completed: a clean sign-out says so, reports nothing, lowers the flag',
      () async {
    notifier().state = const AuthState2(
        status: AuthStatus.error, errorMessage: 'stale');
    final out = await signOut();
    expect(out, SignOutOutcome.completed);
    expect(notifier().state.status, AuthStatus.idle,
        reason: 'every other outcome resets the state as before');
    expect(client.auth.currentSession, isNull);
    expect(AuthNotifier.signOutInProgress, isFalse);
    expect(events.where((e) => e.startsWith('auth_signout_')), isEmpty,
        reason: 'none of the outcome events fire on the happy path');
  });

  test('scale 2b: the phone is emptied only after the unsent rows went out',
      () async {
    AuthNotifier.debugSignOutCeilings = (
      ceiling: const Duration(seconds: 15),
      recovery: const Duration(milliseconds: 300),
    );
    const id = 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
    final key = templateKeyFor(id);
    await HiveService.instance.workoutBox.put(key, {
      'id': key,
      'type': 'template',
      'name': 'mine',
      'workout_type': 'custom',
      'exercises': <Object>[],
    });
    await SyncService.instance.syncWorkoutData();
    expect(writes, isEmpty, reason: 'it waits');
    writeGate = wedge();
    final out = signOut();
    await until(() => writes.contains('workout_templates'), 'the push');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(trace, isEmpty, reason: 'nothing is wiped while the push runs');
    expect(allRows(_a, 'A data'), isTrue);
    writeGate!.complete();
    expect(await out, SignOutOutcome.completed);
    expect(trace, contains('wipe:run'));
  });

  test('a) recovered: the network logout wedges AFTER the session is gone; '
      'the recovery releases the identity', () async {
    logoutGate = wedge();
    final out = await signOut();
    expect(out, SignOutOutcome.recovered);
    expect(notifier().recoveryCalls, 1);
    expect(client.auth.currentSession, isNull,
        reason: 'gotrue removed the session before the wedged network call');
    expect(AuthNotifier.signOutInProgress, isFalse);
    expect(events, contains('auth_signout_ceiling_hit|reason=ceiling'));
    expect(events, contains('auth_signout_recovered|attempted'));
    // The abandoned teardown is NOT stood down: once the wedge clears it
    // finishes its unbind (its own gate still allows it).
    logoutGate!.complete();
    await until(() => notifier().unbinds == 1, 'late unbind');
  });

  test('b) notSignedOut (survivor): a wedge BEFORE auth.signOut() leaves the '
      'user signed in; the late teardown then completes the sign-out',
      () async {
    final wipeGate = wedge();
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'wipe') await wipeGate.future;
    };
    final out = await signOut();
    expect(out, SignOutOutcome.notSignedOut);
    expect(client.auth.currentSession, isNotNull,
        reason: 'the session is only removed inside auth.signOut (step 3)');
    expect(notifier().recoveryCalls, 0,
        reason: 'a signed-in user is never released');
    expect(AuthNotifier.signOutInProgress, isFalse);
    expect(events, contains('auth_signout_not_signed_out|reason=survivor'));

    // A mounted shell must not throw while the late teardown completes under
    // it (nothing navigates on signedOut: the user stays on the screen).
    final tokens = <String>[];
    container.listen<String>(authUserIdTokenProvider, (_, next) {
      tokens.add(next);
    }, fireImmediately: true);
    wipeGate.complete();
    await until(() => notifier().unbinds == 1, 'late teardown finished');
    expect(client.auth.currentSession, isNull,
        reason: 'documented: the abandoned teardown is not stood down, so the '
            'hedged notice is true and the sign-out completes');
    expect(trace, containsAllInOrder(['wipe:run', 'authSignOut:run', 'unbind:run']));
  });

  test('c) notSignedOut (spurious same-user signedIn): every step is skipped '
      'and the user stays signed in', () async {
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'clearAllData') AuthSessionEpoch.debugBump();
    };
    notifier().state = const AuthState2(
        status: AuthStatus.error, errorMessage: 'kept for the second tap');
    final out = await signOut();
    expect(out, SignOutOutcome.notSignedOut);
    expect(notifier().state.errorMessage, 'kept for the second tap',
        reason: 'notSignedOut leaves the state alone so the screen still '
            'offers SIGN OUT for the tap the notice asks for');
    expect(trace, [
      'clearAllData:skip',
      'wipe:skip',
      'authSignOut:skip',
      'unbind:skip',
    ]);
    expect(client.auth.currentSession, isNotNull);
    expect(allRows(_a, 'A data'), isTrue);
    expect(events, contains('auth_signout_not_signed_out|reason=spurious_signed_in'));
  });

  test('d) superseded: a DIFFERENT user signed in; nothing of theirs is '
      'touched and no release runs', () async {
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'clearAllData') await openB();
    };
    final out = await signOut();
    expect(out, SignOutOutcome.superseded);
    expect(notifier().recoveryCalls, 0);
    expect(notifier().unbinds, 0);
    expect(allRows(_b, 'B data'), isTrue);
    expect(HiveUserSession.currentOwnerFullId, _b);
  });

  test('d2) superseded at the recovery: B signs in while the logout is '
      'wedged, no step was skipped, the release is NOT run', () async {
    logoutGate = wedge();
    final f = signOut();
    // After auth.signOut() removed A's session and is wedged on the network.
    await until(() => client.auth.currentSession == null, 'session removed');
    await openB();
    AuthSessionEpoch.debugBump();
    final out = await f;
    expect(out, SignOutOutcome.superseded);
    expect(notifier().recoveryCalls, 0,
        reason: 'releasing now would unbind the NEW user');
    expect(allRows(_b, 'B data'), isTrue);
  });

  test('e) unrecovered: the release outlasts its bound; and one that throws',
      () async {
    logoutGate = wedge();
    final release = wedge();
    notifier().releaseBehavior = () => release.future;
    expect(await signOut(), SignOutOutcome.unrecovered);
    expect(events, contains('auth_signout_unrecovered|reason=bound'));
  });

  test('e2) unrecovered: a throwing release', () async {
    logoutGate = wedge();
    notifier().releaseBehavior = () async => throw StateError('sdk');
    expect(await signOut(), SignOutOutcome.unrecovered);
    expect(events, contains('auth_signout_unrecovered|reason=throw'));
  });

  test('f) run ownership: run 1 finishing its recovery does NOT lower run 2\'s '
      'flag or null run 2\'s join slot', () async {
    logoutGate = wedge();
    final release = wedge();
    notifier().releaseBehavior = () => release.future; // run 1 sits in recovery
    final run1 = signOut();
    await until(() => !AuthNotifier.signOutInProgress, 'run 1 ceiling reached');

    // Run 2: long ceilings, parked at its first step so its flag stays raised.
    AuthNotifier.debugSignOutCeilings = (
      ceiling: const Duration(seconds: 30),
      recovery: const Duration(seconds: 30),
    );
    final hold = wedge();
    var clearAllDataRuns = 0;
    AuthNotifier.debugTeardownStepHook = (step) async {
      if (step == 'clearAllData') {
        clearAllDataRuns++;
        await hold.future;
      }
    };
    final run2 = signOut();
    expect(AuthNotifier.signOutInProgress, isTrue, reason: 'run 2 raised it');
    // A concurrent flow leaves a state behind while run 1 is still recovering.
    notifier().state = const AuthState2(
        status: AuthStatus.error, errorMessage: 'left by a concurrent flow');

    expect(await run1, SignOutOutcome.unrecovered,
        reason: 'run 1 leaves its recovery at the bound');
    expect(notifier().state.errorMessage, 'left by a concurrent flow',
        reason: 'a run that no longer owns the statics must not reset the '
            'auth state (only the owning run writes idle)');
    expect(AuthNotifier.signOutInProgress, isTrue,
        reason: 'run 1\'s recovery and finally must not lower run 2\'s flag');

    var third = false;
    final run3 = signOut().then((o) {
      third = true;
      return o;
    });
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(third, isFalse,
        reason: 'run 2\'s slot is intact: a third caller JOINS run 2');
    expect(clearAllDataRuns, 1,
        reason: 'the third caller joined run 2 instead of starting a third '
            'teardown (run 1\'s whenComplete must not null run 2\'s slot)');
    hold.complete();
    final o2 = await run2;
    expect(await run3, o2);
    expect(AuthNotifier.signOutInProgress, isFalse);
  });

  test('g) a caller with no session: completed', () async {
    await client.auth.signOut();
    final out = await signOut();
    expect(out, SignOutOutcome.completed);
  });

  test('h) the kill switch restores the old path: a wedge reads completed, no '
      'recovery, no new event', () async {
    await HiveService.instance.migrationBox
        .put(HiveUserSession.hardeningSwitchKey, true);
    await HiveUserSession.openForUser(_a); // refreshes the cache (under lock)
    expect(HiveUserSession.isSignOutHardeningOff, isTrue);
    addTearDown(() async {
      await HiveService.instance.migrationBox
          .delete(HiveUserSession.hardeningSwitchKey);
    });
    logoutGate = wedge();
    final out = await signOut();
    expect(out, SignOutOutcome.completed);
    expect(notifier().recoveryCalls, 0);
    expect(events.where((e) => e.startsWith('auth_signout_ceiling_hit')), isEmpty);
    expect(events.where((e) => e.startsWith('auth_signout_recovered')), isEmpty);
  });

  test('the REAL recovery method reaches the SDK identity release', () async {
    // The spy overrides `releaseIdentityForRecovery`, so the real one is
    // proven here, at the platform channel the release function calls first.
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('OneSignal'),
        (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(
        const MethodChannel('OneSignal'), null));
    await AuthNotifier().releaseIdentityForRecovery();
    expect(calls, contains('OneSignal#logout'),
        reason: 'the recovery must run releaseDeviceSessionIdentity (the '
            'OneSignal logout is its first call on a phone build)');
  });

  test('presence: the outcome plumbing is wired in the notifier', () {
    final src = File('lib/features/auth/providers/auth_provider.dart')
        .readAsStringSync();
    expect(src, contains('Future<SignOutOutcome> signOut()'));
    expect(src, contains('runSignOutBounded('));
    expect(src, contains('if (identical(_activeRun, token)) signOutInProgress = false;'));
    expect(src, contains('gate.skippedSteps.add(step);'));
  });
}
