// AS6a: the switch of the coach's reading of the Captain's Log. Plan
// docs/plans/athlete-state-as6a-coach-reads-log.md, D2, D4.

import 'package:icanbefitter/core/services/hive_service.dart';

import 'captains_log_flag.dart';

/// `configBox['enable_coach_athlete_state']`, default OFF, also on a read error.
/// Needs the Captain's Log: the coach must not quote what the user cannot open.
/// The debug-only dev panel is the only writer; sign-out clears `configBox`.
class CoachAthleteStateFlag {
  CoachAthleteStateFlag._();

  static const String _key = 'enable_coach_athlete_state';

  /// The stored switch alone, for the dev panel.
  static bool get stored {
    try {
      return HiveService.instance.configBox.get(_key) == true;
    } catch (_) {
      return false;
    }
  }

  static bool get enabled => stored && CaptainsLogFlag.enabled;

  static Future<void> debugSet(bool on) => on
      ? HiveService.instance.configBox.put(_key, true)
      : HiveService.instance.configBox.delete(_key);
}
