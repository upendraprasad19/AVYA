/// App-wide constants: API URLs, feature keys, limits, and thresholds.
///
/// Environment variables (SUPABASE_URL, SUPABASE_ANON_KEY, RAZORPAY_KEY_ID)
/// are injected at build time via --dart-define-from-file=.env and accessed
/// through String.fromEnvironment(). They are NEVER bundled as assets.
class AppConstants {
  AppConstants._();

  // ── API URLs (injected at build time via --dart-define-from-file) ──

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  // Edge Function names (invoked via Supabase client).
  // `ai-proxy-pro` was merged into `ai-proxy` on 2026-04-18 (single
  // Gemini endpoint, server-side free/PRO gate). The deployed function
  // still serves 410 Gone for orphan clients; do not re-introduce the
  // constant.
  static const String aiProxyFunction = 'ai-proxy';
  static const String razorpayWebhookFunction = 'razorpay-webhook';
  static const String dailySnapshotFunction = 'daily-snapshot';
  static const String weeklyRecalcFunction = 'weekly-recalc';
  static const String rollingContextFunction = 'rolling-context';
  static const String morningAlertFunction = 'morning-alert';
  static const String weeklyReportFunction = 'weekly-report';
  static const String aiMediaProxyFunction = 'ai-media-proxy';

  // ── UI hints / placeholders (audit 2026-05-20 / C9) ────────────
  /// Canonical referral code placeholder shown in input fields. Centralized
  /// so a brand or format change updates 5 callsites at once. Match the
  /// real referral code grammar: `AVYA-` prefix + 8 alphanumerics.
  static const String referralCodeHint = 'AVYA-XXXXXXXX';

  // ── Subscription ──────────────────────────────────────────

  static const int monthlyPriceInr = 349;
  static const int yearlyPriceInr = 2999;

  // ── PRO Feature Keys ──────────────────────────────────────

  static const String featurePhases2To12 = 'phases_2_to_12';
  // audit-2026-05-16 E.8 — `featureActiveWorkoutMode` constant deleted.
  // Active workout has been free since Test #2 Q6 (2026-04-25) and had 0
  // `gate()` callsites. The constant remained @Deprecated for back-compat
  // but accumulated zero references over 3 weeks of testing. Removed cleanly.
  static const String featureAiCoachUnlimited = 'ai_coach_unlimited';
  // `featureReasoningTab` removed 2026-04-18 — Chat/Reasoning toggle
  // deleted from UI, single AI coach backend, no separate reasoning gate.
  static const String featureWeeklyAiReport = 'weekly_ai_report';
  // ⑥ 6 B-pass P2 — `featureReadinessTrends` feature-KEY constant removed. The
  // W3.7 readiness trend gates via a synchronous `ref.watch(subscriptionInfoProvider)
  // .isPro` teaser in reports_screen, NOT a server-verified `gate()` — so the key
  // had 0 gate() callsites (dead), matching the E.8 featureActiveWorkoutMode /
  // featureVoiceNotes removals. Re-add a key only if it gains a real gate() site.
  static const String featureProgressPhotos = 'progress_photos';
  static const String featureScanMealPro = 'scan_meal_pro';         // 10/day PRO (free=3/day)
  static const String featureCartAuditorPro = 'cart_auditor_pro';   // 10/day PRO (free=1/day)
  static const String featureAiTextLogPro = 'ai_text_log_pro';      // Unlimited PRO (free=10/day)
  // audit-2026-05-16 E.8 — `featureVoiceNotes` constant deleted.
  // Voice has been free since Test #9 F13 (no infra cost to us: the phone's or
  // the browser's own speech service does the work) and the constant had 0
  // `gate()` callsites.
  static const String featureMorningAlertPro = 'morning_alert_pro'; // AI-personalised (free=generic)
  static const String featureAdaptiveWorkouts = 'adaptive_workouts'; // Phase 2
  // audit-2026-05-16 E.8 — `featureDietPlanPdf` constant deleted.
  // docs/architecture/business-rules.md confirms diet-plan PDF export is FREE. 0 `gate()` callsites.
  static const String featurePhotoAnalysis = 'photo_analysis';     // Photo in chat (PRO)
  // Diet plan Unit 3a: Low carb / Keto targets. LOCAL PRO check only
  // (gateAndVerify); deliberately NOT a rule-19 server-verified feature.
  static const String featureDietStrategy = 'diet_strategy';
  // Diet plan Unit 4a: the Supplements switch. LOCAL PRO check only
  // (gateAndVerify), like the strategy; NOT a rule-19 server-verified feature.
  static const String featureDietSupplements = 'diet_supplements';
  // AS3b-2: the suggestion cards of the PRO weekly check. LOCAL PRO check only
  // (gateAndVerify): a card made on the device costs the server nothing.
  static const String featureWeeklyCheck = 'weekly_check';
  // More than [freeTemplateLimit] templates of the user's own. LOCAL PRO check
  // only (gateAndVerify): a template costs the server nothing.
  static const String featureTemplatesPro = 'templates_unlimited';

  // ── Free Tier Limits ──────────────────────────────────────

  /// Templates a free user can keep at a time. Checked where one is made in the
  /// Template Builder (`template_limit_gate.dart`); PRO has no limit.
  static const int freeTemplateLimit = 7;

  /// Maximum AI coach messages per day for free users.
  /// Must match FREE_CHAT_DAILY_CAP in supabase/functions/_shared/ai_limits.ts
  /// (re-exported as ai-proxy's FREE_DAILY_LIMIT) AND the free arm of
  /// `enforce_chat_app_daily_limit` (migration 153): 7. Pinned by
  /// test/contracts/ai_message_limit_parity_test.dart.
  static const int freeAiMessagesPerDay = 7;

  /// Maximum AI coach messages per day for PRO users (migration 153: 20).
  /// Used ONLY to word the PRO "daily limit reached" reply; PRO has no message
  /// counter in the UI. Must match PRO_CHAT_DAILY_CAP in ai_limits.ts.
  static const int proAiMessagesPerDay = 20;

  /// Free AI food text logs per day.
  static const int freeAiTextLogsPerDay = 10;

  /// Free scan meal uses per day.
  static const int freeScanMealPerDay = 3;

  /// PRO scan meal uses per day (soft cap warning at 7).
  static const int proScanMealPerDay = 10;

  /// Free cart auditor uses per day.
  static const int freeCartAuditorPerDay = 1;

  /// PRO cart auditor uses per day (soft cap warning at 7).
  static const int proCartAuditorPerDay = 10;

  // ── Activity Goals ────────────────────────────────────────
  /// Default daily step goal shown on the Home steps card + Today's Workout
  /// card. Centralized 2026-06-07 (in-sync sweep) so the figure is a one-line
  /// edit, not a 4-site literal sweep.
  static const int defaultDailyStepGoal = 10000;

  // ── Terms & Privacy ───────────────────────────────────────

  /// Current ToS/Privacy-Policy version, stamped with `terms_accepted_at` at
  /// the moment of acceptance (Hive `userBox` and the Supabase
  /// `users.terms_version` column, for audit). Nothing compares it: the
  /// `TermsModal` that once re-prompted on a mismatch no longer exists, so a
  /// bump labels NEW acceptances and does not re-ask existing users (OI-346).
  ///
  /// `v2` = the app-specific privacy policy published at
  /// icanbefitter.com/privacy in October 2026 ([termsV2EffectiveFromUtc]);
  /// `v1` = the earlier blog policy.
  static const String termsVersion = 'v2';

  /// A DATE boundary, not the publish instant: IST midnight at the start of
  /// 16 October 2026 (the day the policy was published). A consent fallback
  /// stamp for an account created before it records `v1`, not `v2`: that user
  /// never saw the new text. An account created on an older build after this
  /// instant is still labelled `v2` (label noise only: nothing compares the
  /// version, OI-346).
  static const String termsV2EffectiveFromUtc = '2026-10-15T18:30:00Z';

  /// App version (pubspec `version:` field). Audit 2026-05-12 P2-A — fixes the
  /// hardcoded `0.0.0+release` placeholder in error telemetry so client_errors
  /// rows can be correlated to specific APK builds.
  ///
  /// IMPORTANT: Keep this in sync with `pubspec.yaml` `version:` field.
  ///
  /// audit-2026-05-16 F10.1 — was hardcoded `'1.0.0+23'` since Test #11 but
  /// APKs +24/+25/+26 shipped without bumping the constant. 358 telemetry
  /// rows in the last 30 days were mis-labelled. Bumped to `+27` for the
  /// audit ship; permanent gate `scripts/check_app_version_matches_pubspec.dart`
  /// added so the next regression is caught pre-build.
  static const String appVersion = '1.0.0+54';

  /// OneSignal App ID for push notifications.
  static const String oneSignalAppId = 'fd37a411-121e-4022-9929-2af68c2371f5';

  // ── Phase Unlock ──────────────────────────────────────────

  /// Minimum completion rate to unlock next phase (80%).
  static const double phaseUnlockCompletionRate = 0.8;

  /// Minimum weeks elapsed to unlock next phase.
  static const int phaseUnlockMinWeeks = 4;

  // ── Sync Intervals ────────────────────────────────────────

  /// Full sync interval in days.
  static const int fullSyncIntervalDays = 7;

  /// Daily snapshot time (IST — 11 PM = 17:30 UTC).
  static const int snapshotHourUtc = 17;
  static const int snapshotMinuteUtc = 30;

  // ── Hive Box Names ────────────────────────────────────────

  static const String userBox = 'userBox';
  static const String workoutBox = 'workoutBox';
  static const String nutritionBox = 'nutritionBox';
  static const String healthBox = 'healthBox';
  static const String exerciseBox = 'exerciseBox';
  static const String foodBox = 'foodBox';
  static const String customBox = 'customBox';
  static const String coachBox = 'coachBox';
  static const String syncBox = 'syncBox';
  static const String configBox = 'configBox';

  // ── Misc ──────────────────────────────────────────────────

  /// App display name.
  static const String appName = 'AVYA';

  /// App tagline — used on splash, shareable cards, marketing materials.
  static const String appTagline = 'Your AI Fitness Coach';

  /// App website — used in QR codes on shareable cards.
  /// TODO: Update to Play Store link before launch.
  static const String appUrl = 'https://www.icanbefitter.com';

  /// The app's Google Play listing. A store build's share-card QR points here,
  /// never at the website (OI-519; Play steering rules, plan section 5).
  static const String playListingUrl =
      'https://play.google.com/store/apps/details?id=com.icanbefitter.icanbefitter';

  /// Packages required for shareable cards:
  /// - share_plus: native OS share sheet
  /// - qr_flutter: client-side QR code generation (zero server cost)

  /// Razorpay key (public, safe for client) — injected at build time.
  static const String razorpayKeyId = String.fromEnvironment('RAZORPAY_KEY_ID');

  /// RevenueCat public Google SDK key (`goog_...`, public by design; OI-519).
  /// Read only by `PlayBillingService` in a `play_billing` build; `/build-apk`
  /// refuses `--purchase-mode play_billing` without it. `const`: a release
  /// (AOT) build has no run-time environment (B-pass 2026-11-20).
  static const String revenueCatGoogleKey =
      String.fromEnvironment('REVENUECAT_GOOGLE_API_KEY');
}
