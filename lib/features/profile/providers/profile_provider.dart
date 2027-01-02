import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:icanbefitter/core/constants/diet_strategies.dart';
import 'package:icanbefitter/core/constants/food_types.dart';
import 'package:icanbefitter/core/constants/subscription_plans.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/health_sync_service.dart';
import 'package:icanbefitter/core/services/health_read_service.dart';
import 'package:icanbefitter/core/services/health_write_service.dart';
import 'package:icanbefitter/core/services/write_result.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/train/providers/train_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show nutritionSummaryProvider;
import 'package:icanbefitter/features/nutrition/providers/nutrition_provider.dart'
    show dailyNutritionProvider, macroTargetsProvider;
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/services/subscription_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/today_steps.dart';
import 'package:icanbefitter/core/services/workout_schedule_service.dart';
import 'package:icanbefitter/features/train/repositories/workout_repository.dart';
import 'package:icanbefitter/core/services/supabase_service.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/profile/services/burn_correction.dart';
import 'package:icanbefitter/features/profile/services/profile_target_recompute.dart';
import 'package:icanbefitter/features/profile/services/photo_crop.dart';
import 'package:icanbefitter/features/profile/services/profile_write_service.dart';
import 'package:icanbefitter/features/profile/services/weigh_in_target_refresh.dart'
    show kWeighInWindowDays;
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/services/health_sync_lapsed.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import '../utils/profile_image_url.dart';

enum UploadResult { success, cancelled, error }

class UploadOutcome {
  final UploadResult result;
  final String? url;
  final String? errorMessage;
  const UploadOutcome(this.result, {this.url, this.errorMessage});
}

/// The outcome of a profile picture / banner upload that cannot crop, or
/// null when the crop can run (photo-crop PR 2a, diagnose abbc2d): no root
/// navigator (the app is tearing down) is a SILENT cancel (no message, so
/// `profile_content.dart` shows nothing); no Cropper.js on the web is an
/// error with [kPhotoCropUnavailableMessage].
UploadOutcome? uploadOutcomeForCropSetup(PhotoCropSetup setup) =>
    switch (setup) {
      PhotoCropNoRoot() => const UploadOutcome(UploadResult.cancelled),
      PhotoCropNoScript() => const UploadOutcome(UploadResult.error,
          errorMessage: kPhotoCropUnavailableMessage),
      PhotoCropReady() => null,
    };

// ── User Profile ─────────────────────────────────────────────────

/// The side effects of a food-type change (diet plan Unit 2a), injectable for
/// tests: who is signed in, the coach snapshot push and the coach-extraction
/// lock.
class FoodTypeWriteEffects {
  const FoodTypeWriteEffects({
    required this.currentUserId,
    required this.pushSnapshot,
    required this.lockFields,
  });

  final String? Function() currentUserId;
  final void Function() pushSnapshot;

  /// Best-effort (never throws in production); awaited only to ORDER the
  /// snapshot push after it, never by the write door itself.
  final Future<void> Function(List<String> fields) lockFields;

  static final FoodTypeWriteEffects real = FoodTypeWriteEffects(
    currentUserId: () => SupabaseService.instance.currentUser?.id,
    pushSnapshot: () => unawaited(SyncService.instance.pushSnapshot()),
    lockFields: UserRepository.lockCoachExtractionFields,
  );
}

class UserProfileNotifier extends Notifier<Map<String, dynamic>> {
  /// Test seam for [setFoodType]'s side effects.
  @visibleForTesting
  static FoodTypeWriteEffects? debugFoodTypeEffects;

  // Serialises setFoodType calls; a field survives build() re-runs.
  Future<bool> _foodTypeChain = Future<bool>.value(true);

  // Serialises setDietStrategy calls (diet plan Unit 3a).
  Future<bool> _dietStrategyChain = Future<bool>.value(true);
  // Serialises setDietSupplements calls (diet plan Unit 4a).
  Future<bool> _dietSupplementsChain = Future<bool>.value(true);

  @override
  Map<String, dynamic> build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return <String, dynamic>{};
    return UserRepository.instance.getProfile() ?? {};
  }

  Future<void> updateProfile(Map<String, dynamic> fields) async {
    await UserRepository.instance.updateProfileFields(fields);
    state = UserRepository.instance.getProfile() ?? {};
  }

  /// [updateProfile] whose decision is made under the profile write lock (see
  /// `ProfileWriteService.patchProfileWith`). False means nothing was written.
  Future<bool> updateProfileIf(
    Map<String, dynamic>? Function(Map<String, dynamic> current) build, {
    required bool Function() stillOwner,
  }) async {
    final wrote = await ProfileWriteService.instance
        .patchProfileWith(build, stillOwner: stillOwner);
    if (wrote) state = UserRepository.instance.getProfile() ?? {};
    return wrote;
  }

  /// THE write door for the user's burn correction (AS4a-3, `burnCorrectionPatch`):
  /// the pair and the calorie numbers it gives, in one write. [pct] 0 is back to
  /// the formula; [basis] is for a revert, which hands back the pair it found.
  /// [expected] is the correction the caller showed (0 for none), as STORED
  /// (`was` of the same [burnCorrectionPatch]), not as in force: one that a
  /// changed job answer has put to rest is still that one. Another one stored by
  /// now refuses. Throws when the box does. The caller drops what is derived from the profile
  /// with `invalidateProfileDerivedSurfaces`, as the weigh-in does.
  Future<({BurnCorrectionWrite outcome, BurnCorrectionChange? change})>
      setBurnCorrection(
    int pct, {
    String? basis,
    int? expected,
    required bool Function() stillOwner,
  }) async {
    var outcome = BurnCorrectionWrite.otherUser;
    BurnCorrectionChange? change;
    final wrote = await updateProfileIf((current) {
      final made = burnCorrectionPatch(
        current,
        pct,
        basis: basis,
        now: nowWall(),
        bodyFatCalcDisabled:
            HiveService.instance.configBox.get('disable_bodyfat_calc') == true,
      );
      if (made == null) {
        outcome = BurnCorrectionWrite.refused;
        return null;
      }
      change = made;
      if (made.patch.isEmpty) {
        outcome = BurnCorrectionWrite.unchanged;
        return null;
      }
      if (expected != null && expected != (made.was?.pct ?? 0)) {
        outcome = BurnCorrectionWrite.changedSince;
        return null;
      }
      return made.patch;
    }, stillOwner: stillOwner);
    return (
      outcome: wrote ? BurnCorrectionWrite.written : outcome,
      change: change,
    );
  }

  /// THE write door for the user's food type (`diet_preference`), used by the
  /// Diet Plan screen's selector (docs/plans/diet-food-type.md §2.2.2).
  ///
  /// Calls are serialised: each waits for the previous one (a failed link
  /// does not block the next) and then reads the OLD value from the stored
  /// profile, so two quick taps end with the second one stored. A call made
  /// by one signed-in user that runs after a sign-out or account switch does
  /// nothing. The value written is always [FoodType.storageKey]; a legacy
  /// spelling of the same type (stored `vegetarian`, chosen Veg) is rewritten
  /// without locking. The coach-extraction lock is taken only when the food
  /// type itself changed: it guards the server's rollback path, where the
  /// daily-snapshot extraction may write the column again. The Nutrition
  /// hints rebuild through DietPlanNotifier's watch of this provider; no
  /// target recompute (the food type does not feed BMR/TDEE, and neither
  /// does the diet strategy: it changes only how carb and fat targets are
  /// SHOWN, see [setDietStrategy]).
  ///
  /// Returns true when [next] is the stored food type afterwards (written, or
  /// already stored); false when the call was dropped because the account
  /// changed while it was queued (B-pass finding 2: the caller must not
  /// announce a change that did not happen).
  Future<bool> setFoodType(FoodType next) {
    final fx = debugFoodTypeEffects ?? FoodTypeWriteEffects.real;
    final uidAtCall = fx.currentUserId();
    final run = _foodTypeChain
        .catchError((Object _) => false)
        .then((_) => _applyFoodType(next, uidAtCall, fx));
    _foodTypeChain = run;
    return run;
  }

  Future<bool> _applyFoodType(
    FoodType next,
    String? uidAtCall,
    FoodTypeWriteEffects fx,
  ) async {
    if (fx.currentUserId() != uidAtCall) return false; // account changed while queued
    final stored = UserRepository.instance.getProfile()?['diet_preference'];
    if (stored is String && stored == next.storageKey) return true;
    final changed = foodTypeOf(stored) != next;
    await updateProfile({'diet_preference': next.storageKey});
    final signedIn = uidAtCall != null && uidAtCall.isNotEmpty;
    if (!signedIn) return true;
    if (changed) {
      // B-pass finding 5: the snapshot push can run the coach extraction, so
      // it goes out only after the lock call has finished (or failed). Not
      // awaited here: the write door never waits on the network.
      unawaited(fx
          .lockFields(const ['diet_preference'])
          .catchError((Object _) {})
          .whenComplete(fx.pushSnapshot));
    } else {
      fx.pushSnapshot();
    }
    return true;
  }

  /// THE write door for the diet strategy (`diet_strategy`, diet plan
  /// Unit 3a, docs/plans/diet-strategy.md §3.4), used by the Diet Plan
  /// screen's selector. Same shape as [setFoodType]: serialised, dropped
  /// (false) when the account changed while queued, a no-op (true) when the
  /// value is already stored. ONE field write: no target is written (the
  /// strategy is applied when targets are READ, `effectiveMacroTargets`), so
  /// calories, protein and the stored carb/fat never change here. The
  /// patch fires the profile sync; the snapshot push is not awaited; no
  /// extraction lock (the coach extraction never writes a strategy).
  /// PRO is the caller's gate (`gateAndVerify`), not checked here.
  Future<bool> setDietStrategy(DietStrategy next) {
    final fx = debugFoodTypeEffects ?? FoodTypeWriteEffects.real;
    final uidAtCall = fx.currentUserId();
    final run = _dietStrategyChain
        .catchError((Object _) => false)
        .then((_) => _applyDietStrategy(next, uidAtCall, fx));
    _dietStrategyChain = run;
    return run;
  }

  Future<bool> _applyDietStrategy(
    DietStrategy next,
    String? uidAtCall,
    FoodTypeWriteEffects fx,
  ) async {
    if (fx.currentUserId() != uidAtCall) return false; // account changed while queued
    final stored = UserRepository.instance.getProfile()?['diet_strategy'];
    if (stored is String && stored == next.storageKey) return true;
    await updateProfile({'diet_strategy': next.storageKey});
    ref.invalidate(macroTargetsProvider);
    ref.invalidate(dailyNutritionProvider);
    ref.invalidate(nutritionSummaryProvider);
    // Unit 3b: no invalidate of dietPlanProvider. It watches the effective
    // strategy (macroTargetsProvider) with the flag on and rebuilds from it;
    // and it watches THIS provider (the food type), so invalidating it from
    // here is a CircularDependencyError in debug builds once anything keeps
    // it alive (TodaysMealsCard does).
    final signedIn = uidAtCall != null && uidAtCall.isNotEmpty;
    if (signedIn) fx.pushSnapshot();
    return true;
  }

  /// THE write door for the Supplements switch (`diet_supplements`, diet plan
  /// Unit 4a, docs/plans/diet-supplements.md section 2), used by the Diet Plan
  /// screen only. Same shape as [setDietStrategy]: serialised, dropped (false)
  /// when the account changed while queued, a no-op (true) when the value is
  /// already stored. ONE field write; no target changes. The profile sync
  /// fires from the patch and the snapshot push is not awaited. PRO and the
  /// age are the caller's gates (`gateAndVerify`, `dietSupplementsEligible`),
  /// not checked here. Returns true when [next] is the stored value afterwards.
  /// Nothing invalidates the Diet Plan provider from here: it watches the
  /// active provider, and invalidating it from this notifier is a
  /// CircularDependencyError (see [setDietStrategy]).
  Future<bool> setDietSupplements(bool next) {
    final fx = debugFoodTypeEffects ?? FoodTypeWriteEffects.real;
    final uidAtCall = fx.currentUserId();
    final run = _dietSupplementsChain
        .catchError((Object _) => false)
        .then((_) => _applyDietSupplements(next, uidAtCall, fx));
    _dietSupplementsChain = run;
    return run;
  }

  Future<bool> _applyDietSupplements(
    bool next,
    String? uidAtCall,
    FoodTypeWriteEffects fx,
  ) async {
    if (fx.currentUserId() != uidAtCall) return false; // account changed while queued
    final stored = UserRepository.instance.getProfile()?['diet_supplements'];
    if (stored is bool && stored == next) return true;
    await updateProfile({'diet_supplements': next});
    final signedIn = uidAtCall != null && uidAtCall.isNotEmpty;
    if (signedIn) fx.pushSnapshot();
    return true;
  }

  Future<void> saveFullProfile(Map<String, dynamic> profile) async {
    await UserRepository.instance.saveProfile(profile);
    state = profile;
  }

  /// Recomputes the derived nutrition targets from the profile's inputs.
  ///
  /// OI-150: the derivation itself lives in `recomputeDerivedTargets` so the
  /// restore path (`_restoreUserProfile`) and this edit path cannot drift.
  /// A null overlay means the inputs are incomplete — the same early-return
  /// this method used to spell out inline five times.
  Future<void> recalculateTargets() async {
    final overlay = recomputeDerivedTargets(
      state,
      now: DateTime.now(),
      // Honour the same kill-switch onboarding honours, so the preview, the
      // onboarding commit and this edit path cannot disagree about whether
      // body fat feeds the calculation (B5a).
      bodyFatCalcDisabled:
          HiveService.instance.configBox.get('disable_bodyfat_calc') == true,
    );
    if (overlay == null) return;
    await updateProfile(overlay);
  }

  /// Upload avatar image using ImagePicker and save to Supabase storage.
  /// Returns an [UploadOutcome] indicating success, cancellation, or error.
  Future<UploadOutcome> uploadAvatar() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
      );
      if (picked == null) {
        debugPrint('[ProfileProvider.uploadAvatar] picker returned null (user cancelled)');
        return const UploadOutcome(UploadResult.cancelled);
      }

      // Crop to square (circle preview). The settings come from the ONE
      // builder, which adds the web settings the plugin requires there.
      final setup = photoCropUiSettings(
        title: 'Crop Photo',
        lockRatio: true,
        circle: true,
        ratio: 1,
        androidInitPreset: CropAspectRatioPreset.square,
      );
      final refusal = uploadOutcomeForCropSetup(setup);
      if (refusal != null) {
        photoCropLog('uploadAvatar: no crop (${setup.runtimeType})');
        return refusal;
      }
      final uiSettings = (setup as PhotoCropReady).settings;
      final cropped = await ImageCropper().cropImage(
        sourcePath: picked.path,
        aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
        compressQuality: 92,
        maxWidth: 800,
        maxHeight: 800,
        uiSettings: uiSettings,
      );
      if (cropped == null) {
        debugPrint('[ProfileProvider.uploadAvatar] cropper returned null — user dismissed crop screen');
        return const UploadOutcome(UploadResult.cancelled, errorMessage: 'Crop cancelled');
      }

      final userId = SupabaseService.instance.currentUser?.id;
      if (userId == null) return const UploadOutcome(UploadResult.error, errorMessage: 'Not signed in');

      // The cropper's own reader: on the web the result is a blob URL that
      // dart:io File cannot open.
      final bytes = await cropped.readAsBytes();
      final filePath = '$userId/avatar.jpg';

      final publicUrl = await UserRepository.uploadImage(
        bucket: 'avatars',
        filePath: filePath,
        bytes: bytes,
      );

      // Version the URL so the cache busts ONLY when the image changes (storage
      // reuses a fixed object path `<uid>/avatar.jpg` → identical publicUrl on
      // re-upload). The read path passes this through verbatim, so navigating to
      // Profile is a cache HIT, not a refetch (APK +34 / obs 4). closes-diagnose: b1f3a7.
      final versionedUrl = ProfileImageUrl.versioned(
        publicUrl,
        version: DateTime.now().millisecondsSinceEpoch,
      );

      // Save to user_profile table (background sync)
      await UserRepository.updateSupabaseProfileField(
        userId: userId,
        fields: {'avatar_url': versionedUrl},
      );

      // Save to Hive
      await updateProfile({'avatar_url': versionedUrl});

      // Evict any in-memory cache for the URL (belt-and-braces; the new ?v=
      // already guarantees a fresh disk fetch).
      PaintingBinding.instance.imageCache.evict(NetworkImage(versionedUrl));

      return UploadOutcome(UploadResult.success, url: versionedUrl);
    } catch (e) {
      debugPrint('Upload error: $e');
      return UploadOutcome(UploadResult.error, errorMessage: e.toString());
    }
  }

  /// Upload banner image using ImagePicker and save to Supabase storage.
  /// Returns an [UploadOutcome] indicating success, cancellation, or error.
  Future<UploadOutcome> uploadBanner() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
      );
      if (picked == null) {
        debugPrint('[ProfileProvider.uploadBanner] picker returned null (user cancelled)');
        return const UploadOutcome(UploadResult.cancelled);
      }

      // Crop to 3:1 banner aspect ratio (settings from the ONE builder).
      final setup = photoCropUiSettings(
        title: 'Crop Banner',
        lockRatio: true,
        ratio: 3,
        androidInitPreset: CropAspectRatioPreset.ratio16x9,
      );
      final refusal = uploadOutcomeForCropSetup(setup);
      if (refusal != null) {
        photoCropLog('uploadBanner: no crop (${setup.runtimeType})');
        return refusal;
      }
      final uiSettings = (setup as PhotoCropReady).settings;
      final cropped = await ImageCropper().cropImage(
        sourcePath: picked.path,
        aspectRatio: const CropAspectRatio(ratioX: 3, ratioY: 1),
        compressQuality: 95,
        maxWidth: 1920,
        maxHeight: 640,
        uiSettings: uiSettings,
      );
      if (cropped == null) {
        debugPrint('[ProfileProvider.uploadBanner] cropper returned null — user dismissed crop screen');
        return const UploadOutcome(UploadResult.cancelled, errorMessage: 'Crop cancelled');
      }

      final userId = SupabaseService.instance.currentUser?.id;
      if (userId == null) return const UploadOutcome(UploadResult.error, errorMessage: 'Not signed in');

      // The cropper's own reader: on the web the result is a blob URL that
      // dart:io File cannot open.
      final bytes = await cropped.readAsBytes();
      final filePath = '$userId/banner.jpg';

      final publicUrl = await UserRepository.uploadImage(
        bucket: 'banners',
        filePath: filePath,
        bytes: bytes,
      );

      // Version the URL so the cache busts ONLY when the image changes (storage
      // reuses a fixed object path `<uid>/banner.jpg` → identical publicUrl on
      // re-upload). The read path passes this through verbatim, so navigating to
      // Profile is a cache HIT, not a refetch (APK +34 / obs 4). closes-diagnose: b1f3a7.
      final versionedUrl = ProfileImageUrl.versioned(
        publicUrl,
        version: DateTime.now().millisecondsSinceEpoch,
      );

      // Save to user_profile table (background sync)
      await UserRepository.updateSupabaseProfileField(
        userId: userId,
        fields: {'banner_url': versionedUrl},
      );

      // Save to Hive
      await updateProfile({'banner_url': versionedUrl});

      // Evict any in-memory cache for the URL (belt-and-braces; the new ?v=
      // already guarantees a fresh disk fetch).
      PaintingBinding.instance.imageCache.evict(NetworkImage(versionedUrl));

      return UploadOutcome(UploadResult.success, url: versionedUrl);
    } catch (e) {
      debugPrint('Upload error: $e');
      return UploadOutcome(UploadResult.error, errorMessage: e.toString());
    }
  }
}

final userProfileProvider =
    NotifierProvider<UserProfileNotifier, Map<String, dynamic>>(
        UserProfileNotifier.new);

// ── User Stats ───────────────────────────────────────────────────

class UserStatsData {
  final int totalWorkouts;
  final double currentWeight;
  final double bmi;
  final int currentStreak;
  final int currentPhase;

  /// Week within the phase, clamped [1,4]. During a hold this stays 4 — the
  /// phase's four weeks ARE elapsed, so it remains the honest input for the
  /// "weeks of this phase done" progress bar. It is NOT an honest LABEL for a
  /// holder; read [holdOrdinal] first for that (FOB-1 / OI-60).
  final int currentWeek;

  /// 1-based hold number when today is a live hold day, else null (every
  /// non-holder).
  final int? holdOrdinal;
  final String primaryGoal;
  final bool isPro;

  bool get isHolding => holdOrdinal != null;

  const UserStatsData({
    this.totalWorkouts = 0,
    this.currentWeight = 0,
    this.bmi = 0,
    this.currentStreak = 0,
    this.currentPhase = 1,
    this.currentWeek = 1,
    this.holdOrdinal,
    this.primaryGoal = '',
    this.isPro = false,
  });
}

class UserStatsNotifier extends Notifier<UserStatsData> {
  @override
  UserStatsData build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // A raw box read throws there; serve the empty value, and the token
    // flipping back re-runs this with the real data.
    if (token == '<anon>') return const UserStatsData();
    final profile = UserRepository.instance.getProfile() ?? {};
    final progress = UserRepository.instance.getProgress() ?? {};
    // B-pass P1 (fob1-week-identity): this MUST be `ref.watch`, not the
    // singleton call it started as. journey_timeline and profile_content read
    // their hold state exclusively through this notifier, and neither
    // hold-taking call site (home_screen's PlanExpiredCard.onRedoComplete,
    // train/screen.dart) invalidates userStatsProvider — they invalidate
    // currentPlanProvider. The 5 tabs live under StatefulShellRoute.indexedStack,
    // so an already-mounted Profile tab is NOT rebuilt on tab-switch. With a
    // plain singleton read this notifier had NO dependency-graph link to the
    // hold write, so Profile kept showing the pre-hold "WEEK 4 OF 4" while Home
    // and Train said "HOLDING · Hn" — reintroducing the exact cross-tab
    // contradiction this batch exists to close. Watching the provider (which
    // itself watches currentPlanProvider) fixes it for EVERY current and future
    // hold-write call site, rather than patching each one with an invalidate.
    final weekId = ref.watch(weekIdentityProvider);

    // H-1 (audit-2026-05-11) — watch `subscriptionInfoProvider`
    // instead of snapshotting `SubscriptionService.isPro()` at build
    // time. Without this the userStatsProvider stays at `isPro:false`
    // after a fresh PRO upgrade until the user manually triggers a
    // rebuild — same APK Test #12 / C-2 regression class. Watch means
    // the notifier rebuilds whenever the canonical subscription
    // provider invalidates.
    final isPro = ref.watch(subscriptionInfoProvider).isPro;

    final weight =
        (profile['current_weight_kg'] as num?)?.toDouble() ?? 0;
    final heightCm = (profile['height_cm'] as num?)?.toDouble() ?? 0;
    final heightM = heightCm / 100;
    final bmi =
        heightM > 0 ? weight / (heightM * heightM) : 0.0;

    return UserStatsData(
      totalWorkouts:
          (progress['total_workouts_done'] as int?) ?? 0,
      currentWeight: weight,
      bmi: double.parse(bmi.toStringAsFixed(1)),
      // OI-41 (audit-2026-05-17 Hermes C7) — single streak source.
      // Pre-fix this read the cached `current_streak_weeks` from
      // user_progress while Home/Rank computed live via
      // `WorkoutRepository.currentStreak()`. Users saw different
      // streak numbers in different places. Now both surfaces hit the
      // canonical live walk-back. sot_registry entry pins this contract.
      currentStreak: WorkoutRepository.instance.currentStreak(),
      currentPhase: (progress['current_phase'] as int?) ?? 1,
      // FOB-1 (OI-60): one read of the honest identity feeds BOTH fields —
      // currentWeek keeps the clamped value the progress bar needs, holdOrdinal
      // carries the label identity. Reading them from two separate calls would
      // let them disagree across a midnight rollover.
      currentWeek: weekId.weekInPhase ??
          WorkoutScheduleService.instance.getCurrentWeekNumber(),
      holdOrdinal: weekId.holdOrdinal,
      primaryGoal:
          (profile['primary_goal'] as String?) ?? 'Not set',
      isPro: isPro,
    );
  }
}

final userStatsProvider =
    NotifierProvider<UserStatsNotifier, UserStatsData>(
        UserStatsNotifier.new);

// ── Subscription Info ────────────────────────────────────────────

class SubscriptionInfoData {
  final bool isPro;
  final String? plan;
  final DateTime? expiresAt;

  /// APK Test #12 / Task C-4 — true when a Razorpay payment succeeded
  /// locally but the server-side webhook hasn't yet confirmed the
  /// subscription row. Pills/badges that watch this provider can
  /// render a "verifying" hint (e.g. ⟳ glyph) instead of a regular
  /// PRO badge during this window. Cleared once the webhook fires
  /// or the payment grace window (kPaymentGraceWindow) expires.
  final bool isVerifying;

  /// OI-519: `'play'` when Google Play owns the active row, else null (our
  /// own rows: Razorpay, referral days, dev grants).
  final String? store;

  /// OI-519: true only for a Play row that renews by itself.
  final bool autoRenews;

  /// OI-519: the date to SHOW (the store's own expiry for a Play row, else
  /// [expiresAt]). Gating never reads it.
  final DateTime? displayExpiresAt;

  const SubscriptionInfoData({
    this.isPro = false,
    this.plan,
    this.expiresAt,
    this.isVerifying = false,
    this.store,
    this.autoRenews = false,
    this.displayExpiresAt,
  });

  /// OI-519: Google Play owns the active PRO (the manage link goes there).
  bool get isPlayStore => isPro && store == 'play';

  /// OI-519: an active PAID plan (any store): the paywall shows "PRO until"
  /// and no buy button. Referral days are not paid (the user may buy).
  bool get hasActivePaidPlan => isPro && plan != kReferralTrialPlan;

  /// OI-341 Piece B2b — the user is on a referral trial (copy only: the
  /// paywall's stacking line; it gates nothing).
  bool get isReferralTrial => isPro && plan == kReferralTrialPlan;
}

class SubscriptionInfoNotifier extends Notifier<SubscriptionInfoData> {
  @override
  SubscriptionInfoData build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    final sub = SubscriptionService.instance;
    // OI-44 Unit 6 — PURE read inside a provider build. `isPro()` enforces the
    // entitlement invariants, and on expiry / cross-account it calls
    // `_downgradeLocally()` → `onStateChanged` → `app.dart:47`
    // `ref.invalidate(subscriptionInfoProvider)` — i.e. THIS provider's build
    // invalidating itself. It terminated (the second pass reads isPro=false and
    // returns before mutating) and the invalidation lands a microtask later
    // rather than synchronously, so it was one wasted rebuild rather than a
    // crash — but a build method must not mutate. Enforcement now runs at boot
    // (`splash_screen`) and on account swap (`_onUserChanged`), which are the
    // only two moments the state can actually become stale or cross-account.
    final localIsPro = sub.proStateSnapshot();
    final inFlight = sub.isPaymentInFlight;

    // APK Test #12.8 — pro_pill_state_mismatch_observed probe.
    // Fires when build() returns isPro=false but a strong "should be
    // PRO" signal exists locally:
    //   (a) payment grace window is active (Razorpay just succeeded), or
    //   (b) localActivationAt within 15 min (Phase 3 fallback path).
    // Either case means: pill will render GO PRO while a subscription
    // creation is mid-flight. Catches the founder's "PRO pill stuck"
    // observation class. Fire-and-forget; never blocks the build path.
    if (!localIsPro) {
      try {
        final localAct = MigratedKey.read<dynamic>('localActivationAt');
        DateTime? activatedAt;
        if (localAct != null) {
          activatedAt = DateTime.tryParse(localAct.toString());
        }
        final activationFresh = activatedAt != null &&
            DateTime.now().difference(activatedAt).inMinutes < 15;
        if (inFlight || activationFresh) {
          unawaited(ErrorTelemetry.logEvent(
            'pro_pill_state_mismatch_observed',
            message: 'paymentInFlight=$inFlight '
                'localActivationAtFresh=$activationFresh '
                'localActivationAt=$localAct',
          ));
        }
      } catch (_) {
        // Probe must never break the provider build.
      }
    }

    return SubscriptionInfoData(
      isPro: localIsPro,
      plan: sub.currentPlan,
      expiresAt: sub.expiresAt,
      isVerifying: inFlight,
      store: localIsPro ? sub.proStore : null,
      autoRenews: localIsPro && sub.proAutoRenews,
      displayExpiresAt: localIsPro ? sub.displayExpiresAt : null,
    );
  }
}

final subscriptionInfoProvider =
    NotifierProvider<SubscriptionInfoNotifier, SubscriptionInfoData>(
        SubscriptionInfoNotifier.new);

// ── Biometric Data ───────────────────────────────────────────────

class BiometricData {
  final int? stepsToday;
  final double? sleepHours;
  final bool isSyncEnabled;

  /// When today's steps were read; null without a read today.
  final DateTime? readAt;

  /// The newest weigh-in that came from the phone, of the last seven days.
  final double? phoneWeightKg;

  /// Its day when that is not today.
  final String? phoneWeightOn;

  const BiometricData({
    this.stepsToday,
    this.sleepHours,
    this.isSyncEnabled = false,
    this.readAt,
    this.phoneWeightKg,
    this.phoneWeightOn,
  });
}

/// What a tap on the health sheet's button came to.
enum HealthToggle {
  on,
  off,

  /// The phone gave no permission.
  refused,

  /// The phone has no Health Connect.
  missing,
}

class BiometricNotifier extends Notifier<BiometricData> {
  @override
  BiometricData build() {
    final token = ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // a2d9f4: '<anon>' = no session to read (sign-out / account-swap window).
    // The raw box getter throws there, so serve the empty value; the token
    // flipping back re-runs build() with the real data.
    if (token == '<anon>') return const BiometricData();
    final configBox = HiveService.instance.configBox;
    final healthBox = HiveService.instance.healthBox;
    final syncEnabled =
        configBox.get('health_sync_enabled', defaultValue: false) as bool;

    if (!syncEnabled) {
      return const BiometricData(isSyncEnabled: false);
    }

    // Read latest steps and sleep from healthBox
    int? stepsToday;
    double? sleepHours;

    final now = nowWall();
    // Obs 5 cleanup (2026-06-05): match the health writer's IST date key
    // (HealthWriteService uses istDateStr) — was device-local y/m/d, which
    // drifts vs the written `date`/`sleep_log_<istDate>` keys at IST 00:00–05:30.
    final todayStr = istDateStr(now);

    final weekAgo =
        istDateStr(now.subtract(const Duration(days: kWeighInWindowDays - 1)));
    String? weighedOn;
    double? phoneWeightKg;

    for (final raw in healthBox.values) {
      if (raw is! Map) continue;
      final entry = Map<String, dynamic>.from(raw);
      final date = entry['date'] as String?;
      final kg = entry['weight_kg'];
      if (date != null &&
          kg is num &&
          entry['source'] == 'health_connect' &&
          date.compareTo(weekAgo) >= 0 &&
          date.compareTo(weighedOn ?? '') > 0) {
        weighedOn = date;
        phoneWeightKg = kg.toDouble();
      }
      if (date != todayStr) continue;
      final type = entry['type'] as String?;

      if (type == 'sleep_log' && entry['sleep_hours'] != null) {
        sleepHours = (entry['sleep_hours'] as num).toDouble();
      }
    }

    // Also check explicit sleep_log_ key (written by manual logging + cloud restore)
    sleepHours = HealthReadService.instance.sleepHoursForDate(now) ?? sleepHours;

    // Also check the shared 'sleep_logs' list (written by AI chat handler).
    // Only applies if no manual/cloud sleep data exists for today.
    if (sleepHours == null) {
      final chatLogs = healthBox.get('sleep_logs');
      if (chatLogs is List) {
        for (final entry in chatLogs) {
          if (entry is Map && entry['date'] == todayStr) {
            final hrs = (entry['sleep_hours'] as num?)?.toDouble();
            if (hrs != null && hrs > 0) sleepHours = hrs;
          }
        }
      }
    }

    // OI-538 Landing 3b B-pass: the ONE steps rule (Home's card and the coach
    // read the same row); the legacy steps_today / steps_date keys are written
    // in the same health-sync write and are not read.
    stepsToday = todayStepLogOf(healthBox.values, todayStr);

    return BiometricData(
      stepsToday: stepsToday,
      sleepHours: sleepHours,
      isSyncEnabled: syncEnabled,
      readAt: _readToday(todayStr),
      phoneWeightKg: phoneWeightKg,
      phoneWeightOn: weighedOn == todayStr ? null : weighedOn,
    );
  }

  /// The moment THIS phone last told today's count. Not the row's own stamp: a
  /// row that came back from the cloud was read somewhere else.
  static DateTime? _readToday(String todayStr) {
    final at = HealthSyncService.instance.stepsReadAt;
    return at != null && istDateStr(at) == todayStr ? at : null;
  }

  /// `migrationBox`, one for each account: what its user chose on this phone,
  /// true or false. It outlives a sign-out, which clears the switch itself. The
  /// permission is the app's and not the account's, so without a yes of its own
  /// an account is asked, and an off stays an off.
  static String choiceKey(String owner) => 'health_sync_choice:$owner';

  /// `migrationBox`, one mark for each account: it was shown the sheet that
  /// brings the sync back. A new on clears it, so a permission lost later is
  /// told once more.
  static String reconnectAskedKey(String owner) =>
      'health_reconnect_asked:$owner';

  /// OI-776: whether [owner] had the step sync on and has it off on this phone
  /// without having said so.
  bool isLapsed(String owner) {
    final hive = HiveService.instance;
    return healthSyncLapsed(
      stored: hive.configBox.get('health_sync_enabled'),
      turnedOff: hive.migrationBox.get(choiceKey(owner)) == false,
      healthRows: hive.healthBox.values,
      todayKey: istTodayStr(),
    );
  }

  /// True the first time for [owner], and never again until a new on: the sheet
  /// comes once, whatever becomes of it.
  bool takeReconnectAsk(String owner) {
    final box = HiveService.instance.migrationBox;
    if (box.containsKey(reconnectAskedKey(owner))) return false;
    unawaited(box.put(reconnectAskedKey(owner), true));
    return true;
  }

  /// OI-776: the sync of [owner], who turned it on on this phone, goes on again
  /// after a sign-in without a word, where the phone still allows it. False when
  /// the user must be asked. Never opens a window. An iPhone never says whether a
  /// read is allowed, so there it is always the sheet.
  Future<bool> resumeSync(String owner,
      {required bool Function() stillOwner}) async {
    if (defaultTargetPlatform == TargetPlatform.iOS) return false;
    if (HiveService.instance.migrationBox.get(choiceKey(owner)) != true) {
      return false;
    }
    if (await HealthSyncService.instance.isAllowed() != true) return false;
    if (!stillOwner()) return true;
    await HiveService.instance.configBox.put('health_sync_enabled', true);
    await HealthSyncService.instance.syncToHive();
    ref.invalidateSelf();
    return true;
  }

  Future<HealthToggle> toggleSync(bool enabled) async {
    if (enabled) {
      // Request Health Connect / HealthKit permissions first
      final granted = await HealthSyncService.instance.requestPermissions();
      if (!granted) {
        debugPrint('[BiometricNotifier] Health permissions denied — not enabling sync');
        // Don't enable toggle if permissions denied
        return await HealthSyncService.instance.isAvailable()
            ? HealthToggle.refused
            : HealthToggle.missing;
      }
      // Sleep is a SEPARATE Health Connect grant from steps/weight. Ask for it
      // here too -- this toggle is an explicit user action, which is the only
      // place a permission dialog belongs. A denial is non-fatal: sleep simply
      // stays unavailable and the readiness sheet asks for it instead.
      await HealthSyncService.instance.requestSleepPermission();
      // Sync data immediately after permissions granted
      await HealthSyncService.instance.syncToHive();
    }
    await HiveService.instance.configBox
        .put('health_sync_enabled', enabled);
    final box = HiveService.instance.migrationBox;
    final owner = ref.read(authUserIdTokenProvider);
    await box.put(choiceKey(owner), enabled);
    if (enabled) await box.delete(reconnectAskedKey(owner));
    // Rebuild state
    ref.invalidateSelf();
    return enabled ? HealthToggle.on : HealthToggle.off;
  }

  /// Manually log sleep for today.
  ///
  /// audit-2026-05-16 task E.7 / finding F2-R2: routes through
  /// `HealthWriteService` so the Hive key uses `istDateStr` (was
  /// device-local `now.year-now.month-now.day`, which at IST 00:00–05:30
  /// produced the prev-UTC-day key and silently dropped the entry from
  /// IST readers).
  Future<void> logSleep({required double hours, required String quality}) async {
    await HealthWriteService.instance.logSleep(
      date: DateTime.now(),
      hours: hours,
      quality: quality,
      source: WriteSource.manual,
    );
    ref.invalidateSelf();
  }
}

final biometricProvider =
    NotifierProvider<BiometricNotifier, BiometricData>(
        BiometricNotifier.new);

// ── Usage Weeks (for weekly report) ──────────────────────────────

class UsageWeeksNotifier extends Notifier<int> {
  @override
  int build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    // Bug 2026-05-20 (diagnose c2a91f) — pre-fix read configBox['first_launch_date']
    // which was never written anywhere in the codebase, so usageWeeks was
    // always 0 → Weekly Report card permanently locked at "Available after
    // Week 1". Switch to the canonical Supabase signup timestamp, already
    // used at 5 other callsites (rank_service, referral_eligibility,
    // service_record_section, rank_ladder_screen). Survives reinstalls.
    final createdAtIso = SupabaseService.instance.currentUser?.createdAt;
    if (createdAtIso == null) return 0;
    final createdAt = DateTime.tryParse(createdAtIso);
    if (createdAt == null) return 0;
    return DateTime.now().difference(createdAt).inDays ~/ 7;
  }
}

final usageWeeksProvider =
    NotifierProvider<UsageWeeksNotifier, int>(UsageWeeksNotifier.new);

// ── First Report Viewed ──────────────────────────────────────────

class FirstReportViewedNotifier extends Notifier<bool> {
  @override
  bool build() {
    ref.watch(authUserIdTokenProvider); // c4055a — rebuild on auth change
    return MigratedKey.readWithDefault<bool>('first_report_viewed', false);
  }

  Future<void> markViewed() async {
    await MigratedKey.write('first_report_viewed', true);
    state = true;
  }
}

final firstReportViewedProvider =
    NotifierProvider<FirstReportViewedNotifier, bool>(
        FirstReportViewedNotifier.new);
