// AS1b2 (OI-306, device half): the flag the goal-change stamp ships dark
// behind (design principle 6: the stamp reaches the coach's prompt through
// the snapshot key `goal_changed_at`, and a prompt-visible change ships off).
// Plan docs/plans/athlete-state-as1b2.md, Design 2.

import 'package:icanbefitter/core/services/hive_service.dart';

import 'goal_change_stamp.dart';

/// `configBox['enable_goal_change_stamp']`, default OFF.
///
/// Only a stored `true` reads ON: an absent key, a stored `false`, any other
/// value, an unopened box and a missing Hive (a pure unit test) all read OFF.
/// While OFF the product readers (`ProfileWriteService`, the coach's goal
/// switch in `tool_dispatcher.dart`, the coach snapshot's `_getGoalChangedAt`;
/// since AS6d-2 the profile push and the two merges of a cloud profile) run the
/// code they ran before the stamp, and no stamp of the cloud is taken.
/// Turning it on needs the column `user_profile.goal_changed_at`: without it
/// every profile push is refused.
///
/// The debug-only dev panel is the only writer (its toggle is the one caller
/// of [debugSet]), so a release build cannot turn it on. `configBox` is
/// cleared at sign-out, so the flag falls back to OFF there. The flip is its
/// own commit and DELETES this file (`docs/ship_dark_pending_review.yaml`,
/// OI-306).
class GoalChangeStampFlag {
  GoalChangeStampFlag._();

  /// The write of the flag, beside its read so the two cannot disagree on the
  /// stored value (B-pass of AS1b2, finding 4: a toggle that stored the String
  /// `'true'` would show ON and leave every reader OFF). ON stores the bool
  /// `true`, the only value [enabled] reads as ON; OFF deletes the key. Called
  /// only by the dev panel's toggle.
  static Future<void> debugSet(bool on) async {
    final box = HiveService.instance.configBox;
    if (on) {
      await box.put(kGoalChangeStampFlag, true);
    } else {
      await box.delete(kGoalChangeStampFlag);
    }
  }

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(kGoalChangeStampFlag) == true;
    } catch (_) {
      return false; // no Hive, an unopened box: OFF
    }
  }
}
