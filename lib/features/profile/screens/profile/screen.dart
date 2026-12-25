import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/mixins/hive_tab_scaffold.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SignOutScope;
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_provider.dart';
import 'package:icanbefitter/core/copy/sign_out_copy.dart';
import 'package:icanbefitter/features/auth/models/sign_out_outcome.dart';
import 'package:icanbefitter/features/auth/services/sign_out_outcome_notice.dart';
import 'package:icanbefitter/features/auth/services/unsent_before_sign_out.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/constants/purchase_mode.dart';
import 'package:icanbefitter/core/copy/captains_log_copy.dart';
import 'package:icanbefitter/core/copy/progress_review_copy.dart';
import 'package:icanbefitter/core/copy/purchase_copy.dart';
import 'package:icanbefitter/core/constants/fitness_goals.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/features/onboarding/target_weight_check.dart';
import 'package:icanbefitter/features/profile/services/notification_prefs_repository.dart';
import 'package:icanbefitter/features/profile/services/user_data_export.dart';
import 'package:icanbefitter/features/profile/services/workout_box_walks.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/services/prediction_service.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';
import 'package:icanbefitter/shared/widgets/paywall_play_body.dart'
    show playManageOpenerProvider;
import 'package:icanbefitter/shared/widgets/screen_loading_skeleton.dart';
import 'package:icanbefitter/shared/widgets/error_state.dart';
import 'package:icanbefitter/shared/widgets/sync_banner.dart';
import 'package:icanbefitter/core/services/usage_counter_service.dart';
import 'package:icanbefitter/core/utils/bmr_calculator.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:path_provider/path_provider.dart';
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/ai_coach/providers/ai_coach_provider.dart';
import 'package:icanbefitter/features/ai_coach/widgets/prediction_card.dart';
import '../../providers/profile_provider.dart';
import '../../providers/referral_eligibility_provider.dart';
import '../../utils/profile_image_url.dart';
import '../../providers/goal_forecast_provider.dart';
import '../../services/captains_log_flag.dart';
import '../../services/progress_review_flag.dart';
import '../../services/est_seal_date.dart';
import '../../services/one_forecast_flag.dart';
import '../apply_referral_sheet.dart';
import '../../widgets/journey_phase_dots.dart';
import '../../widgets/profile_identity.dart';
import '../../widgets/profile_row.dart';
import '../../widgets/section_header.dart';
import '../../widgets/slim_achievements_card.dart';
import '../../widgets/profile_completeness_card.dart';
import '../../widgets/health_sync_sheet.dart';
import '../../widgets/build_stamp.dart';
import '../../widgets/weekly_report_card.dart';
import '../../widgets/rank_service_record_sheet.dart';
import '../invite_friends_sheet.dart';
import '../credits_licenses_screen.dart';
import 'package:icanbefitter/core/utils/hold_week_labels.dart';
import 'package:icanbefitter/core/utils/text_room.dart';


part 'profile_content.dart';
part 'flush_card.dart';
part 'daily_completion.dart';
part 'body_stats.dart';
part 'journey_timeline.dart';
part 'prediction_sheet.dart';
part 'prediction_card.dart';
part 'subscription_section.dart';
part 'nutrition_targets.dart';
part 'pace_detail_sheet.dart';
part 'danger_zone.dart';
part 'health_sync_subtitle.dart';
part 'export_data.dart';
part 'privacy_dialog.dart';
part 'launch_url.dart';
part 'open_instagram.dart';
part 'build_card.dart';
part 'sign_out_dialog.dart';
part 'perform_sign_out.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen>
    with HiveTabScaffoldMixin<ProfileScreen> {
  // Synchronous Hive reads — initialized lazily on first access via the
  // `late` keyword. Both keys are guaranteed-present (`isMetric` defaults
  // to true; `notification_preferences` defaults to {}); UserRepository
  // and `_loadNotificationPreferences()` handle missing-key fallbacks.
  // These can't go into a regular field initializer because they depend
  // on Hive being open, which is guaranteed by `main.dart` before
  // `runApp()`.
  late bool _isMetric = UserRepository.instance.getUnitsMetric();
  late Map<String, dynamic> _notifPrefs = _loadNotificationPreferences();

  // Bug #14 — Prediction polling moved from home_screen.dart. The Future
  // Prediction card now lives in profile, so the fire-and-forget post-
  // onboarding generation needs a poller here to render the result once
  // it lands in Hive.
  Timer? _predictionPollTimer;
  int _predictionPollCount = 0;
  static const int _maxPredictionPollAttempts = 10; // 3s × 10 = 30s

  // initState is owned by HiveTabScaffoldMixin (microtask + isLoading flip).
  // First-mount-only side effects move to `initTab()` below.
  @override
  Future<void> initTab() async {
    _startPredictionPollIfNeeded();
  }

  @override
  void invalidateOnRetry(WidgetRef ref) {
    ref.invalidate(userProfileProvider);
    ref.invalidate(userStatsProvider);
    ref.invalidate(subscriptionInfoProvider);
    ref.invalidate(biometricProvider);
    ref.invalidate(usageWeeksProvider);
    ref.invalidate(firstReportViewedProvider);
  }

  /// OI-348 B9 (e9a6c1): a restore can bring this user's `units_system`
  /// from another device; [_isMetric] is seeded once, so it is re-read here
  /// (the mixin checked `mounted` before calling).
  @override
  void invalidateOnBackgroundRestore(WidgetRef ref) {
    invalidateOnRetry(ref);
    // While a tap's write is still queued the stored value is the OLD one:
    // re-seeding now would flip the switch back (B-pass B9 F3). The write's
    // completion re-seeds instead.
    if (_unitsWritesInFlight > 0) return;
    _reseedUnits();
  }

  /// Units writes started by a tap and not finished yet.
  int _unitsWritesInFlight = 0;

  void _reseedUnits() {
    final metric = UserRepository.instance.getUnitsMetric();
    if (metric != _isMetric) setState(() => _isMetric = metric);
  }

  /// The Units row: the switch moves at once (no snap-back while the
  /// profile write runs), then the profile provider is refreshed so the
  /// stats re-render from the stored value. When the last pending write
  /// finishes, the switch is re-seeded from the store (a restore that landed
  /// meanwhile, or a refused write, shows its real value).
  Future<void> _onUnitsChanged(bool metric) async {
    setState(() => _isMetric = metric);
    _unitsWritesInFlight++;
    try {
      await UserRepository.instance.setUnitsMetric(metric);
    } catch (e, st) {
      unawaited(ErrorTelemetry.recordNonFatal(e, st,
          reason: 'profile_units_write_failed'));
    } finally {
      _unitsWritesInFlight--;
    }
    if (!mounted) return;
    ref.invalidate(userProfileProvider);
    if (_unitsWritesInFlight == 0) _reseedUnits();
  }

  @override
  void dispose() {
    _predictionPollTimer?.cancel();
    super.dispose();
  }

  /// Polls Hive every 3 seconds (up to 30s) until a prediction is found.
  /// Once found, invalidates [predictionProvider] so the card renders.
  void _startPredictionPollIfNeeded() {
    final existing = MigratedKey.read<String>('prediction_text');
    if (existing != null) return;
    _predictionPollTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      _predictionPollCount++;
      final found = MigratedKey.read<String>('prediction_text');
      if (found != null) {
        if (mounted) ref.invalidate(predictionProvider);
        timer.cancel();
        _predictionPollTimer = null;
      } else if (_predictionPollCount >= _maxPredictionPollAttempts) {
        timer.cancel();
        _predictionPollTimer = null;
      }
    });
  }

  /// PRO monthly prediction refresh — calls AI via the prediction route,
  /// which has its own 3/day cap (shared with onboarding and the coach tab's
  /// auto-refresh) and no interaction logging. Moved from home_screen.dart.
  /// Now delegates to PredictionService for shared logic.
  Future<void> _refreshPrediction() async {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        'Generating fresh prediction...',
        style: AppTypography.bodyM,
      ),
      backgroundColor: AppColors.card,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 10),
    ));

    final outcome =
        await PredictionService.instance.regeneratePrediction();

    if (mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      if (outcome == PredictionRefreshOutcome.success) {
        ref.invalidate(predictionProvider);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            'Prediction updated!',
            style: AppTypography.bodyM.copyWith(fontWeight: FontWeight.w600),
          ),
          backgroundColor: AppColors.green,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ));
      } else if (outcome == PredictionRefreshOutcome.dailyLimitReached) {
        // The server's 3/day cap — "try again later" would be wrong advice.
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            'Daily prediction limit reached. Try again tomorrow.',
            style: AppTypography.bodyM,
          ),
          backgroundColor: AppColors.card,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
            'Could not refresh prediction. Please try again later.',
            style: AppTypography.bodyM,
          ),
          backgroundColor: AppColors.red,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        ));
      }
    }
  }

  Map<String, dynamic> _loadNotificationPreferences() {
    // Unit C (bug c): reads the USER-scoped box via the repository, which
    // normalises the Hive `Map<dynamic, dynamic>` shape and returns {} rather
    // than throwing. Deliberately NOT MigratedKey — its configBox fallback
    // would serve the previous user's value (migrated_key.dart:46-48).
    final stored = NotificationPrefsRepository.read();
    if (stored.isNotEmpty) {
      return Map<String, dynamic>.from(stored);
    }
    // Default preferences.
    //
    // ⚠ `workout_reminders` is PLURAL here on purpose (OI-98 / e4a1b7). This
    // map is not display-only: `_saveNotificationPreferences` persists it
    // verbatim through `NotificationPrefsRepository.write`, so seeding the
    // legacy SINGULAR `workout_reminder` meant a user's very first toggle
    // stored an alias-shaped blob that every canonical reader then had to
    // resolve around. Renaming a DEFAULT orphans nothing — it is only reached
    // when the box is empty. It also makes
    // `notification_prefs_repository.dart`'s "nothing writes the singular form
    // any more" true, which it was not before this change.
    // `_legacyAliases` stays: devices that already stored the singular form
    // still need it.
    return {
      'morning_checkin': {'enabled': true},
      'workout_reminders': {'enabled': true},
      'streak_alerts': {'enabled': true},
      'weekly_recap': {'enabled': true},
      'subscription_reminders': {'enabled': true},
    };
  }

  static String _monthName(int m) => const ['', 'Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'][m];

  /// "EST" seal date for the PRO subscription card corner (see welcome.jsx
  /// `EST · 2026`). The rule lives in `services/est_seal_date.dart`.
  static String _estSealDate(SubscriptionInfoData subInfo) => estSealDate(
        expiresAt: subInfo.expiresAt,
        plan: subInfo.plan,
        now: DateTime.now(),
      );

  /// PRO-card "MANAGE SUBSCRIPTION →" tap target. No self-service
  /// cancel/upgrade flow exists in-app yet (Razorpay subscriptions are
  /// managed out-of-band via support), so show a bottom sheet with the
  /// support contact. Wire a richer flow later via a dedicated PR if
  /// self-service becomes a priority.
  void _onManageSubscription() {
    // OI-519: Google Play owns a Play row (cancel, plan, payment method):
    // open its subscriptions page. Every other row keeps the support sheet.
    if (ref.read(subscriptionInfoProvider).isPlayStore) {
      unawaited(ErrorTelemetry.logEvent('play_manage_tapped',
          message: 'from=profile'));
      unawaited(ref.read(playManageOpenerProvider)());
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'MANAGE SUBSCRIPTION',
                style: AppTypography.mono.copyWith(
                  fontSize: 10,
                  color: AppColors.accent,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                PurchaseCopy.manageSubscription,
                style: AppTypography.body.copyWith(
                  color: AppColors.textDim,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.bgDeep,
                  border: Border.all(color: AppColors.line2),
                  borderRadius: BorderRadius.circular(AppRadius.sharp),
                ),
                child: Row(
                  children: [
                    Icon(Icons.mail_outline,
                        size: 16, color: AppColors.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'upendra@icanbefitter.com',
                        style: AppTypography.body.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: () => Navigator.of(ctx).pop(),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(AppRadius.sharp),
                  ),
                  child: Text(
                    'GOT IT',
                    style: AppTypography.mono.copyWith(
                      fontSize: 11,
                      color: AppColors.bgDeep,
                      letterSpacing: 2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // _addCacheBuster removed (APK +34 / obs 4): it re-fetched the avatar/banner
  // on every build. Versioning now happens at upload time; the read path passes
  // the stored URL through verbatim via ProfileImageUrl.forDisplay. See
  // lib/features/profile/utils/profile_image_url.dart.

  Future<void> _saveNotificationPreferences() async {
    // Unit C (bug c): routed through the repository, which writes the
    // USER-scoped box. This used to `put` straight into the SHARED configBox,
    // so on a shared device the last saver set preferences for whoever signed
    // in next. Returns false without a session — silently doing nothing is
    // correct here, since absent ⇒ the server SENDS (decision N2).
    await NotificationPrefsRepository.write(_notifPrefs);
  }

  bool _getNotifEnabled(String key) {
    // Reuses the repository's normalisation + legacy-alias resolution so the
    // "N/M enabled" count agrees with what the server will actually honour.
    // Reading `_notifPrefs[key]` raw would miss a value stored under the legacy
    // singular `workout_reminder` and report it as ON while the server sees OFF.
    final normalised = NotificationPrefsRepository.normalize(_notifPrefs);
    final direct = normalised[key];
    final pref = direct ??
        (key == 'workout_reminders' ? normalised['workout_reminder'] : null);
    if (pref == null) return true; // untouched ⇒ enabled (decision N2)
    return pref['enabled'] != false;
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading || isSessionTearingDown) {
      return Scaffold(
        backgroundColor: AppColors.bg,
        body: const ScreenLoadingSkeleton(cardCount: 5),
      );
    }

    try {
      return _buildProfileContent(context);
    } catch (e) {
      final errStr = e.toString();
      final clipped = errStr.length > 500 ? errStr.substring(0, 500) : errStr;
      unawaited(ErrorTelemetry.logEvent('profile_screen_build_failed',
          message: clipped));
      return Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.screenPadding),
            child: ErrorState(
              title: 'Failed to load profile',
              subtitle: 'Tap to retry',
              onRetry: retry,
            ),
          ),
        ),
      );
    }
  }
}


/// Theme C · Test #8 — Position of a card inside the flush stack.
/// Drives the corner-radius + top-border decisions in `_buildFlushCard`.
enum _FlushPos { first, middle, last, only }


