// OI-664 (diagnose c3e664): whether a legacy tag card of ONE coach reply is
// still open, so the reply's "Queued. Tap CONFIRM to log it." / "Queued. It
// logs in 5 seconds unless you tap SKIP." sentence is kept as written
// (`settledReplyText(tagLive:)`). The tag cards live in memory only and are
// removed once they settle, so nothing here is durable: after a restart, and
// for a reply restored from the cloud, the answer is false and the sentence
// reads the neutral word.
library;

import 'package:icanbefitter/core/utils/ist_date.dart';

import '../models/tool_intent.dart';
import '../providers/ai_coach_provider.dart';
import 'coach_ask.dart';
import 'queued_line_settlement.dart';

/// The text a coach reply bubble shows (B-pass d4bdf2a91 findings 4 and 5):
/// the ONE place that wires a message's fields into `settledReplyText`, so the
/// chat area holds a single call and the behavioural tests run this very
/// function. One clock for every family: [clock], else the app's `nowWall`
/// seam (the tile row's own `date` is written from that seam too).
String coachBubbleText({
  required ChatMessage message,
  required List<ToolIntent> intents,
  required Set<String> expected,
  required Set<String> covered,
  required List<PendingLogAction> actions,
  required WorkoutDraft? draft,
  DateTime Function()? clock,
}) {
  if (message.isUser) return message.text;
  final now = clock ?? nowWall;
  final via = coachTagLiveVia(
    replyKey: message.replyKey,
    expected: expected,
    covered: covered,
    actions: actions,
    draft: draft,
    typedLive: () => anyLinkedIntentLive(message.toolIntents, intents),
    now: now(),
  );
  var text = settledReplyText(
    text: message.text,
    refs: message.toolIntents,
    liveIntents: intents,
    repliedAt: message.timestamp,
    turnAt: message.turnAt,
    clock: now,
    tagLive: via != CoachTagLive.none,
  );
  if (via == CoachTagLive.covered) text = _waitsForTap(text);
  return coachButtonWords(text);
}

/// The card that took the tag's place waits for a tap, so it does NOT log in
/// 5 seconds.
String _waitsForTap(String text) {
  for (final s in findQueuedSpans(text).reversed) {
    if (s.family != QueuedFamily.tag) continue;
    if (!text.substring(s.start, s.end).contains('5')) continue;
    text = text.replaceRange(s.start, s.end, tagLines.first);
  }
  return text;
}

/// What keeps a tag sentence of a reply open.
enum CoachTagLive { expected, action, draft, covered, none }

/// Pure. A tag sentence of the reply [replyKey] is LIVE when:
///  * the reply's cards are still to be created ([expected] holds the key);
///  * a card of that reply in [actions] (the UNFILTERED provider list) is
///    neither logged nor dismissed, and is not a food card past its hour;
///  * the workout [draft] is that reply's and is not saved (a failed card
///    stays on screen with Retry), or the card held behind it is that reply's;
///  * a tag action of that reply was dropped because a typed card covers it
///    ([covered]) AND a typed card linked to the reply is still live
///    ([typedLive], asked only then).
CoachTagLive coachTagLiveVia({
  required String? replyKey,
  required Set<String> expected,
  required Set<String> covered,
  required List<PendingLogAction> actions,
  required WorkoutDraft? draft,
  required bool Function() typedLive,
  required DateTime now,
}) {
  final key = replyKey;
  if (key == null) return CoachTagLive.none;
  if (expected.contains(key)) return CoachTagLive.expected;
  for (final a in actions) {
    if (a.replyKey != key) continue;
    if (a.isLogged || a.isDismissed || a.isStaleFood(now)) continue;
    return CoachTagLive.action;
  }
  final d = draft;
  if (d != null) {
    if (d.replyKey == key && !isSavedDraftStatus(d.status)) {
      return CoachTagLive.draft;
    }
    if (d.heldReplyKey == key) return CoachTagLive.draft;
  }
  return covered.contains(key) && typedLive()
      ? CoachTagLive.covered
      : CoachTagLive.none;
}

/// [coachTagLiveVia], yes or no.
bool coachTagLiveFor({
  required String? replyKey,
  required Set<String> expected,
  required Set<String> covered,
  required List<PendingLogAction> actions,
  required WorkoutDraft? draft,
  required bool Function() typedLive,
  required DateTime now,
}) =>
    coachTagLiveVia(
      replyKey: replyKey,
      expected: expected,
      covered: covered,
      actions: actions,
      draft: draft,
      typedLive: typedLive,
      now: now,
    ) !=
    CoachTagLive.none;
