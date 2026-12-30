/// Whether Home asks the user to refresh the body fat figure, and how
/// (plan docs/plans/body-fat-reminder.md). PURE: no Riverpod, no Hive.
library;

import 'measurement_prompt_rules.dart' show parseIstKeyStrict;

/// `freePhoto`: the one free photo estimate. `freeTape`: tape measurements once
/// that estimate is gone. `proPhoto`: the monthly ask of a PRO account.
enum BodyFatPrompt { none, freePhoto, freeTape, proPhoto }

/// What the server holds about the one free estimate. `noneLeft`: the attempts
/// are used up without a result, so no photo can be offered. `blockedToday`: the
/// day's tries are used up.
enum FreeBodyFatState { unknown, available, used, noneLeft, blockedToday }

/// A figure newer than this is not asked about again.
const int kBodyFatFigureFreshDays = 30;

/// How long a closed card stays closed; also how long a closed measurements
/// prompt keeps the tape card away.
const int kBodyFatPromptSnoozeDays = 30;

/// Days after onboarding before each form may appear.
const int kFreePhotoFromDays = 25;
const int kFreeTapeFromDays = 28;
const int kProPhotoFromDays = 7;

/// The card for these facts. Dates are IST day keys; one in the future counts as
/// absent. [figureFromAssessment]: the stored figure came from a photo or tape,
/// not typed. [tapePossible]: the formula has a sex and a height to work with.
/// [tapeDoneIst]: the day since which every size it needs has been measured.
BodyFatPrompt bodyFatPromptFor({
  required bool isPro,
  required FreeBodyFatState free,
  required bool adult,
  required String todayIst,
  required bool measurementsOn,
  required bool measurementPromptShowing,
  bool tapePossible = true,
  String? tapeDoneIst,
  String? onboardedIst,
  String? figureIst,
  bool figureFromAssessment = false,
  String? dismissedIst,
  String? measurementDismissedIst,
  String? measurementSkippedIst,
}) {
  final today = parseIstKeyStrict(todayIst);
  if (today == null) return BodyFatPrompt.none;

  int? daysSince(String? s) {
    final d = parseIstKeyStrict(s);
    return (d == null || d.isAfter(today)) ? null : today.difference(d).inDays;
  }

  bool within(String? s, int days) {
    final n = daysSince(s);
    return n != null && n < days;
  }

  if (within(dismissedIst, kBodyFatPromptSnoozeDays)) return BodyFatPrompt.none;
  final tenure = daysSince(onboardedIst);
  if (tenure == null) return BodyFatPrompt.none;
  final fresh = within(figureIst, kBodyFatFigureFreshDays);

  if (isPro) {
    return tenure >= kProPhotoFromDays && !fresh
        ? BodyFatPrompt.proPhoto
        : BodyFatPrompt.none;
  }
  switch (free) {
    case FreeBodyFatState.unknown:
    case FreeBodyFatState.blockedToday:
      return BodyFatPrompt.none;
    case FreeBodyFatState.available:
      // A typed figure does not put the free estimate off.
      return adult &&
              tenure >= kFreePhotoFromDays &&
              !(fresh && figureFromAssessment)
          ? BodyFatPrompt.freePhoto
          : BodyFatPrompt.none;
    case FreeBodyFatState.used:
    case FreeBodyFatState.noneLeft:
      final quiet = measurementPromptShowing ||
          within(measurementDismissedIst, kBodyFatPromptSnoozeDays) ||
          within(measurementSkippedIst, kBodyFatPromptSnoozeDays) ||
          // Already measured: the estimate was offered then.
          within(tapeDoneIst, kBodyFatFigureFreshDays);
      return measurementsOn &&
              tapePossible &&
              !quiet &&
              tenure >= kFreeTapeFromDays &&
              !fresh
          ? BodyFatPrompt.freeTape
          : BodyFatPrompt.none;
  }
}
