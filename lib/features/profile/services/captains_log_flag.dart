// AS2b1 (OI-299): the flag the Captain's Log ships dark behind (design
// principle 6). Plan docs/plans/athlete-state-as2b-captains-log-screen.md, D8.

import 'package:icanbefitter/core/services/hive_service.dart';

/// `configBox['enable_captains_log']`, default OFF.
const String kCaptainsLogFlag = 'enable_captains_log';

/// Only a stored bool `true` reads ON: an absent key, any other value, an
/// unopened box and a missing Hive all read OFF. While OFF the Reports card has
/// its three rows, the route answers `/profile` and `captainsLogProvider` is
/// never created.
///
/// The debug-only dev panel is the only writer, so a release build cannot turn
/// it on; sign-out clears `configBox`. Display only: nothing stored or synced
/// depends on it. The flip is its own commit and DELETES this file
/// (`docs/ship_dark_pending_review.yaml`).
class CaptainsLogFlag {
  CaptainsLogFlag._();

  /// The write beside the read, so the two cannot disagree on the value.
  static Future<void> debugSet(bool on) async {
    final box = HiveService.instance.configBox;
    if (on) {
      await box.put(kCaptainsLogFlag, true);
    } else {
      await box.delete(kCaptainsLogFlag);
    }
  }

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(kCaptainsLogFlag) == true;
    } catch (_) {
      return false; // no Hive, an unopened box: OFF
    }
  }
}
