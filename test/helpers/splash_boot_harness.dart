// Shared harness for the OI-545 / OI-542 splash tests (cold_start_redirect
// behavioral, splash_late_init_container, advance_pro_phase_in_container).
//
// What it gives a test:
//  * ONE shared call log (`SplashBootLog.lines`) that the fake services append
//    to, one line per CALL (a provider-build count cannot tell the splash's
//    two `syncServiceProvider` reads apart).
//  * `ProviderScope` overrides for the services the splash reads.
//  * Hive + a live user session opened ONCE in setUp (so the advance's
//    `ensureOpenedForCurrentSession` returns at once and does no file I/O under
//    fakeAsync), the user-session uid resolver pointing at that user, the
//    migrator's done-flag preset (otherwise `ScheduledWorkoutsResyncMigrator`
//    ends with an awaited real Hive `put` whose continuation lands in the fake
//    zone), and `SplashScreen.skipPluginBootForTest` on.
//  * A complete tearDown of every static the splash tests touch.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/launch_reload.dart';
import 'package:icanbefitter/core/services/seed_service.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/screens/splash_screen.dart';
import 'package:icanbefitter/shared/services/pro_phase_advance.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'hive_test_setup.dart';

/// The one shared call log.
class SplashBootLog {
  final List<String> lines = <String>[];
}

class FakeSeedService implements SeedService {
  FakeSeedService(this._log);
  final SplashBootLog _log;

  /// OI-563: when set, `seedIfNeeded` waits on it before it logs, so a test can
  /// hold the SEED (not the start) past the 12 s ceiling. Null = the old
  /// immediate return.
  Completer<void>? seedGate;

  @override
  Future<void> seedIfNeeded() async {
    final gate = seedGate;
    if (gate != null) await gate.future;
    _log.lines.add('seedIfNeeded');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeSyncService implements SyncService {
  FakeSyncService(this._log);
  final SplashBootLog _log;

  @override
  Future<void> pushSnapshot() async => _log.lines.add('pushSnapshot');

  /// The real one: whether `checkAndSync` finds the reload announced.
  @override
  final LaunchReload<RestoreResult> launchReload =
      LaunchReload(outcomeOf: (r) => r.outcome);

  /// `launchReload.knows` at the call of [checkAndSync], per user asked.
  bool? reloadAnnounced;

  @override
  Future<void> checkAndSync() async {
    _log.lines.add('checkAndSync');
    final uid = SupabaseService.instance.currentUser?.id;
    reloadAnnounced = uid != null && launchReload.knows(uid);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// `isPro()` returns false, so the advance body ends at its first line: the
/// single `advance:isPro` entry is the witness that the container arm of the
/// splash reached the advance (`_runAdvanceWith` returns before
/// `isPhaseExpired` and `pushSnapshot`).
class FakeSubscriptionService implements SubscriptionService {
  FakeSubscriptionService(this._log);
  final SplashBootLog _log;

  @override
  bool isPro() {
    _log.lines.add('advance:isPro');
    return false;
  }

  @override
  Future<void> evaluateEntitlementAtBoot() async =>
      _log.lines.add('evaluateEntitlementAtBoot');

  @override
  Future<void> refreshFromSupabase() async =>
      _log.lines.add('refreshFromSupabase');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _stub(String name) => Scaffold(body: Center(child: Text('stub:$name')));

/// A PRIVATE router (never the static `AppRouter.router`, whose location and
/// navigator key leak across tests) that runs the REAL redirect and the REAL
/// `SplashScreen`, with stub pages for everything else. `calls` records every
/// location the redirect was asked about, so the hop chain is assertable.
GoRouter buildSplashTestRouter({
  required String initialLocation,
  required List<String> calls,
}) {
  GoRoute stub(String path) =>
      GoRoute(path: path, builder: (c, s) => _stub(path));
  return GoRouter(
    initialLocation: initialLocation,
    redirect: (context, state) {
      calls.add(state.uri.toString());
      return AppRouter.authRedirect(context, state);
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (c, s) => SplashScreen(next: s.uri.queryParameters['next']),
      ),
      stub('/sign-in'),
      stub('/restoring'),
      stub('/home'),
      stub('/train'),
      stub('/admin'),
      stub('/reset'),
      stub('/confirm'),
      stub('/onboarding/goal'),
      stub('/onboarding'),
    ],
  );
}

/// The location the router is on now (not the route-information report, which
/// the Router updates after a frame).
String locationOf(GoRouter r) =>
    r.routerDelegate.currentConfiguration.uri.toString();

class SplashBootHarness {
  SplashBootHarness() {
    seed = FakeSeedService(log);
    sync = FakeSyncService(log);
    subscription = FakeSubscriptionService(log);
  }

  final SplashBootLog log = SplashBootLog();
  late final FakeSeedService seed;
  late final FakeSyncService sync;
  late final FakeSubscriptionService subscription;
  Directory? _tempDir;

  List<Override> get overrides => [
        seedServiceProvider.overrideWithValue(seed),
        syncServiceProvider.overrideWithValue(sync),
        subscriptionServiceProvider.overrideWithValue(subscription),
      ];

  /// `opType:message` of every `ErrorTelemetry.logEvent` while `setUp(openSession: false)`
  /// ran (the hook is set only then; the default leaves every other user alone).
  final List<String> telemetry = <String>[];

  /// Calls of `HiveUserSession.ensureOpenedForCurrentSession` since the end of
  /// [setUp] (the uid resolver runs synchronously on its entry): zero means no
  /// opener was even started.
  int uidResolverCalls = 0;

  /// Call inside `tester.runAsync` (real disk I/O) for widget tests.
  ///
  /// [openSession] false (OI-563) closes the user session after the migrator
  /// flag is written, so the owner is null like a start that has not opened one
  /// yet; the default keeps every other user of this harness unchanged. It also
  /// captures `ErrorTelemetry.logEvent` in [telemetry] (the queued real openers log a
  /// `hive_session_reopen_noop` event that would otherwise reach the network).
  Future<void> setUp({bool openSession = true}) async {
    _tempDir = await setUpHiveForTests();
    HiveUserSession.debugCurrentUidResolverForTests = () {
      uidResolverCalls++;
      return kTestUserId;
    };
    await HiveService.instance.userBox
        .put('apk_test_14_completion_resync_done', true);
    SplashScreen.skipPluginBootForTest = true;
    if (!openSession) {
      ErrorTelemetry.debugOnLogEventForTests =
          (opType, {message}) => telemetry.add('$opType:${message ?? ''}');
      await HiveUserSession.closeAll();
    }
    uidResolverCalls = 0; // count only what happens after the harness is up
  }

  SupabaseClient? _signedInClient;

  /// OI-563: makes `SupabaseService.isAuthenticated` true with a saved sign-in
  /// for [kTestUserId] (call it when the held start is released; marking it
  /// earlier would make `initialize()` return at once and defeat the hold).
  /// Call inside `tester.runAsync` (GoTrue starts a timer). Cleaned up by
  /// [tearDown].
  Future<void> signIn() async {
    final c = SupabaseClient('http://127.0.0.1:1', 'stub-anon-key');
    final expiresAt =
        DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
            1000;
    await c.auth.setInitialSession(jsonEncode(<String, dynamic>{
      'access_token': 'REAL-SESSION-TOKEN',
      'token_type': 'bearer',
      'expires_in': 3600,
      'expires_at': expiresAt,
      'refresh_token': 'stub-refresh-token',
      'user': <String, dynamic>{
        'id': kTestUserId,
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
      },
    }));
    _signedInClient = c;
    SupabaseService.clientOverrideForTest = c;
    SupabaseService.instance.markInitializedForTest();
  }

  Future<void> tearDown() async {
    ErrorTelemetry.debugOnLogEventForTests = null;
    SupabaseService.clientOverrideForTest = null;
    final c = _signedInClient;
    _signedInClient = null;
    if (c != null) await c.dispose();
    SplashScreen.skipPluginBootForTest = false;
    HiveUserSession.debugCurrentUidResolverForTests = null;
    SupabaseService.instance.resetForTest();
    AppRouter.isPasswordRecovery = false;
    AppRouter.recoveryRefreshToken = null;
    AppRouter.recoveryAccessToken = null;
    AppRouter.debugIsWebForTests = null;
    debugResetAdvanceLockForTests();
    final dir = _tempDir;
    if (dir != null) await tearDownHiveForTests(dir);
  }
}
