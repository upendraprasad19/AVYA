// AS6e-1b (OI-300): the flag the Progress Review in the app ships dark behind.
// Plan docs/plans/athlete-state-as6e1b-review-app.md.

import 'package:icanbefitter/core/services/hive_service.dart';

import 'captains_log_flag.dart';

/// `configBox['enable_progress_review']`, default OFF.
const String kProgressReviewFlag = 'enable_progress_review';

/// ON only when a stored bool `true` AND the Captain's Log flag is on (a review
/// is written from the log): an absent key, any other value, an unopened box and
/// a missing Hive read OFF. While OFF nothing of a review is read, asked for or
/// drawn.
///
/// The debug-only dev panel is the only writer; sign-out clears `configBox`. The
/// flip is its own commit and DELETES this file
/// (`docs/ship_dark_pending_review.yaml`).
class ProgressReviewFlag {
  ProgressReviewFlag._();

  /// The write beside the read, so the two cannot disagree on the value.
  static Future<void> debugSet(bool on) async {
    final box = HiveService.instance.configBox;
    if (on) {
      await box.put(kProgressReviewFlag, true);
    } else {
      await box.delete(kProgressReviewFlag);
    }
  }

  /// The stored switch alone, without the Captain's Log: for the dev panel,
  /// which must be able to clear it whatever the log's flag says.
  static bool get stored {
    try {
      return HiveService.instance.configBox.get(kProgressReviewFlag) == true;
    } catch (_) {
      return false;
    }
  }

  static bool get enabled {
    try {
      return HiveService.instance.configBox.get(kProgressReviewFlag) == true &&
          CaptainsLogFlag.enabled;
    } catch (_) {
      return false; // no Hive, an unopened box: OFF
    }
  }
}
