import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/provider_retry.dart';
import 'package:icanbefitter/core/services/guarded_box.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/core/services/razorpay_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/core/router/app_router.dart';
import 'package:icanbefitter/core/services/telemetry/telemetry_batching_start.dart';
import 'package:icanbefitter/core/services/usage_counter_service.dart';
import 'package:icanbefitter/core/utils/password_recovery_detector.dart';
import 'package:icanbefitter/core/utils/confirm_link_detector.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app.dart';

/// Default entry point.
/// Run with: flutter run --dart-define-from-file=.env --flavor dev
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Environment variables are now injected at build time via
  // --dart-define-from-file=.env (never bundled in the APK).

  // 0. Firebase + Crashlytics — initialized FIRST so any subsequent
  //    crash during startup is captured. Guarded so unit tests and
  //    local dev without google-services.json don't blow up.
  // Crashlytics has no web binding — a null-check inside the plugin crashed
  // boot on web (Obs#2, 2026-06-13: "[main] Firebase/Crashlytics init failed:
  // Null check operator used on a null value"). Guard the whole init by
  // platform; the Android/iOS path (init + FlutterError/PlatformDispatcher
  // fatal routing) is unchanged.
  if (!kIsWeb) {
    try {
      await Firebase.initializeApp();
      // Route uncaught framework errors → Crashlytics fatal.
      FlutterError.onError =
          FirebaseCrashlytics.instance.recordFlutterFatalError;
      // Route uncaught async platform errors → Crashlytics fatal.
      PlatformDispatcher.instance.onError = (error, stack) {
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true;
      };
      // Disable collection in debug to avoid spamming dashboard during dev.
      await FirebaseCrashlytics.instance
          .setCrashlyticsCollectionEnabled(!kDebugMode);
    } catch (e) {
      debugPrint('[main] Firebase/Crashlytics init failed: $e');
    }
  }

  // 1. Initialize Hive — registers adapters and opens all 10 boxes.
  //    Must complete before runApp() so Riverpod providers can read boxes.
  await HiveService.instance.init();

  // Telemetry rows are queued in Hive and sent in batches from here on.
  startTelemetryBatching();

  // coach_memory backfill RELOCATED to restoring_screen (Obs#3, dc52a4 class):
  // it touches the user-scoped coachBox/userBox and MUST run AFTER
  // HiveUserSession.openForUser — here at boot it raced the session open and
  // threw "HiveUserSession not opened — cannot wrap user-scoped box coachBox"
  // every launch (silent fail). Now in restoring_screen._ensureOwnershipBeforeHome
  // + _healAfterRestoreInBackground, after openForUser.

  // 1a. Atomic-logout recovery (F16). If a previous session was killed
  //     mid-logout, finish the wipe before anything else reads Hive.
  try {
    final flag =
        HiveService.instance.configBox.get('logout_in_progress') as bool?;
    if (flag == true) {
      debugPrint('[main] detected interrupted logout — completing clearAllData');
      await UserRepository.instance.clearAllData();
      // clearAllData also wipes configBox, so the flag is gone implicitly.
    }
  } catch (e) {
    debugPrint('[main] atomic-logout recovery failed: $e');
  }

  // 2. Usage-counter reset. NO session is open yet, so this call returns at
  //    once (a4d71c): the daily reset of a user's counters runs from the day
  //    rollover once the session opens (restoring screen / app resume). Kept as
  //    a harmless no-op; it must never stamp the shared configBox again.
  await UsageCounterService.instance.checkAndResetCounters();

  // 3. Initialize Razorpay checkout handler (no-op on web).
  RazorpayService.instance.initialize();

  // 4. Register SyncQueue op executors. Registration is unconditional; the queue itself is gated by
  //    sync_reliability_v1 feature flag is on. Must run AFTER Hive init
  //    (queue persists to syncBox). Queue drain is deferred to the
  //    splash screen, which waits for Supabase auth before firing.
  SyncService.instance.initQueue();

  // Supabase, SeedService, and OneSignal are deferred to SplashScreen
  // so the UI appears immediately instead of after a 30-50s black screen.

  // 5. Password recovery: capture the URL BEFORE GoRouter initializes.
  //    GoRouter's `initialLocation: '/splash'` calls history.replaceState
  //    during widget-tree bootstrap, which strips the browser hash. If we
  //    wait until SplashScreen._runDeferredInit, the fragment is already
  //    gone and Supabase won't auto-detect the recovery tokens either.
  //    (Bug: b49ed15b implementation missed this timing; fixed in 3e7090f2.)
  //    Detects BOTH the legacy implicit-flow fragment shape and the PKCE
  //    `?code=` query-param shape supabase_flutter now defaults to (9f5c41
  //    only covered the fragment shape — the `code` param was still missed).
  if (kIsWeb) {
    try {
      final result = PasswordRecoveryDetector.detect(Uri.base);
      if (result.isRecovery) {
        AppRouter.isPasswordRecovery = true;
        AppRouter.recoveryAccessToken = result.accessToken;
        AppRouter.recoveryRefreshToken = result.refreshToken;
      }
    } catch (_) {
      // Non-web or Uri parsing failure — no recovery detection needed.
    }
  }

  // 6. Signup-confirmation token: same timing requirement as password
  //    recovery above — capture BEFORE GoRouter's initialLocation navigation
  //    can touch the URL. Live-verified 2026-09-23 (diagnose f92d17):
  //    Vercel's `/confirm` redirect puts the forwarded `token_hash` in the
  //    document's own query string, one component before the `#`, which
  //    HashUrlStrategy/GoRouter never reads — so `state.uri.queryParameters`
  //    inside the `/confirm` GoRoute is empty on every real request. This
  //    stash is the fallback `AppRouter.pendingConfirmTokenHash` reads.
  if (kIsWeb) {
    try {
      AppRouter.pendingConfirmTokenHash = ConfirmLinkDetector.detect(Uri.base);
    } catch (_) {
      // Non-web or Uri parsing failure — no confirm-link detection needed.
    }
  }

  // CC BY-SA 4.0 requires attribution to reach the RECIPIENT of the work. The
  // exercise plate artwork is adapted from workout-guide (Bryl Lim), itself
  // traced from Everkinetic. A repo-side ATTRIBUTION.md ships nothing to a
  // user; registering here feeds Flutter's own showLicensePage, which the
  // Profile tab opens.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      const ['Exercise plate artwork'],
      await rootBundle
          .loadString('assets/exercise_plates/LICENSE-CC-BY-SA-4.0.txt'),
    );
    // The OFL asks for its text beside the fonts.
    for (final (family, file) in const [
      ('DM Sans', 'DMSans'),
      ('Fraunces', 'Fraunces'),
      ('JetBrains Mono', 'JetBrainsMono'),
    ]) {
      yield LicenseEntryWithLineBreaks(
        ['$family (font)'],
        await rootBundle.loadString('assets/fonts/OFL-$file.txt'),
      );
    }
  });

  await runZonedGuarded(
    () async {
      runApp(
        const ProviderScope(
          retry: appProviderRetry,
          child: ICanBeFitterApp(),
        ),
      );
    },
    (error, stack) async {
      if (error is HiveOwnershipException) {
        debugPrint('[main] HiveOwnershipException caught: $error');
        try {
          await Hive.box(HiveService.configBoxName).put(
            'session_expired_flag',
            DateTime.now().toIso8601String(),
          );
        } catch (e) {
          debugPrint('[main] write session_expired_flag failed: $e');
        }
        try {
          await UserRepository.instance.clearAllData();
        } catch (e) {
          debugPrint('[main] clearAllData on ownership-exception failed: $e');
        }
        try {
          await HiveUserSession.deleteAllFilesForCurrentUser();
        } catch (e) {
          debugPrint(
            '[main] deleteAllFilesForCurrentUser on ownership-exception failed: $e',
          );
        }
        try {
          await Supabase.instance.client.auth.signOut();
        } catch (e) {
          debugPrint('[main] signOut on ownership-exception failed: $e');
        }
        // OI-51 round 1: this path ends a session without going through
        // AuthNotifier.signOut, so it never released the device's OneSignal /
        // Crashlytics bindings. It fires exactly when the cross-account guard
        // trips -- the one moment the device is most likely to be carrying a
        // stale identity. Internally per-step try/caught, so safe in a zone
        // handler.
        await releaseDeviceSessionIdentity();
        // Router auth listener will redirect to /sign-in on signOut.
        // No need to push a route manually.
        return;
      }
      // Re-raise non-ownership errors.
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
    },
  );
}
