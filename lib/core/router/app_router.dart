import 'package:flutter/foundation.dart'
    show kDebugMode, kIsWeb, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/tab_navigator_keys.dart';
import 'package:icanbefitter/core/router/tab_reset.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/features/auth/screens/splash_screen.dart';
import 'package:icanbefitter/features/auth/screens/sign_in_screen.dart';
import 'package:icanbefitter/features/auth/screens/reset_password_screen.dart';
import 'package:icanbefitter/features/auth/screens/confirm_email_screen.dart';
import 'package:icanbefitter/features/auth/screens/restoring_screen.dart';
import 'package:icanbefitter/features/onboarding/screens/mission_brief_screen.dart';
import 'package:icanbefitter/features/onboarding/screens/onboarding_chat_screen.dart';
import 'package:icanbefitter/features/onboarding/screens/welcome_screen.dart';
import 'package:icanbefitter/features/onboarding/screens/goal_screen.dart';
import 'package:icanbefitter/features/onboarding/screens/identity_screen.dart';
import 'package:icanbefitter/features/onboarding/screens/stats_screen.dart';
import 'package:icanbefitter/features/onboarding/screens/details_screen.dart';
import 'package:icanbefitter/features/onboarding/screens/plan_screen.dart';
import 'package:icanbefitter/features/home/screens/home_screen.dart';
import 'package:icanbefitter/features/train/screens/train/screen.dart';
import 'package:icanbefitter/features/train/screens/active_workout/screen.dart';
import 'package:icanbefitter/features/train/screens/template_builder_screen.dart';
import 'package:icanbefitter/features/train/screens/graduation_screen.dart';
import 'package:icanbefitter/features/train/screens/phase_roadmap_screen.dart';
import 'package:icanbefitter/features/train/screens/preview_workout_screen.dart';
import 'package:icanbefitter/features/nutrition/screens/nutrition_screen.dart';
import 'package:icanbefitter/features/nutrition/screens/diet_plan_route.dart';
import 'package:icanbefitter/features/nutrition/screens/nutrition_history_screen.dart';
import 'package:icanbefitter/features/ai_coach/screens/ai_coach/screen.dart';
import 'package:icanbefitter/features/profile/screens/profile/screen.dart';
import 'package:icanbefitter/features/profile/screens/edit_profile_screen.dart';
import 'package:icanbefitter/features/profile/screens/progress_review_list_screen.dart';
import 'package:icanbefitter/features/profile/screens/progress_review_screen.dart';
import 'package:icanbefitter/features/profile/screens/rank_ladder_screen.dart';
import 'package:icanbefitter/features/profile/screens/submissions_screen.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/features/profile/screens/captains_log_screen.dart';
import 'package:icanbefitter/features/profile/screens/progress_comparison_screen.dart';
import 'package:icanbefitter/features/profile/screens/progress_photos_screen.dart';
import 'package:icanbefitter/features/profile/screens/saved_coach_photos_screen.dart';
import 'package:icanbefitter/features/profile/screens/user_photos_screen.dart';
import 'package:icanbefitter/features/profile/screens/reports_screen.dart';
import 'package:icanbefitter/features/profile/screens/week_recap_screen.dart';
import 'package:icanbefitter/features/profile/screens/settings_screen.dart';
import 'package:icanbefitter/features/profile/screens/notifications_screen.dart';
import 'package:icanbefitter/features/profile/screens/notification_settings_screen.dart';
import 'package:icanbefitter/features/profile/screens/delete_account_screen.dart';
import 'package:icanbefitter/features/onboarding/screens/plan_generation_screen.dart';
import 'package:icanbefitter/shared/repositories/plan_generator.dart';
import 'package:icanbefitter/features/dev/dev_panel_screen.dart';
import 'package:icanbefitter/features/admin/screens/admin_dashboard_screen.dart';
import 'package:icanbefitter/core/router/open_on_tabs.dart';
import 'package:icanbefitter/core/router/push_tap.dart';
import 'package:icanbefitter/core/router/root_navigator_key.dart';
import 'package:icanbefitter/core/utils/text_room.dart';
import 'package:icanbefitter/shared/widgets/web_update_bar.dart';

/// GoRouter configuration with auth redirect logic.
///
/// Redirect rules:
///   - No session -> /sign-in
///   - Not onboarded -> /onboarding
///   - Else -> /home (main shell with 5 tabs)
///
/// Uses StatefulShellRoute for the 5-tab bottom navigation.
class AppRouter {
  AppRouter._();

  /// Global navigator key — exposed for RazorpayService to show snackbars
  /// and invalidate providers after async payment callbacks.
  /// The object lives in `root_navigator_key.dart` so a non-router file can
  /// reach the root context without importing every screen.
  static final GlobalKey<NavigatorState> navigatorKey = rootNavigatorKey;

  /// One navigator per tab, so a tab tap can close what is open on it.
  static final List<GlobalKey<NavigatorState>> tabNavigatorKeys =
      appTabNavigatorKeys;

  /// Set by [main] when the URL hash contains `type=recovery`
  /// (password reset from email link). [ResetPasswordScreen] reads this
  /// to verify the user arrived through a legitimate recovery flow.
  /// Captured in [main] BEFORE [GoRouter] initializes so the fragment
  /// is intact (fix: timing hole where [GoRouter]'s `initialLocation`
  /// clears the hash via `history.replaceState` before any widget mounts).
  static bool isPasswordRecovery = false;

  /// Stashed `access_token` from the password-recovery URL fragment.
  /// Captured alongside [isPasswordRecovery] in [main]; used by
  /// [SplashScreen] to manually set the Supabase recovery session.
  static String? recoveryAccessToken;

  /// Stashed `refresh_token` from the password-recovery URL fragment.
  static String? recoveryRefreshToken;

  /// Stashed `token_hash` from a signup-confirmation link, captured via
  /// [ConfirmLinkDetector] in [main] before GoRouter initializes — same
  /// timing reasoning as [recoveryAccessToken] above. Live-verified
  /// 2026-09-23 (diagnose f92d17): Vercel's `/confirm` redirect puts the
  /// forwarded `token_hash` in the document's own query string, ONE
  /// component before the `#`, which HashUrlStrategy/GoRouter never reads —
  /// `state.uri.queryParameters['token_hash']` in the `/confirm` GoRoute
  /// below is empty on every real request. This is the fallback source.
  ///
  /// UNLIKE [recoveryAccessToken]/[recoveryRefreshToken] (which are
  /// protected from stale reuse by [isPasswordRecovery] being explicitly
  /// reset `false` after use — see [ResetPasswordScreen]), this field has
  /// no such gate: `state.uri.queryParameters['token_hash']` is ALWAYS
  /// empty under HashUrlStrategy, so leaving this un-cleared would make
  /// EVERY re-render of `/confirm` for the rest of the page's lifetime
  /// silently re-supply the same already-consumed/expired token. Cleared
  /// by [ConfirmEmailScreen] immediately once verification actually
  /// starts for it (round-1 plan-review Finding 1).
  static String? pendingConfirmTokenHash;

  static final GoRouter router = GoRouter(
    navigatorKey: navigatorKey,
    initialLocation: '/splash',
    debugLogDiagnostics: true,
    redirect: _authRedirect,
    routes: [
      // ── Splash ──────────────────────────────────────────
      GoRoute(
        path: '/splash',
        name: 'splash',
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: SplashScreen(next: state.uri.queryParameters['next']),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
          transitionDuration: const Duration(milliseconds: 300),
        ),
      ),

      // ── Auth routes ───────────────────────────────────────
      GoRoute(
        path: '/sign-in',
        name: 'signIn',
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const SignInScreen(),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
          transitionDuration: const Duration(milliseconds: 300),
        ),
      ),

      // ── Password reset route — reachable from email link ─────────
      // SplashScreen routes here when the URL hash contains a recovery
      // token. Handles: new password + confirm → auth.updateUser.
      // Exempt from _authRedirect so it works without a session.
      GoRoute(
        path: '/reset',
        name: 'resetPassword',
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const ResetPasswordScreen(),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
          transitionDuration: const Duration(milliseconds: 300),
        ),
      ),

      // Signup-confirmation link (`/confirm?token_hash=...`) — the "Confirm
      // signup" Supabase email template points here instead of Supabase's
      // own domain, so Android App Links can claim it. No session exists
      // yet; exempt from _authRedirect below, same as /reset.
      GoRoute(
        path: '/confirm',
        name: 'confirmEmail',
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: ConfirmEmailScreen(
            tokenHash: state.uri.queryParameters['token_hash'] ??
                pendingConfirmTokenHash,
          ),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
          transitionDuration: const Duration(milliseconds: 300),
        ),
      ),

      // ── Post-auth gate — Q1 decision tree ─────────────────────
      // Shown immediately after sign-in success. Parallel: profile lookup
      // + restoreFromCloud. Branches to /home, resume-onboarding, or
      // /onboarding/mission-brief depending on user state.
      GoRoute(
        path: '/restoring',
        name: 'restoring',
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          // `next` carries an allowlisted post-restore destination (e.g. /admin
          // on a cold-tab bookmark) so RestoringScreen returns there instead of
          // always /home. RestoringScreen.resolveRestoreDestination guards it.
          child: RestoringScreen(next: state.uri.queryParameters['next']),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
          transitionDuration: const Duration(milliseconds: 300),
        ),
      ),

      // ── Mission Brief — new-user entry point (no Supabase row yet) ─
      // Reached when RestoringScreen finds no user_profile row. Must
      // appear BEFORE any `/onboarding/:step` route so GoRouter matches
      // this exact path first.
      GoRoute(
        path: '/onboarding/mission-brief',
        name: 'missionBrief',
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const MissionBriefScreen(),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
          transitionDuration: const Duration(milliseconds: 300),
        ),
      ),

      GoRoute(
        path: '/avya/promise',
        name: 'avyaPromise',
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const MissionBriefScreen(readOnly: true),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
          transitionDuration: const Duration(milliseconds: 300),
        ),
      ),

      GoRoute(
        path: '/onboarding',
        name: 'onboarding',
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const WelcomeScreen(),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
          transitionDuration: const Duration(milliseconds: 300),
        ),
      ),
      // Identity — NEW step 01 · 05, collects full_name + date_of_birth
      // + sex. Moved sex out of Stats, replaced age input with DOB, added
      // name capture (previously extracted from email prefix at commit
      // time).
      GoRoute(
        path: '/onboarding/identity',
        name: 'onboardingIdentity',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>? ?? const {};
          return CustomTransitionPage(
            key: state.pageKey,
            child: IdentityScreen(initial: Map<String, dynamic>.from(extra)),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
              return FadeTransition(opacity: animation, child: child);
            },
            transitionDuration: const Duration(milliseconds: 300),
          );
        },
      ),
      GoRoute(
        path: '/onboarding/goal',
        name: 'onboardingGoal',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>? ?? const {};
          return CustomTransitionPage(
            key: state.pageKey,
            child: GoalScreen(
              initialGoal: extra['goal'] as String?,
              identity: Map<String, dynamic>.from(extra),
            ),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
              return FadeTransition(opacity: animation, child: child);
            },
            transitionDuration: const Duration(milliseconds: 300),
          );
        },
      ),
      GoRoute(
        path: '/onboarding/stats',
        name: 'onboardingStats',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>? ?? const {};
          final goal = extra['goal'] as String? ?? 'build_muscle';
          return CustomTransitionPage(
            key: state.pageKey,
            child: StatsScreen(
              goal: goal,
              initial: Map<String, dynamic>.from(extra),
            ),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
              return FadeTransition(opacity: animation, child: child);
            },
            transitionDuration: const Duration(milliseconds: 300),
          );
        },
      ),
      // AI.2 — Details screen collects fitness_experience, pace_preference,
      // days_per_week, equipment_access (4 high-leverage fields the
      // handoff's 4-screen flow previously inferred or hardcoded).
      GoRoute(
        path: '/onboarding/details',
        name: 'onboardingDetails',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>? ?? const {};
          return CustomTransitionPage(
            key: state.pageKey,
            child: DetailsScreen(data: Map<String, dynamic>.from(extra)),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
              return FadeTransition(opacity: animation, child: child);
            },
            transitionDuration: const Duration(milliseconds: 300),
          );
        },
      ),
      GoRoute(
        path: '/onboarding/plan',
        name: 'onboardingPlan',
        pageBuilder: (context, state) {
          final extra = state.extra as Map<String, dynamic>? ?? const {};
          return CustomTransitionPage(
            key: state.pageKey,
            child: PlanScreen(data: Map<String, dynamic>.from(extra)),
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
              return FadeTransition(opacity: animation, child: child);
            },
            transitionDuration: const Duration(milliseconds: 300),
          );
        },
      ),
      // Legacy chat-based onboarding — retained behind /onboarding/chat as
      // a fallback while the 4-step stepped flow (welcome → goal → stats
      // → plan) rolls out via PRs Y–AB. Remove once the new flow ships
      // on all environments.
      GoRoute(
        path: '/onboarding/chat',
        name: 'onboardingChat',
        pageBuilder: (context, state) => CustomTransitionPage(
          key: state.pageKey,
          child: const OnboardingChatScreen(),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(opacity: animation, child: child);
          },
          transitionDuration: const Duration(milliseconds: 300),
        ),
      ),
      GoRoute(
        path: '/plan-generation',
        name: 'planGeneration',
        builder: (context, state) {
          final extra = state.extra as Map<String, dynamic>? ?? {};
          return PlanGenerationScreen(
            phase: extra['phase'] as Phase?,
            daysPerWeek: extra['daysPerWeek'] as int? ?? 4,
            dailyCalories: extra['dailyCalories'] as int? ?? 2400,
            proteinGrams: extra['proteinGrams'] as int? ?? 184,
          );
        },
      ),

      // ── Retired: Captain's induction + muster ────────────────────────────
      // onboarding-fuse-commit (2026-11-14): the pledge and I COMMIT moved
      // onto the Plan screen and the muster question was dropped. The paths
      // stay as redirects so an old bookmark or a tester's reload lands on
      // Home. go_router runs the TOP-LEVEL redirect first, so a signed-out
      // or un-onboarded user is still sent to sign-in / onboarding.
      GoRoute(
        path: '/coach/induction',
        redirect: (context, state) => '/home',
      ),
      GoRoute(
        path: '/coach/muster',
        redirect: (context, state) => '/home',
      ),

      // ── Dev panel (DEBUG ONLY) — time-travel + rank inspection ───────────
      // Registered only in debug builds; never reachable in release.
      // Audit 2026-05-29 Phase B3.
      if (kDebugMode)
        GoRoute(
          path: '/dev',
          name: 'devPanel',
          builder: (context, state) => const DevPanelScreen(),
        ),

      // ── Founder-only admin dashboard — reachable in PRODUCTION, web only ──
      // Unlike /dev (kDebugMode-gated, compiled out of release), this route
      // is registered unconditionally so it's live on app.icanbefitter.com.
      // No bottom-nav entry, no in-app link anywhere. Real access control is
      // server-side (admin-dashboard-data's ADMIN_USER_IDS allowlist) — the
      // _authRedirect kIsWeb check below is a client-side platform guard
      // only, closing off the (unlikely but not worth relying on "unlikely")
      // path where this URL is somehow reached on the Android build.
      GoRoute(
        path: '/admin',
        name: 'admin',
        builder: (context, state) => const AdminDashboardScreen(),
      ),

      // ── Main shell with 5 tabs ────────────────────────────
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return PushTapOpener(
            shell: navigationShell,
            child: MainShell(navigationShell: navigationShell),
          );
        },
        branches: [
          // Tab 0: Home
          StatefulShellBranch(
            navigatorKey: tabNavigatorKeys[0],
            observers: [TabActivityObserver()],
            routes: [
              GoRoute(
                path: '/home',
                name: 'home',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),

          // Tab 1: Train
          StatefulShellBranch(
            navigatorKey: tabNavigatorKeys[1],
            observers: [TabActivityObserver()],
            routes: [
              GoRoute(
                path: '/train',
                name: 'train',
                builder: (context, state) => const TrainScreen(),
                routes: [
                  GoRoute(
                    path: 'active-workout',
                    name: 'activeWorkout',
                    builder: (context, state) =>
                        const ActiveWorkoutScreen(),
                  ),
                  GoRoute(
                    path: 'template-builder',
                    name: 'templateBuilder',
                    builder: (context, state) {
                      final extra = state.extra;
                      return TemplateBuilderScreen(
                        editData: extra is Map<String, dynamic> ? extra : null,
                      );
                    },
                  ),
                  GoRoute(
                    path: 'graduation',
                    name: 'graduation',
                    builder: (context, state) =>
                        const GraduationScreen(),
                  ),
                  GoRoute(
                    path: 'roadmap',
                    name: 'phaseRoadmap',
                    builder: (context, state) =>
                        ViewOnlyRoute(child: const PhaseRoadmapScreen()),
                  ),
                  GoRoute(
                    path: 'preview',
                    name: 'previewWorkout',
                    builder: (context, state) {
                      final phase =
                          state.uri.queryParameters['phase'] ?? 'I';
                      final week = int.tryParse(
                              state.uri.queryParameters['week'] ?? '') ??
                          1;
                      final day = int.tryParse(
                              state.uri.queryParameters['day'] ?? '') ??
                          1;
                      return ViewOnlyRoute(child: PreviewWorkoutScreen(
                        phaseNumber: phase,
                        week: week,
                        day: day,
                      ));
                    },
                  ),
                ],
              ),
            ],
          ),

          // Tab 2: Nutrition
          StatefulShellBranch(
            navigatorKey: tabNavigatorKeys[2],
            observers: [TabActivityObserver()],
            routes: [
              GoRoute(
                path: '/nutrition',
                name: 'nutrition',
                builder: (context, state) => const NutritionScreen(),
                routes: [
                  GoRoute(
                    path: 'diet-plan',
                    name: 'dietPlan',
                    builder: dietPlanRoute,
                  ),
                  GoRoute(
                    path: 'history',
                    name: 'nutritionHistory',
                    builder: (context, state) => ViewOnlyRoute(child: const NutritionHistoryScreen()),
                  ),
                ],
              ),
            ],
          ),

          // Tab 3: AI Coach
          StatefulShellBranch(
            navigatorKey: tabNavigatorKeys[3],
            observers: [TabActivityObserver()],
            routes: [
              GoRoute(
                path: '/ai-coach',
                name: 'aiCoach',
                builder: (context, state) => const AiCoachScreen(),
              ),
            ],
          ),

          // Tab 4: Profile
          StatefulShellBranch(
            navigatorKey: tabNavigatorKeys[4],
            observers: [TabActivityObserver()],
            routes: [
              GoRoute(
                path: '/profile',
                name: 'profile',
                builder: (context, state) => const ProfileScreen(),
                routes: [
                  GoRoute(
                    path: 'edit',
                    name: 'editProfile',
                    builder: (context, state) =>
                        const EditProfileScreen(),
                  ),
                  GoRoute(
                    path: 'reports',
                    name: 'reports',
                    builder: (context, state) => ViewOnlyRoute(child: const ReportsScreen()),
                  ),
                  GoRoute(
                    path: 'recap',
                    name: 'recap',
                    builder: (context, state) => ViewOnlyRoute(child: const WeekRecapScreen()),
                  ),
                  // Hub behind the single Profile "Photos" row; pushes to
                  // progress-photos / saved-coach-photos below.
                  GoRoute(
                    path: 'photos',
                    name: 'userPhotos',
                    builder: (context, state) => ViewOnlyRoute(child: const UserPhotosScreen()),
                  ),
                  GoRoute(
                    path: 'progress-photos',
                    name: 'progressPhotos',
                    builder: (context, state) => const ProgressPhotosScreen(),
                  ),
                  // Unit 8 (coach-media-consent, OI-25) — photos the user
                  // chose to save from AI Coach chat via the consent chip.
                  GoRoute(
                    path: 'saved-coach-photos',
                    name: 'savedCoachPhotos',
                    builder: (context, state) =>
                        ViewOnlyRoute(child: const SavedCoachPhotosScreen()),
                  ),
                  GoRoute(
                    // APK Test #6 / Plan F-11 — Progress Comparison row in
                    // REPORTS lists baseline + promotion + manual snapshots
                    // and renders diffs in a bottom sheet.
                    path: 'progress-comparison',
                    name: 'progressComparison',
                    builder: (context, state) =>
                        ViewOnlyRoute(child: const ProgressComparisonScreen()),
                  ),
                  GoRoute(
                    // AS2b1 (OI-299).
                    path: 'captains-log',
                    name: 'captainsLog',
                    builder: (context, state) => ViewOnlyRoute(child: const CaptainsLogScreen()),
                    routes: [
                      GoRoute(
                        // AS6e-1d (OI-300); a part of the log since 2026-12-28.
                        path: 'progress-review',
                        name: 'progressReview',
                        builder: (context, state) => ViewOnlyRoute(child: const ProgressReviewScreen()),
                        routes: [
                          GoRoute(
                            // AS6e-2a (OI-300).
                            path: 'all',
                            name: 'progressReviewList',
                            builder: (context, state) =>
                                ViewOnlyRoute(child: const ProgressReviewListScreen()),
                          ),
                        ],
                      ),
                    ],
                  ),
                  // Where the review stood until 2026-12-28; a reload or a
                  // bookmark of the web app may still ask for it.
                  for (final old in const ['progress-review', 'progress-review/all'])
                    GoRoute(
                      path: old,
                      redirect: (context, state) => '/profile/captains-log/$old',
                    ),
                  // audit-2026-05-16 E.8 — legacy `/profile/my-submissions`
                  // route + `MySubmissionsScreen` widget deleted. The
                  // canonical `/profile/submissions` (tabbed unified screen)
                  // shipped in Test #1 / S1 batch 2026-04-24; zero deep-link
                  // hits recorded against the legacy route in `client_errors`
                  // over 3 weeks. Founder approved deletion via Phase D
                  // NEEDS_DECISION 2 Option A.
                  GoRoute(
                    path: 'submissions',
                    name: 'submissions',
                    builder: (context, state) => const SubmissionsScreen(),
                  ),
                  GoRoute(
                    // Test #10 obs 2 — Lifetime ladder full screen.
                    // Reachable from RankServiceRecordSheet's footer
                    // link (which replaced the old VIEW FULL ROADMAP →
                    // /train/roadmap entry — the train roadmap stays
                    // accessible from the Train tab).
                    path: 'rank-ladder',
                    name: 'rankLadder',
                    builder: (context, state) => ViewOnlyRoute(child: const RankLadderScreen()),
                  ),
                  GoRoute(
                    path: 'settings',
                    name: 'settings',
                    builder: (context, state) => const SettingsScreen(),
                  ),
                  GoRoute(
                    path: 'notifications',
                    name: 'notificationsInbox',
                    builder: (context, state) => ViewOnlyRoute(child: const NotificationsScreen()),
                  ),
                  GoRoute(
                    path: 'notification-settings',
                    name: 'notificationSettings',
                    builder: (context, state) {
                      final extra =
                          state.extra as Map<String, dynamic>? ?? {};
                      return NotificationSettingsScreen(
                        notifPrefs: extra['notifPrefs'] as Map<String, dynamic>? ?? {},
                        isPro: extra['isPro'] as bool? ?? false,
                        onProLockedTap:
                            extra['onProLockedTap'] as ValueChanged<String>?,
                        onSave: extra['onSave'] as ValueChanged<Map<String, dynamic>>? ??
                            (_) {},
                      );
                    },
                  ),
                  GoRoute(
                    // DPDP hard-delete flow — 2-step confirm screen.
                    // Replaces the legacy soft-delete AlertDialog.
                    // Spec: docs/superpowers/plans/2026-05-04-apk-test-11-plan.md § Task 8.2
                    path: 'delete-account',
                    name: 'deleteAccount',
                    builder: (context, state) =>
                        const DeleteAccountScreen(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );

  /// "Is the Hive session usable for the redirect decision tree": the owner is
  /// set, OR a sign-out wipe is running (owner already cleared first, OI-526
  /// gap 1). During the wipe the session gate must NOT send the signing-out
  /// user to `/restoring` (which calls `openForUser`); `postSessionRedirect`
  /// decides instead. Pure so its truth table is testable; the call site in
  /// `_authRedirect` is a one-line presence pin.
  static bool ownerOpenForGate({
    required bool owner,
    required bool sessionWipeRunning,
  }) =>
      owner || sessionWipeRunning;

  /// FIX-1 Part B (e2e-2026-06-21) — pure predicate for the session-open
  /// routing guard, extracted so its truth table is unit-testable without a
  /// live Supabase / Hive / BuildContext. Returns true when an authenticated
  /// user has reached a session-gated route before `HiveUserSession.openForUser`
  /// has run (Hive owner still null) and we must route through /restoring to
  /// open the session first. Onboarding is exempt because it opens the session
  /// itself: `completeOnboarding()` awaits
  /// `HiveUserSession.ensureOpenedForCurrentSession()` before its first
  /// user-scoped Hive write (Unit 1, diagnose d4e8a2). Do NOT weaken that
  /// guard on the assumption this route gates for it — it does not.
  @visibleForTesting
  static bool shouldGateOnSessionOpen({
    required bool isInitialized,
    required bool isAuthenticated,
    required bool ownerOpen,
    required bool isOnOnboarding,
  }) {
    if (!isInitialized || !isAuthenticated) return false;
    if (ownerOpen) return false;
    if (isOnOnboarding) return false;
    return true;
  }

  /// The `/restoring` redirect target for a session-gated cold load (b3f9a1).
  /// Threads an allowlisted post-restore destination as a `next` query param
  /// so a fresh-tab bookmark of `/admin` returns to the dashboard instead of
  /// the default `/home`; every other gated route gets the bare `/restoring`.
  /// Pure + unit-tested (restoring_next_destination_test.dart): the `%2Fadmin`
  /// encoding MUST round-trip back to `/admin` so
  /// `RestoringScreen.resolveRestoreDestination` allowlists it — the writer
  /// (this) and reader (that) are pinned together to prevent encoding drift.
  ///
  /// NOT `@visibleForTesting` since OI-545: `SplashScreen.destinationFor`
  /// (another library) calls it in production, and an annotated cross-library
  /// call is an analyzer warning that aborts the push.
  static String restoringRedirectFor(String matchedLocation) =>
      matchedLocation == '/admin' ? '/restoring?next=%2Fadmin' : '/restoring';

  /// OI-545 kill switch, read by [_authRedirect]: TRUE (the fix is enabled)
  /// unless `configBox['disable_cold_start_via_splash']` is a stored `true`.
  /// Any throw or missing box also means enabled, the safe direction: with
  /// the fix off, a cold load on an inner address reads "signed out" because
  /// nothing started Supabase. Mirrors [_signOutGuardEnabled]. Device-local,
  /// no field lever (OI-95); removal OI-561.
  @visibleForTesting
  static bool get coldStartViaSplashEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_cold_start_via_splash') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// Test seam for the web-only `/admin` branch (`kIsWeb` is false in a VM).
  /// Null in production.
  @visibleForTesting
  static bool? debugIsWebForTests;

  /// OI-545 (diagnose in `docs/diagnoses/`): a web load or refresh on an inner
  /// address (`/#/home`, `/#/restoring`, ...) never visits the splash, and the
  /// splash plus `AuthNotifier.ensureSupabaseReady` are the only things that
  /// start Supabase, so `SupabaseService.isAuthenticated` reads false and a
  /// saved sign-in lands on `/sign-in`. Returns `/splash` (and
  /// `/splash?next=%2Fadmin` for `/admin`, the one destination kept, same
  /// allowlist as [restoringRedirectFor]) while nobody has started the client,
  /// else null.
  ///
  /// The ONE decider; it carries NO exempt list. `/splash`, `/reset` and
  /// `/confirm` are exempt because [_authRedirect] returns for them BEFORE it
  /// calls this (`/confirm` starts the client itself and a redirect would drop
  /// its `token_hash`). A legitimate arrival at `/restoring` or `/sign-in`
  /// always has [SupabaseService.initStarted] true (the splash, or
  /// `ensureSupabaseReady`, started it), so those need no exemption and a cold
  /// `/restoring` is covered. No loop: the splash starts the client
  /// synchronously, so `initStarted` is true before it can navigate, whether
  /// the start succeeds, fails or hangs.
  @visibleForTesting
  static String? coldStartRedirectFor({
    required String matchedLocation,
    required bool hiveReady,
    required bool initStarted,
    required bool enabled,
  }) {
    if (!enabled || !hiveReady || initStarted) return null;
    return matchedLocation == '/admin' ? '/splash?next=%2Fadmin' : '/splash';
  }

  /// [_authRedirect] under a name a test can pass to its own `GoRouter`
  /// (the static [router] keeps its location across tests).
  @visibleForTesting
  static String? authRedirect(BuildContext context, GoRouterState state) =>
      _authRedirect(context, state);

  /// Auth redirect logic.
  ///
  /// Gracefully handles the case where Supabase is not yet initialized
  /// (e.g., placeholder credentials during development).
  static String? _authRedirect(BuildContext context, GoRouterState state) {
    final isOnSplash = state.matchedLocation == '/splash';
    final isOnAuthRoute = state.matchedLocation == '/sign-in';
    // /restoring is the post-auth gate screen — always passthrough so the
    // decision tree can run. Authentication check is done inside the screen.
    final isOnRestoring = state.matchedLocation == '/restoring';
    // /reset is the password-reset screen — reachable from an email link
    // WITHOUT a normal session. Must bypass all auth guards.
    final isOnReset = state.matchedLocation == '/reset';
    // /confirm is the signup-confirmation screen — same shape as /reset:
    // reached from an email link before any session exists.
    final isOnConfirm = state.matchedLocation == '/confirm';
    // Treat every `/onboarding*` sub-route (welcome / goal / stats /
    // plan / chat / mission-brief) as "on onboarding" so the stepped flow
    // can navigate between its own screens without the not-onboarded redirect
    // bouncing the user back to /onboarding every tap.
    final isOnOnboarding = state.matchedLocation.startsWith('/onboarding') ||
        state.matchedLocation.startsWith('/plan-generation');

    // Dev panel (debug only) — always reachable, no auth/onboarding gate,
    // so it works on a fresh web build for time-travel verification.
    if (kDebugMode && state.matchedLocation == '/dev') return null;

    // Admin dashboard is web-only, unconditionally — /admin is registered
    // in every build (see routes above), so on a non-web platform (Android)
    // bounce to /home before it ever renders. Real access control is
    // server-side; this is a platform guard, not the security boundary.
    if (!(debugIsWebForTests ?? kIsWeb) && state.matchedLocation == '/admin') {
      return '/home';
    }

    // Let splash screen handle its own navigation.
    if (isOnSplash) return null;

    // Password reset screen — always passthrough. User has no normal session
    // during recovery; the screen itself guards against accidental access.
    if (isOnReset) return null;

    // Signup-confirmation screen — always passthrough for the same reason.
    if (isOnConfirm) return null;

    // OI-545 — a cold load on any other address (including /restoring) goes
    // through the splash first, which starts Supabase; see
    // [coldStartRedirectFor]. Placed AFTER the splash / reset / confirm
    // returns (those stay exempt by order, not by a second list) and BEFORE
    // the /restoring return, because a cold /restoring has the same bug.
    // Kill switch off: this returns null and the original returns decide.
    final coldStart = coldStartRedirectFor(
      matchedLocation: state.matchedLocation,
      hiveReady: HiveService.instance.isInitialized,
      initStarted: SupabaseService.instance.initStarted,
      enabled: coldStartViaSplashEnabled,
    );
    if (coldStart != null) return coldStart;

    // Let the post-auth gate handle its own branching.
    if (isOnRestoring) return null;

    // Guard against Hive not yet initialized (startup race).
    if (!HiveService.instance.isInitialized) return null;

    final isAuthenticated = SupabaseService.instance.isAuthenticated;

    // Not signed in -> go to sign-in (unless already there).
    if (!isAuthenticated) {
      return isOnAuthRoute ? null : '/sign-in';
    }

    // FIX-1 Part B (e2e-2026-06-21) — session-open / cold-boot race guard.
    // Authenticated, but the user-scoped Hive session may not be open yet
    // (web reload / deep-link straight to a gated route, process-death
    // restore, or the sign-out → sign-in gap before openForUser runs). The
    // user-scoped reads below (onboarding_completed via MigratedKey) now
    // SERVE EMPTY under FIX-1 Part A instead of throwing — which would
    // mis-route an onboarded user to /onboarding. Route through /restoring
    // instead: it opens the session (openForUser) then re-runs this tree with
    // a valid owner + the correct destination. /splash and /restoring are
    // handled above; onboarding self-navigates
    // pre-session so it is exempt. RestoringScreen._onContinueAnyway opens the
    // session before popping, so the escape-hatch can't re-trap here.
    if (shouldGateOnSessionOpen(
      isInitialized: HiveService.instance.isInitialized,
      isAuthenticated: isAuthenticated,
      ownerOpen: ownerOpenForGate(
        owner: HiveUserSession.currentOwnerFullId != null,
        sessionWipeRunning: HiveUserSession.isSessionWipeRunning,
      ),
      isOnOnboarding: isOnOnboarding,
    )) {
      // Preserve an allowlisted cold-load destination through the session-open
      // gate so a fresh-tab bookmark of /admin returns to the dashboard after
      // /restoring instead of the default /home (RestoringScreen honors it via
      // resolveRestoreDestination). Only /admin is threaded — every other gated
      // route still lands on /home, unchanged.
      return restoringRedirectFor(state.matchedLocation);
    }

    // Signed in but not onboarded -> go to onboarding.
    //
    // Test #10.1 — Read via MigratedKey so the value comes from the
    // per-user `userBox` post-migration. Pre-fix this read from the
    // SHARED `configBox` and was THE leak vector that routed Sumit
    // straight past `/onboarding/mission-brief` into `/home` with
    // Upendra's data when `clearAllData()` partial-failed during signOut.
    final isOnboarded =
        MigratedKey.readWithDefault<bool>('onboarding_completed', false);

    return postSessionRedirect(
      // The kill-switch is read HERE, at the impure boundary, so
      // postSessionRedirect stays a pure function its truth-table test can
      // drive without Hive.
      signOutInProgress: _signOutGuardEnabled &&
          (AuthNotifier.signOutInProgress ||
              HiveUserSession.isSessionWipeRunning),
      isOnboarded: isOnboarded,
      isOnAuthRoute: isOnAuthRoute,
      isOnOnboarding: isOnOnboarding,
    );
  }

  /// §4.6 kill-switch for the sign-out redirect guard (diagnose b7e4c1).
  ///
  /// Auth is one of the categories §4.6 names explicitly, and the sibling fix
  /// in this same commit (`SyncService.restoreOpTimeout`) ships
  /// `disable_restore_op_timeout` — this closes that inconsistency (B-pass
  /// finding 3). Setting `configBox['disable_signout_redirect_guard'] = true`
  /// restores the verbatim pre-fix routing, where a mid-teardown redirect reads
  /// the wiped `onboarding_completed` at face value.
  ///
  /// Defaults to ENABLED when Hive is unavailable: without the guard the app
  /// mis-routes a signing-out user into onboarding, so "on" is the safe
  /// direction.
  static bool get _signOutGuardEnabled {
    try {
      return HiveService.instance.configBox
              .get('disable_signout_redirect_guard') !=
          true;
    } catch (_) {
      return true;
    }
  }

  /// The authenticated-and-session-open tail of [_authRedirect], as a pure
  /// function so the sign-out ordering can be unit-tested without a router,
  /// a BuildContext or a live Supabase session. Same pattern as
  /// [shouldGateOnSessionOpen]. Returns the redirect target, or null to stay.
  ///
  /// **Branch order is the fix, not an accident.** `isOnboarded == false` is
  /// AMBIGUOUS: it means "never onboarded" OR "the box that held the flag is
  /// gone". `signOut()` produces the second case for real — it wipes Hive
  /// BEFORE ending the Supabase session (deliberately; see
  /// [AuthNotifier.signOut] for why the order can't be flipped back), so
  /// mid-teardown this reads false while the user is still authenticated, and
  /// the `!isOnboarded` branch would route someone who just tapped SIGN OUT
  /// into `/onboarding`. That is the founder's 2026-08-05 report. It is
  /// intermittent only because this router has no `refreshListenable` on auth
  /// state, so whether a redirect evaluates inside the window is
  /// timing-dependent. Testing `signOutInProgress` FIRST disambiguates the
  /// read before anything trusts it.
  ///
  /// Diagnose b7e4c1. Pinned by signout_router_guard_behavioral_test.dart.
  @visibleForTesting
  static String? postSessionRedirect({
    required bool signOutInProgress,
    required bool isOnboarded,
    required bool isOnAuthRoute,
    required bool isOnOnboarding,
  }) {
    if (signOutInProgress) {
      return isOnAuthRoute ? null : '/sign-in';
    }

    // Signed in but not onboarded -> go to onboarding.
    if (!isOnboarded) {
      return isOnOnboarding ? null : '/onboarding';
    }

    // Signed in + onboarded but on auth/onboarding route -> go home.
    if (isOnAuthRoute || isOnOnboarding) {
      return '/home';
    }

    return null;
  }
}

// ── Main Shell ──────────────────────────────────────────────────

final TabTapHandler _tabTaps = TabTapHandler(AppRouter.tabNavigatorKeys);

class MainShell extends StatelessWidget {
  final StatefulNavigationShell navigationShell;

  /// Tests pass one that has news.
  final Widget updateBar;

  const MainShell({
    super.key,
    required this.navigationShell,
    this.updateBar = const WebUpdateBar(),
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          updateBar,
          MainNavigationBar(
            currentIndex: navigationShell.currentIndex,
            onSelected: (index) =>
                _tabTaps.onSelected(context, navigationShell, index),
          ),
        ],
      ),
    );
  }
}

/// The five tabs at the foot of the app.
class MainNavigationBar extends StatelessWidget {
  const MainNavigationBar({
    super.key,
    required this.currentIndex,
    required this.onSelected,
  });

  final int currentIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    // Material enlarges these labels to 1.3 at most. On a 320-wide phone
    // "Workout" and "Nutrition" are then 0.4 and 4 points wider than their
    // fifth of the bar and broke inside the word: with large text the letters
    // stand a little closer (OI-715).
    final theme = Theme.of(context);
    final label = theme.textTheme.labelMedium;
    return Theme(
      data: !textRoomIsTight(context)
          ? theme
          : theme.copyWith(
              textTheme: theme.textTheme
                  .copyWith(labelMedium: label?.copyWith(letterSpacing: -0.2))),
      child: NavigationBar(
        backgroundColor: AppColors.header,
        // Bug #25 — streetlight beam indicator. indicatorColor is set to
        // transparent so Material's default pill doesn't paint; the custom
        // shape IS the selection indicator.
        indicatorColor: Colors.transparent,
        indicatorShape: const StreetlightBeamShape(),
        selectedIndex: currentIndex,
        onDestinationSelected: onSelected,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: AppColors.accent),
            label: 'Daily',
          ),
          NavigationDestination(
            icon: Icon(Icons.fitness_center_outlined),
            selectedIcon: Icon(Icons.fitness_center, color: AppColors.accent),
            label: 'Workout',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_outlined),
            selectedIcon: Icon(Icons.restaurant, color: AppColors.accent),
            label: 'Nutrition',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_outlined),
            selectedIcon: Icon(Icons.chat, color: AppColors.accent),
            label: 'Coach',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person, color: AppColors.accent),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

// ── Bug #25 — Streetlight nav bar indicator ─────────────────────
//
// Custom ShapeBorder painted behind the selected NavigationBar destination.
// Renders a soft, rounded, translucent glow/aura centered behind the icon.
// Two-layer radial gradient: outer halo (very faint, larger) + inner core
// (slightly brighter, compact pill). The result is a gentle luminous spot —
// NOT a tall rectangular beam. Icon color + label weight change remain as
// redundant a11y cues.
class StreetlightBeamShape extends ShapeBorder {
  const StreetlightBeamShape();

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  ShapeBorder scale(double t) => const StreetlightBeamShape();

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRect(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    // ── Layer 1: Outer halo — very faint, larger oval for the soft glow edge
    final outerRect = Rect.fromCenter(
      center: rect.center,
      width: 64,
      height: 36,
    );
    final outerGradient = const RadialGradient(
      colors: [
        Color(0x18D4B270), // ~9% opacity at center
        Color(0x00D4B270), // transparent at edge
      ],
    ).createShader(outerRect);
    canvas.drawOval(outerRect, Paint()..shader = outerGradient);

    // ── Layer 2: Inner core — compact pill, slightly brighter center
    final innerRect = Rect.fromCenter(
      center: rect.center,
      width: 48,
      height: 28,
    );
    final innerGradient = const RadialGradient(
      colors: [
        Color(0x2ED4B270), // ~18% opacity at center
        Color(0x08D4B270), // ~3% opacity at edge
      ],
    ).createShader(innerRect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(innerRect, const Radius.circular(14)),
      Paint()..shader = innerGradient,
    );
  }
}
