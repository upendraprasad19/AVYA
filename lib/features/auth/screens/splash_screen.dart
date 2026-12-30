import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/services/request_gate.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/health_sync_service.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/launch_reload.dart';
import 'package:icanbefitter/core/services/sync_queue.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/services/scheduled_workouts_resync_migrator.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/first_week_store.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/shared/services/pro_phase_advance.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/profile/services/notification_inbox_service.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';

/// Full-screen splash with AVYA logo, tagline, and a 3-dot loading animation.
///
/// On mount, runs deferred heavy initialization (Supabase, seed data,
/// OneSignal) so [main] can call [runApp] immediately and show this screen
/// without a black-screen delay. Once init completes (and [logoTime] is
/// over), navigates based on auth state:
///   - Authenticated + onboarded -> /home
///   - Authenticated + not onboarded -> /onboarding
///   - Not authenticated -> /sign-in
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key, this.next});

  /// The one destination kept across a cold load (OI-545): `/splash?next=%2Fadmin`
  /// (the router's cold-start redirect) lands here as `/admin`. Only `/admin`
  /// is honoured, through [AppRouter.restoringRedirectFor]'s own allowlist.
  /// Read LIVE by `_navigateNext` (go_router keys the page by path, so a second
  /// `/splash?next=...` reuses the State and does not rebuild `initState`).
  final String? next;

  /// Where the splash goes once init is done. Pure so the order is testable
  /// without a session: password recovery first (`next` never overrides it),
  /// then signed-out, else the post-auth gate with the allowlisted `next`.
  @visibleForTesting
  static String destinationFor({
    required bool isRecovery,
    required bool isAuthenticated,
    String? next,
  }) {
    if (isRecovery) return '/reset';
    if (!isAuthenticated) return '/sign-in';
    return AppRouter.restoringRedirectFor(next ?? '');
  }

  /// How long the logo stays up at least: 3 s, and 1 s on a phone that holds
  /// the user's data (founder 2026-12-23). `SyncService` writes that word when a
  /// full restore reached its end. Kill switch `configBox['disable_short_logo']`.
  @visibleForTesting
  static Duration logoTime() {
    try {
      final box = HiveService.instance.configBox;
      if (box.get(kDataOnDeviceKey) == true &&
          box.get('disable_short_logo') != true) {
        return const Duration(seconds: 1);
      }
    } catch (_) {
      // The box is not open: the long one.
    }
    return const Duration(seconds: 3);
  }

  /// Test seam: skips the native-only plugin block and `pruneOld` (they throw
  /// unawaited in a VM). Always false in production.
  @visibleForTesting
  static bool skipPluginBootForTest = false;

  /// OI-542 kill switch: TRUE (the container-read fix is enabled) unless
  /// `configBox['disable_splash_container_reads']` is a stored `true`; any
  /// throw or missing box also means enabled. Engaged, the splash reads its
  /// services through `ref` exactly as before. Device-local, no field lever
  /// (OI-95); removal OI-561.
  @visibleForTesting
  static bool get splashContainerReadsEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_splash_container_reads') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// OI-563 kill switch: TRUE (the late-tail session guard is enabled) unless
  /// `configBox['disable_late_tail_session_guard']` is a stored `true`; any
  /// throw or missing box also means enabled. Engaged, the late tail opens the
  /// Hive session exactly as OI-542 left it. Device-local, no field lever
  /// (OI-95); removal OI-561.
  @visibleForTesting
  static bool get lateTailGuardEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_late_tail_session_guard') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// OI-563 (diagnose in `docs/diagnoses/`): whether the splash's late init
  /// tail may run its session-OPENING steps. The tail keeps running after the
  /// 12 s ceiling unmounts the splash (OI-542); for a user the splash parked on
  /// `/sign-in` (or `/reset`) those steps would open the Hive session, and a
  /// later address-bar navigation would skip the `/restoring` gate and read an
  /// empty store as "not onboarded". Pure so its table is testable.
  ///
  /// Skips (returns false) only when the guard is [enabled], no owner is open,
  /// and EITHER the splash routed away from the gate ([routedToGate] false,
  /// even while [mounted] still reads true for the frame before dispose) OR it
  /// never routed and is gone ([routedToGate] null and not [mounted]). A splash
  /// routed to `/restoring` runs on (a slow seed after a fast start unmounts it
  /// too), and so does a still-mounted splash that has not routed yet.
  static bool lateTailMayOpenSession({
    required bool enabled,
    required bool mounted,
    required bool? routedToGate,
    required bool ownerOpen,
  }) =>
      !enabled ||
      ownerOpen ||
      routedToGate == true ||
      (routedToGate == null && mounted);

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _fadeController;
  late final Animation<double> _logoFade;
  late final Animation<double> _taglineFade;
  late final AnimationController _dotController;

  /// OI-542 (diagnose c4b8d2 pattern): the provider container, captured before
  /// the first await. A `ref` of an unmounted widget throws on every read, and
  /// the splash navigates away at the 12 s ceiling while `_runDeferredInit`
  /// keeps running; the container outlives the widget.
  late final ProviderContainer _container;

  /// Set at the top of `_initAndNavigate` from the kill switch; true = the old
  /// `ref.read` bytes.
  bool _lateInitDisabled = false;

  /// OI-563: where `_navigateNext` sent the user. True = the `/restoring` gate,
  /// false = somewhere else (`/sign-in`, `/reset`), null = it never routed
  /// (still mounted, or unmounted by another navigation first).
  bool? _routedToGate;

  // AUTH_INVALIDATION_EXEMPT: the splash DECLARES no provider; `Provider<T>`
  // below is only a parameter type, and the file reads no user-scoped data
  // before a session opens (auth_invalidation_contract_test).
  T _read<T>(Provider<T> p) =>
      _lateInitDisabled ? ref.read(p) : _container.read(p);

  @override
  void initState() {
    super.initState();
    _container = ProviderScope.containerOf(context, listen: false);

    // Bug 2026-05-22 (diagnose dc52a4) — the previous `onRestoreComplete`
    // listener lived here and was DEAD CODE: splash disposes when it
    // navigates to /restoring (within ~3s) — long before the
    // restoreFromCloudForUser future emits (~36s in the founder's
    // case). The listener's StreamSubscription.cancel() in dispose()
    // tore down the listener before it could fire. The
    // refillIfNewWeek + provider-invalidations moved to
    // RestoringScreen._ensureOwnershipBeforeHome where they actually
    // run AFTER HiveUserSession.openForUser has opened the user-scoped
    // boxes.

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _logoFade = CurvedAnimation(
      parent: _fadeController,
      curve: const Interval(0.0, 0.75, curve: Curves.easeIn),
    );
    _taglineFade = CurvedAnimation(
      parent: _fadeController,
      curve: const Interval(0.25, 1.0, curve: Curves.easeIn),
    );

    _dotController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();

    _fadeController.forward();

    // Run all deferred init in parallel with the time the logo stays up.
    _initAndNavigate();
  }

  /// Hive-first boot guard (diagnose a1f9c4). `_runDeferredInit` `await`s
  /// cloud/IO (`SupabaseService.initialize` → `Supabase.initialize`) with no
  /// timeout. If that STALLS — slow/cold backend, or a wedged web session —
  /// the future never completes, so `_navigateNext` never fires and the user
  /// is stranded on the AVYA seal with NO escape (the `.catchError` only
  /// handles a THROW, not a HANG). Bound the init so the app always reaches
  /// the next route and boots offline-first from Hive. On a genuine timeout
  /// `isAuthenticated` reads false → routes to `/sign-in` (a re-auth is a far
  /// better degradation than an infinite splash; only fires on a real >12s
  /// stall — a warm init is <2s). Kill-switch: `disable_splash_init_timeout`.
  static const Duration _kInitTimeout = Duration(seconds: 12);

  Future<void> _initAndNavigate() async {
    // OI-542 kill switch, read BEFORE `_runDeferredInit()` is invoked below.
    _lateInitDisabled = !SplashScreen.splashContainerReadsEnabled;
    Future<void> guardedInit = _runDeferredInit().catchError((err, stack) {
      debugPrint('[Splash] deferred init error: $err');
      // Release builds print nothing: without this sink a throw skips every
      // later step of the tail and nobody hears of it (B-pass, OI-542).
      unawaited(ErrorTelemetry.recordNonFatal(err, stack,
          reason: 'splash_deferred_init'));
    });
    final timeoutDisabled = HiveService.instance.configBox
            .get('disable_splash_init_timeout') ==
        true;
    if (!timeoutDisabled) {
      guardedInit = guardedInit.timeout(_kInitTimeout, onTimeout: () {
        debugPrint('[Splash] deferred init exceeded '
            '${_kInitTimeout.inSeconds}s — navigating anyway (offline-first boot)');
      });
    }
    await Future.wait([
      guardedInit,
      Future.delayed(SplashScreen.logoTime()),
    ]);
    _navigateNext();
  }

  /// Initializes Supabase, seeds first-launch data, and sets up OneSignal.
  /// Safe to call multiple times — each service is idempotent.
  Future<void> _runDeferredInit() async {
    // Supabase must come first — auth state is needed by _navigateNext.
    await SupabaseService.instance.initialize();

    // Password recovery: GoRouter cleared the URL hash before this widget
    // mounted (initialLocation: '/splash' calls history.replaceState), so
    // Supabase.initialize() won't auto-detect the recovery tokens. Manually
    // set the session from the tokens captured in main.dart.
    if (AppRouter.isPasswordRecovery && !SupabaseService.instance.isAuthenticated) {
      final rt = AppRouter.recoveryRefreshToken;
      if (rt != null && rt.isNotEmpty) {
        try {
          await SupabaseService.instance.client.auth.setSession(
            rt,
            accessToken: AppRouter.recoveryAccessToken,
          );
        } catch (e, st) {
          unawaited(ErrorTelemetry.recordNonFatal(e, st,
              reason: 'splash_recovery_set_session'));
        }
      }
    }

    // Obs 4 (2026-06-05): warm the backend connection NOW (parallel with the
    // ~3s branding) so RestoringScreen's restore avoids the ~24s cold-start
    // penalty on its first query. Fire-and-forget — never blocks navigation.
    unawaited(SupabaseService.instance.warmConnection());

    // C-6 (audit-2026-05-11) — The cross-account guard previously
    // lived here and was a no-op: `HiveService.instance.userBox` is a
    // GuardedBox that throws `HiveUserSession not opened` at this point
    // in cold start (no `openForUser` has run yet), which the try/catch
    // swallowed. The guard now lives inside `HiveUserSession.openForUser`
    // itself, so every code path that opens a session gets it for free.
    // `auth_provider._ensureLocalUser` performs a heavier
    // ClearResult / force-signOut second-layer check.

    // Seed exercise + food databases on first launch only.
    // compute() keeps JSON parsing off the main thread.
    // A7 / B5 D9-D10 — canonical provider path.
    await _read(seedServiceProvider).seedIfNeeded();

    // Bug 2026-05-22 (diagnose dc52a4) — the just_used clear AND the
    // DayRolloverObserver.runRolloverNow(ref) call previously lived here.
    // Both touched userBox via GuardedBox, which throws "HiveUserSession
    // not opened" at this point in cold start. The C-6 (audit-2026-05-11)
    // comment at lines 127-134 above already documented this constraint
    // but the code drifted. Both calls moved to
    // RestoringScreen._ensureOwnershipBeforeHome where HiveUserSession is
    // open. day_rollover_streak_freeze_refill telemetry had been failing
    // on every trigger since at least 2026-05-06 — universally for every
    // user, every cold start.

    // Sync health data (steps, weight) from Health Connect / HealthKit into
    // Hive BEFORE navigating to home. This ensures the first paint shows
    // today's step count and any weight logged via a health wearable.
    // Non-fatal — health sync failure should never block app launch.
    if (!kIsWeb && HealthSyncService.isEnabled()) {
      try {
        await HealthSyncService.instance.syncToHive();
      } catch (_) {
        // Health sync is best-effort; log but don't block navigation.
      }
    }

    // OI-563: decided ONCE, before the first session-opening step (`pushSnapshot`
    // is the first, unawaited). `mounted` is read once into a local.
    final mayOpenSession = SplashScreen.lateTailMayOpenSession(
      enabled: !_lateInitDisabled && SplashScreen.lateTailGuardEnabled,
      mounted: mounted,
      routedToGate: _routedToGate,
      ownerOpen: HiveUserSession.currentOwnerFullId != null,
    );
    if (!mayOpenSession) {
      debugPrint('[Splash] late tail skipped session steps');
      // The skip is a deliberate cost, so it must not be invisible in a
      // release build (`debugPrint` prints nothing useful there): one LOW
      // event, fire-and-forget, touching no session (OI-563 B-pass).
      unawaited(ErrorTelemetry.logEvent(
        'splash_late_tail_skipped',
        message: 'routedToGate=$_routedToGate mounted=$mounted',
      ));
    }
    if (mayOpenSession) {
      // Refresh AI coach context immediately so the next coach query reflects
      // today's state (covers Bug #6 — "no workout planned today" hallucination
      // when snapshot was last pushed yesterday).
      // A7 / B5 D9-D10 — canonical provider path.
      unawaited(_read(syncServiceProvider).pushSnapshot());

      // APK Test #14 / Bug B.3 — one-shot resync of any local
      // 'completed' schedule rows that diverged from cloud during the
      // pre-fix FK-violation window. Idempotent (gated by per-user flag
      // in userBox); subsequent launches short-circuit. Fires before
      // checkAndSync so the migrator's syncWorkoutData() call uses the
      // hardened lookup-by-name path. See
      // docs/diagnoses/2026-05-10-resync-migrator-e3f7a8.md.
      unawaited(ScheduledWorkoutsResyncMigrator.runIfNeeded());

      // Trigger background sync check (weekly full sync, cross-channel pull).
      // Fire-and-forget — checkAndSync() has its own try-catch.
      // A7 / B5 D9-D10 — canonical provider path.
      // It takes its turn at the request gate (scale phase 2a), and leaves the
      // reading to the reload of `/restoring` (phase 4a-2).
      final uid = SupabaseService.instance.currentUser?.id;
      if (uid != null &&
          !AppRouter.isPasswordRecovery &&
          _routedToGate != false) {
        _read(syncServiceProvider).launchReload.expect(uid);
      }
      RequestGate.background(
          () => unawaited(_read(syncServiceProvider).checkAndSync()));
      // APK Test #3 / Obs 1: catch-up promotions for users who passed a
      // milestone while the app was uninstalled / signed out.
      unawaited(RankService.instance.evaluateAndPromote());

      // OI-44 Unit 6 · Enforce local entitlement invariants at boot, BEFORE the
      // server refresh. `refreshFromSupabase` decides from the SERVER response
      // and never compares the Hive `profile.id` against the session, so it does
      // NOT cover the cross-account case: an Android Auto Backup restore of
      // another account's Hive leaves a PRO entitlement that only this guard
      // catches. Pre-split that guard fired incidentally inside every `isPro()`
      // read (including `SubscriptionInfoNotifier.build()`, which renders the PRO
      // pill); build methods now use the pure `proStateSnapshot()`, so boot is
      // one of the two explicit invocation points (the other is an account swap,
      // via `SingletonLifecycleRegistry.notifyUserChanged` → `_onUserChanged`).
      // AWAITED, and it opens the session itself (round-2 P0). Two reasons:
      //   1. At cold start no `openForUser` has run yet — the C-6 note at :127
      //      documents that a guard placed here without the session preamble is
      //      a NO-OP. `evaluateEntitlementAtBoot` awaits
      //      `ensureOpenedForCurrentSession()` exactly like every sibling
      //      initializer fired from this point.
      //   2. Awaiting makes the ordering against `refreshFromSupabase` below
      //      DETERMINISTIC rather than a microtask race. That order matters:
      //      only the enforcement path stamps `pro_lapsed_at`, and
      //      `_downgradeLocally` (which `refreshFromSupabase` calls) does not —
      //      so if the server refresh wiped `isPro` first, the local-expiry
      //      branch would short-circuit and the Home "your PRO expired" banner
      //      would never surface (round-2 P1).
      // Cost is one Hive session-open that the very next line pays anyway.
      await _read(subscriptionServiceProvider).evaluateEntitlementAtBoot();

      // F1 · Refresh subscription state on every app launch so PRO survives
      // logout/login and cross-device sessions without requiring a PRO-feature
      // tap to trigger verifyFromServer().
      // A7 / B5 D9-D10 — canonical provider path.
      unawaited(_read(subscriptionServiceProvider).refreshFromSupabase());
      unawaited(FreeAiWindow.instance.refresh());

      // Audit H9 · PRO auto-generate next Phase on expiry (REG-1 hardened,
      // a4e2d9).
      //
      // Free users hit the 3-door PlanExpiredCard on day 29. PRO users should
      // never see that card — if their Phase has run out, silently generate the
      // next one so Home + Train just show fresh workouts. This is fire-and-
      // forget and is NOT awaited, so it CAN fail or still be in flight when
      // Home/Train build. When it does, those screens now render the PRO
      // `PhaseGeneratingCard` (a one-tap regenerate) instead of the free
      // "go PRO" card — so a slow/errored pass no longer strands a paying user.
      // A failure here is recorded via ErrorTelemetry (never swallowed).
      unawaited(_autoGenerateNextPhaseForPro());

      // Drain any persisted sync-queue ops left over from a previous session
      // (app killed while offline, JWT expired mid-flight, etc.). Cheap when
      // sync_reliability_v1 feature flag is off — the queue is empty then.
      unawaited(SyncQueue.instance.drain());

      // Prune stale msg_count_* keys from userBox (older than 7 IST days).
      // Fire-and-forget — keeps userBox tidy without blocking navigation.
      if (!SplashScreen.skipPluginBootForTest) {
        unawaited(MessageLimitNotifier.pruneOld());
      }
    }

    // OneSignal — fire and forget; don't block navigation on OS permission dialog.
    if (!kIsWeb && !SplashScreen.skipPluginBootForTest) {
      unawaited(OneSignal.initialize(AppConstants.oneSignalAppId));
      // First month 4: a new account is asked on Home, after its workout time;
      // whoever signs in after this screen, when Home opens.
      if (FirstWeekStore.instance.takeNotifyAsk(signedUp: _signedUp())) {
        unawaited(OneSignal.Notifications.requestPermission(true));
      }
      // Wire the in-app inbox — foreground/click listeners mirror every
      // push into the Hive notificationsBox so the Notifications screen
      // has data to render. Also seeds the welcome entry on first run.
      // See NotificationInboxService for the ingest contract.
      NotificationInboxService.instance.init();
    }
  }

  static bool _signedUp() {
    try {
      return UserRepository.instance.isOnboarded;
    } catch (_) {
      return false; // nobody's boxes are open
    }
  }

  /// Audit H9 · If the user is PRO and the current Phase has expired,
  /// auto-generate the next Phase (N+1). Delegates to the shared
  /// [advanceProPhaseIfExpired] (also used by the Home/Train
  /// `PhaseGeneratingCard` retry CTA), so both surfaces run one code path.
  /// Fire-and-forget: a failure is recorded via telemetry, never surfaced or
  /// swallowed (REG-1 a4e2d9 — a swallowed `debugPrint` used to hide the
  /// failure that stranded a PRO on the free PlanExpiredCard).
  Future<void> _autoGenerateNextPhaseForPro() async {
    try {
      await (_lateInitDisabled
          ? advanceProPhaseIfExpired(ref)
          : advanceProPhaseIfExpiredIn(_container));
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'splash_auto_advance_phase'));
    }
  }

  void _navigateNext() {
    if (!mounted) return;

    // Where to go is `SplashScreen.destinationFor` (pure, tested):
    //  - Password recovery flow — the reset screen instead of the normal
    //    post-auth gate. Set by main() via URL fragment capture before
    //    runApp(); `next` never overrides it.
    //  - Not authenticated — /sign-in.
    //  - Authenticated user — RestoringScreen is the canonical post-auth
    //    gate (introduced in Test #4 / Q1). It owns the cloud profile
    //    lookup, the onboarding-completion check, the Plan A self-heal
    //    reconciliation (relocated from splash during the merge), and
    //    the restore-from-cloud kickoff. Splash just routes there, and keeps
    //    `/admin` from a cold-load `/splash?next=%2Fadmin` (OI-545).
    final destination = SplashScreen.destinationFor(
      isRecovery: AppRouter.isPasswordRecovery,
      isAuthenticated: SupabaseService.instance.isAuthenticated,
      next: widget.next,
    );
    // OI-563: the late tail reads this to tell a user on the gate path from
    // one parked elsewhere. `/restoring?next=%2Fadmin` is the gate too.
    _routedToGate = destination.startsWith('/restoring');
    if (_routedToGate != true) {
      _read(syncServiceProvider).launchReload.withdraw();
    }
    context.go(destination);
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _dotController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Full bleed splash image
          FadeTransition(
            opacity: _logoFade,
            child: Image.asset(
              'assets/avya_logo.png',
              fit: BoxFit.cover,
            ),
          ),
          // 3-dot loader pinned to bottom center
          Positioned(
            bottom: 60,
            left: 0,
            right: 0,
            child: FadeTransition(
              opacity: _taglineFade,
              child: Center(child: _buildDotLoader()),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDotLoader() {
    return AnimatedBuilder(
      animation: _dotController,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (index) {
            // Stagger each dot by ~167ms (0.167 of 1200ms cycle)
            final phase = (_dotController.value + index * 0.167) % 1.0;
            // Smooth sine pulse: opacity ranges from 0.3 to 1.0
            final opacity =
                0.3 + 0.7 * ((math.sin(2 * math.pi * phase - math.pi / 2) + 1) / 2);
            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: opacity),
                shape: BoxShape.circle,
              ),
            );
          }),
        );
      },
    );
  }
}
