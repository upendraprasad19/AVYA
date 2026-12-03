// lib/features/nutrition/services/move_meal_flags.dart
//
// Kill switch for moving ONE food out of a combined entry (programme step 5b,
// OI-558 item 6, CLAUDE.md 4.6). Same shape as DietPlanFlags:
// `configBox['disable_move_meal_item'] == true` removes the per-food scope
// list from the move sheet, which then moves whole entries only through
// `NutritionWriteService.moveMealLog` (the function the Edit Macros move has
// always called). Absent, unreadable or anything else = per-food move ON.
//
// Honest limits: a LOCAL configBox key with no remote lever; `clearAllData()`
// clears configBox at sign-out. A fleet-wide rollback is a build whose
// [perFoodEnabled] returns false. Removal is tracked on the OI board.
import 'package:icanbefitter/core/services/hive_service.dart';

class MoveMealFlags {
  MoveMealFlags._();

  static const String disableKey = 'disable_move_meal_item';

  /// True unless the kill switch is explicitly set. A missing or unopened box
  /// reads as ENABLED (pure unit tests have no Hive).
  static bool get perFoodEnabled {
    try {
      return HiveService.instance.configBox.get(disableKey) != true;
    } catch (_) {
      return true;
    }
  }
}
