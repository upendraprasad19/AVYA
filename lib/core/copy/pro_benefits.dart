import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/services/day_swap/day_swap_allowance.dart';
import 'package:icanbefitter/core/services/sick_days/sick_days_rules.dart';

/// What PRO gives, the one list every PRO sheet draws. A line stands here only
/// while code makes it true for PRO and not for free; its numbers are that
/// code's (docs/plans/2026-12-30-free-template-limit.md has the table).
abstract final class ProBenefits {
  static const newPlans =
      'New plans after week 4, for every phase, with no end point';
  static const coachMessages =
      '${AppConstants.proAiMessagesPerDay} coach messages a day, '
      'not ${AppConstants.freeAiMessagesPerDay}';
  static const coachChangesPlan = 'A coach that can change your plan in chat';
  static const coachMedia = 'Photos and videos in the coach chat';
  static const scans = '${AppConstants.proScanMealPerDay} meal scans and '
      '${AppConstants.proCartAuditorPerDay} cart scans a day, '
      'not ${AppConstants.freeScanMealPerDay} and '
      '${AppConstants.freeCartAuditorPerDay}';
  static const weeklyReport = 'Weekly AI nutrition report';
  static const progressReview = 'A written Progress Review every month';
  static const suggestions =
      'Suggestions from your own logs for food, calories and training';
  static const templates = 'As many templates of your own as you like';
  // The 3 is the database's (test/contracts/server_constants_parity_test.dart).
  static const photos = 'Progress photos with no weekly limit & '
      'up to 3 body fat estimates a day';
  static const daySwaps = '${DaySwapAllowance.proLimit} day swaps a week, '
      'not ${DaySwapAllowance.freeLimit}';
  static const diet =
      'Low carb and keto targets, and supplements in your diet plan';
  static const alerts = 'Protein and plateau alerts';
  static const sickDays = '$kSickProtectedPro protected sick days in '
      '$kSickWindowDays, not $kSickProtectedFree';

  static const all = [
    newPlans,
    coachMessages,
    coachChangesPlan,
    scans,
    progressReview,
    weeklyReport,
    suggestions,
    coachMedia,
    photos,
    templates,
    daySwaps,
    diet,
    alerts,
    sickDays,
  ];

  /// The short pitch of the sheet about the next phase.
  static const phasePitch = [
    newPlans,
    coachChangesPlan,
    progressReview,
    weeklyReport,
    coachMessages,
  ];
}
