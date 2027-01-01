import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/core/utils/age_years.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/core/utils/tape_body_fat.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/profile/providers/body_measurements_provider.dart';
import 'package:icanbefitter/features/profile/providers/measurement_flag_provider.dart';
import 'package:icanbefitter/features/profile/providers/measurement_prompt_provider.dart';
import 'package:icanbefitter/features/profile/providers/profile_provider.dart';
import 'package:icanbefitter/features/profile/services/body_fat_prompt_rules.dart';
import 'package:icanbefitter/features/profile/services/measurement_prompt_rules.dart';
import 'package:icanbefitter/shared/repositories/user_repository.dart';
import 'package:icanbefitter/core/services/free_ai_window.dart';
import 'package:icanbefitter/features/ai_coach/providers/free_ai_provider.dart';

/// The server read behind [freeBodyFatStateProvider]; a test replaces it.
final freeBodyFatReaderProvider = Provider<
        Future<({bool used, int attempts, int todayAttempts})> Function(String)>(
        (ref) => UserRepository.instance.readFreeBodyFatScan);

/// The answer and whose it is: Riverpod keeps the last value while it reads
/// again, so after an account switch it may still be the previous account's.
typedef FreeBodyFatAnswer = ({String? owner, FreeBodyFatState state});

/// What the server holds about this account's one free estimate. Never
/// throws: any doubt is [FreeBodyFatState.unknown], and only "used" is ever
/// remembered on the device.
final freeBodyFatStateProvider = FutureProvider<FreeBodyFatAnswer>((ref) async {
  final token = ref.watch(authUserIdTokenProvider);
  const nobody = (owner: null, state: FreeBodyFatState.unknown);
  if (token == '<anon>') return nobody;
  final owner = HiveUserSession.currentOwnerFullId;
  if (owner == null) return nobody;
  FreeBodyFatAnswer answer(FreeBodyFatState state) =>
      (owner: owner, state: state);
  if (UserRepository.instance.freeBodyFatEstimateUsed) {
    return answer(FreeBodyFatState.used);
  }
  try {
    final scan = await ref.watch(freeBodyFatReaderProvider)(owner);
    // Another account signed in while the answer was on its way.
    if (HiveUserSession.currentOwnerFullId != owner) return nobody;
    if (scan.used) {
      await UserRepository.instance.rememberFreeBodyFatEstimateUsed();
      return answer(FreeBodyFatState.used);
    }
    if (scan.attempts >= kFreeBodyFatAttemptLimit) {
      return answer(FreeBodyFatState.noneLeft);
    }
    return answer(scan.todayAttempts >= kBodyFatDailyTries
        ? FreeBodyFatState.blockedToday
        : FreeBodyFatState.available);
  } catch (_) {
    unawaited(ErrorTelemetry.logEvent('free_body_fat_state_unread'));
    return answer(FreeBodyFatState.unknown);
  }
});

/// The server's limit on tries without a result (`body_fat_scan_reserve`,
/// migrations 237 / 238).
const int kFreeBodyFatAttemptLimit = 15;

/// And on one IST day's tries (the same function).
const int kBodyFatDailyTries = 5;

/// Which body fat card Home shows. `build()` is total.
class BodyFatPromptNotifier extends Notifier<BodyFatPrompt> {
  static const String _dismissedKey = 'body_fat_prompt_dismissed_at';

  @override
  BodyFatPrompt build() {
    final token = ref.watch(authUserIdTokenProvider);
    if (token == '<anon>') return BodyFatPrompt.none;
    try {
      final profile = ref.watch(userProfileProvider);
      final isPro =
          ref.watch(subscriptionInfoProvider.select((s) => s.isPro));
      final measurementsOn = ref.watch(measurementsEnabledProvider);
      final measurementPrompt = ref.watch(measurementPromptProvider);
      final history = ref.watch(bodyMeasurementsProvider);
      final gender = profile['gender'];
      // The day since which every size the formula needs has been measured.
      String? tapeDone;
      for (final site in ['waist', 'neck', if (gender == 'female') 'hips']) {
        final date = history.latest[site]?.date;
        if (date == null) {
          tapeDone = null;
          break;
        }
        if (tapeDone == null || date.compareTo(tapeDone) < 0) tapeDone = date;
      }
      final now = DateTime.now();
      final onboarded =
          DateTime.tryParse('${profile['onboarding_completed_at'] ?? ''}');
      final assessed =
          DateTime.tryParse('${profile['body_fat_assessed_at'] ?? ''}');
      final source = bodyFatSourceOf(profile);
      final age = ageYearsOn(profile['date_of_birth'], now);
      String? stored(String key) {
        final v = MigratedKey.read<dynamic>(key);
        return v is String ? v : null;
      }

      BodyFatPrompt with_(FreeBodyFatState free) => bodyFatPromptFor(
            isPro: isPro,
            free: free,
            adult: age != null && age >= 18,
            todayIst: istTodayStr(),
            measurementsOn: measurementsOn,
            // A history that could not be read must not look unmeasured.
            measurementPromptShowing:
                measurementPrompt != MeasurementPrompt.none || !history.loaded,
            tapePossible: (gender == 'male' || gender == 'female') &&
                profile['height_cm'] is num,
            tapeDoneIst: tapeDone,
            onboardedIst: onboarded == null ? null : istDateStr(onboarded),
            figureIst: source?.date ??
                (assessed == null ? null : istDateStr(assessed)),
            figureFromAssessment: source == null
                ? assessed != null
                : source.kind != BodyFatSourceKind.typed,
            dismissedIst: stored(_dismissedKey),
            measurementDismissedIst:
                stored('body_measurement_prompt_dismissed_at'),
            measurementSkippedIst:
                stored('body_measurement_prompt_baseline_skipped_at'),
          );

      if (isPro) return with_(FreeBodyFatState.unknown);
      // The free photo goes with the free weeks of AI: the tape is what is left.
      if (ref.watch(freeAiStateProvider) == FreeAiState.ended) {
        return with_(FreeBodyFatState.used);
      }
      // The server is asked only when its answer could change the card.
      if (with_(FreeBodyFatState.available) == BodyFatPrompt.none &&
          with_(FreeBodyFatState.used) == BodyFatPrompt.none) {
        return BodyFatPrompt.none;
      }
      final answer = ref.watch(freeBodyFatStateProvider).value;
      return with_(answer != null && answer.owner == token
          ? answer.state
          : FreeBodyFatState.unknown);
    } catch (_) {
      unawaited(ErrorTelemetry.logEvent('body_fat_prompt_build_failed'));
      return BodyFatPrompt.none;
    }
  }

  /// The X: every form stays away for [kBodyFatPromptSnoozeDays] days. Writes
  /// nothing without a session owner.
  Future<void> dismiss() async {
    if (HiveUserSession.currentOwnerFullId == null) return;
    await MigratedKey.write(_dismissedKey, istTodayStr());
    ref.invalidateSelf();
  }
}

final bodyFatPromptProvider =
    NotifierProvider<BodyFatPromptNotifier, BodyFatPrompt>(
        BodyFatPromptNotifier.new);
