// AS3a (design §4, principle 6): the flag the proposal card ships dark behind.
// Plan docs/plans/athlete-state-as3a-proposals.md, D6.

import 'package:icanbefitter/core/services/hive_service.dart';

import 'captains_log_flag.dart';

/// `configBox['enable_proposals']`, default OFF.
const String kProposalsFlag = 'enable_proposals';

/// ON only when a stored bool `true` AND the Captain's Log flag is on: an
/// absent key, any other value, an unopened box and a missing Hive read OFF.
/// While OFF no proposal provider is created and neither Home nor the
/// Captain's Log draws a card.
///
/// The debug-only dev panel is the only writer; sign-out clears `configBox`.
/// It must not flip before AS3b (the decision log) has merged: until then a
/// decision lasts until the app is closed. The flip is its own commit and
/// DELETES this file (`docs/ship_dark_pending_review.yaml`).
class ProposalsFlag {
  ProposalsFlag._();

  /// The write beside the read, so the two cannot disagree on the value.
  static Future<void> debugSet(bool on) async {
    final box = HiveService.instance.configBox;
    if (on) {
      await box.put(kProposalsFlag, true);
    } else {
      await box.delete(kProposalsFlag);
    }
  }

  /// The stored switch alone, without the Captain's Log: for the dev panel,
  /// which must be able to clear it whatever the log's flag says.
  static bool get stored {
    try {
      return HiveService.instance.configBox.get(kProposalsFlag) == true;
    } catch (_) {
      return false;
    }
  }

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(kProposalsFlag) == true &&
          CaptainsLogFlag.enabled;
    } catch (_) {
      return false; // no Hive, an unopened box: OFF
    }
  }
}
