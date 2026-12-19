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
/// While OFF the three product readers (`ProfileWriteService`, the coach's
/// goal switch in `tool_dispatcher.dart`, the coach snapshot's
/// `_getGoalChangedAt`) run the code they ran before this landing.
///
/// The debug-only dev panel is the only writer, so a release build cannot turn
/// it on. `configBox` is cleared at sign-out, so the flag falls back to OFF
/// there. The flip is its own commit and DELETES this file
/// (`docs/ship_dark_pending_review.yaml`, OI-306).
class GoalChangeStampFlag {
  GoalChangeStampFlag._();

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(kGoalChangeStampFlag) == true;
    } catch (_) {
      return false; // no Hive, an unopened box: OFF
    }
  }
}
