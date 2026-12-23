// AS4b-2: the switch of the card "a diet plan from the foods you eat often"
// and of what its accept does. Plan
// docs/plans/athlete-state-as4b2-usual-foods.md.

import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';

import 'diet_plan_flags.dart';

/// `configBox['enable_learned_diet_plan']`, default OFF, also on a read error.
/// The debug-only dev panel is the only writer; sign-out clears `configBox`.
class LearnedDietPlanFlag {
  LearnedDietPlanFlag._();

  static const String _key = 'enable_learned_diet_plan';

  /// The stored switch alone, for the dev panel.
  static bool get stored {
    try {
      return HiveService.instance.configBox.get(_key) == true;
    } catch (_) {
      return false;
    }
  }

  /// The card, the line on the Diet Plan screen and the plan ask the same. Off
  /// with the legacy generator, which knows no usual foods.
  static bool get enabled =>
      stored && ProposalsFlag.enabled && DietPlanFlags.curatedEnabled;

  static Future<void> debugSet(bool on) => on
      ? HiveService.instance.configBox.put(_key, true)
      : HiveService.instance.configBox.delete(_key);
}
