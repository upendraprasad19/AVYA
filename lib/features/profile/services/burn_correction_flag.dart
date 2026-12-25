// AS4a-4: the switch of the calorie cards (N2, N5). Plan
// docs/plans/athlete-state-as4a4-burn-cards.md, D6. A correction that is stored
// already stays in force without it: one phone's switch must not decide a
// number that syncs.

import 'package:icanbefitter/core/services/hive_service.dart';

/// `configBox['enable_burn_correction']`, default OFF, also on a read error.
/// The debug-only dev panel is the only writer; sign-out clears `configBox`.
class BurnCorrectionFlag {
  BurnCorrectionFlag._();

  static const String _key = 'enable_burn_correction';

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
