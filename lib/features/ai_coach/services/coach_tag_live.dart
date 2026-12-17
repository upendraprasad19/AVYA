// OI-664 (diagnose c3e664): whether a legacy tag card of ONE coach reply is
// still open, so the reply's "Queued. Tap CONFIRM to log it." / "Queued. It
// logs in 5 seconds unless you tap SKIP." sentence is kept as written
// (`settledReplyText(tagLive:)`). The tag cards live in memory only and are
// removed once they settle, so nothing here is durable: after a restart, and
// for a reply restored from the cloud, the answer is false and the sentence
// reads the neutral word.
library;

import '../providers/ai_coach_provider.dart';

/// Pure. A tag sentence of the reply [replyKey] is LIVE when:
///  * the reply's cards are still to be created ([expected] holds the key);
///  * a card of that reply in [actions] (the UNFILTERED provider list) is
///    neither logged nor dismissed, and is not a food card past its hour;
///  * the workout [draft] is that reply's and is not saved (a failed card
///    stays on screen with Retry), or the card held behind it is that reply's;
///  * a tag action of that reply was dropped because a typed card covers it
///    ([covered]) AND a typed card linked to the reply is still live
///    ([typedLive], asked only then).
bool coachTagLiveFor({
  required String? replyKey,
  required Set<String> expected,
  required Set<String> covered,
  required List<PendingLogAction> actions,
  required WorkoutDraft? draft,
  required bool Function() typedLive,
  required DateTime now,
}) {
  final key = replyKey;
  if (key == null) return false;
  if (expected.contains(key)) return true;
  for (final a in actions) {
    if (a.replyKey != key) continue;
    if (a.isLogged || a.isDismissed || a.isStaleFood(now)) continue;
    return true;
  }
  final d = draft;
  if (d != null) {
    if (d.replyKey == key && !isSavedDraftStatus(d.status)) return true;
    if (d.heldReplyKey == key) return true;
  }
  return covered.contains(key) && typedLive();
}
