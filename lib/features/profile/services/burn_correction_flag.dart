// AS4a-4: the switch of the calorie cards (N2, N5). Plan
// docs/plans/athlete-state-as4a4-burn-cards.md, D6. A correction that is stored
// already stays in force without it: one phone's switch must not decide a
// number that syncs.

import 'package:icanbefitter/core/services/hive_service.dart';

import 'goal_change_stamp_flag.dart';
import 'proposals_flag.dart';

/// `configBox['enable_burn_correction']`, default OFF, also on a read error.
/// The debug-only dev panel is the only writer; sign-out clears `configBox`.
class BurnCorrectionFlag {
  BurnCorrectionFlag._();

  static const String _key = 'enable_burn_correction';

  /// The stored switch alone, for the dev panel.
  static bool get stored {
    try {
      return HiveService.instance.configBox.get(_key) == true;
    } catch (_) {
      return false;
    }
  }

  /// Without the goal-change stamp a new goal does not restart the window, and
  /// the weight is held against the pace of a goal it was not logged under.
  static bool get enabled =>
      stored && ProposalsFlag.enabled && GoalChangeStampFlag.enabled;

  static Future<void> debugSet(bool on) => on
      ? HiveService.instance.configBox.put(_key, true)
      : HiveService.instance.configBox.delete(_key);
}
