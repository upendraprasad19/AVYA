// AS6a: the switch of the coach's reading of the Captain's Log. Plan
// docs/plans/athlete-state-as6a-coach-reads-log.md, D2, D4.

import 'package:icanbefitter/core/services/hive_service.dart';

/// `configBox['enable_coach_athlete_state']`, default OFF, also on a read error.
/// The debug-only dev panel is the only writer; sign-out clears `configBox`.
class CoachAthleteStateFlag {
  CoachAthleteStateFlag._();

  static const String _key = 'enable_coach_athlete_state';

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(_key) == true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> debugSet(bool on) => on
      ? HiveService.instance.configBox.put(_key, true)
      : HiveService.instance.configBox.delete(_key);
}
