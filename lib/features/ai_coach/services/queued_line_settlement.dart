// OI-654 (plan `docs/plan-reviews/oi654-655-coach-queued-line-caption.md`): a
// coach reply that says "Queued. Tap APPLY to log it." is the MODEL's own text
// (the server prompt prescribes the words, `write_claim_prompt.ts`), stored as
// is. The card it points at turns green after APPLY, but the sentence stayed in
// the chat for ever, asking for a tap that no longer exists. This file settles
// the SENTENCE at render time; nothing stored changes text.
//
//   * `queuedApplyLines` / `findQueuedSpans`: the closed list of prescribed
//     sentences (parity-tested against the server's detector) and the match,
//     which ports the detector's normaliser (strip `*`, `_`, backtick; fold
//     curly apostrophes; collapse whitespace; lower-case) and maps the span back
//     to the ORIGINAL text.
//   * `settleQueuedLines`: pure. Words from the facts of the linked intents.
//   * `settledReplyText`: the one entry the chat bubble calls; gathers the
//     facts (live provider state + the coach box markers) only for a reply that
//     holds a queued sentence.
//
// Kill switch `configBox['disable_queued_line_settle']` (read silently,
// unreadable = ON, cleared with the box at sign-out like every `disable_*`).
library;

import '../../../core/services/hive_service.dart';
import '../models/tool_intent.dart';
import '../models/tool_intent_ref.dart';

/// The prescribed "tap APPLY" sentences, exactly the server's:
/// `write_claim_detector.ts` `QUEUED_LINES` (apply_log, apply_confirm,
/// apply_each, apply_save, apply_swap, fc2). The legacy tag-card lines
/// ("... tap CONFIRM", "... unless you tap SKIP") answer a different card and
/// are NOT covered.
const List<String> queuedApplyLines = [
  'Queued. Tap APPLY to log it.',
  'Queued. Tap APPLY to confirm.',
  'Queued. Tap APPLY on each card.',
  'Queued. Tap APPLY to save it.',
  'Tap APPLY below to swap them.',
  "I've queued that below. Review the details and tap APPLY to confirm.",
];

/// The words a settled sentence becomes.
const String kQueuedSettledApplied = 'Applied.';
const String kQueuedSettledAppliedInPart = 'Applied in part.';
const String kQueuedSettledDismissed = 'Dismissed.';
const String kQueuedSettledNotApplied = 'Not applied.';

/// A reply with no link: every reply written before the link existed, every
/// cloud-restored row, a replayed reply with no card. It can never have a live
/// card (the link is written in the same put as the reply).
const String kQueuedSettledNoCard = 'That card is no longer open.';

const String kDisableQueuedLineSettleKey = 'disable_queued_line_settle';

/// True unless `configBox['disable_queued_line_settle']` is `true`.
bool get queuedLineSettleEnabled {
  try {
    return HiveService.instance.configBox.get(kDisableQueuedLineSettleKey) !=
        true;
  } catch (_) {
    return true;
  }
}

/// What is true of ONE linked intent right now.
enum IntentFact { applied, partial, dismissed, live, gone }

/// The facts a settled sentence is worded from.
class QueuedLineState {
  /// False for a reply that links no intent.
  final bool linked;
  final List<IntentFact> facts;
  const QueuedLineState({required this.linked, this.facts = const []});

  static const QueuedLineState unlinked = QueuedLineState(linked: false);
}

/// One matched sentence: `[start, end)` in the ORIGINAL text.
class QueuedSpan {
  final int start;
  final int end;
  const QueuedSpan(this.start, this.end);
}

final RegExp _ws = RegExp(r'\s');

/// The spans of every prescribed sentence in [text], in order, non-overlapping.
/// Ports `write_claim_detector.ts` `normalise` + `queuedLinesIn`: markdown
/// emphasis characters go, curly apostrophes become straight ones, a run of
/// whitespace is one space, case is ignored. The index map is per character
/// because stripping, collapsing and lower-casing change lengths.
List<QueuedSpan> findQueuedSpans(String text) {
  if (text.isEmpty) return const [];
  final norm = StringBuffer();
  final startOf = <int>[]; // per normalised unit: first original index
  final endOf = <int>[]; // per normalised unit: last original index
  var i = 0;
  while (i < text.length) {
    final ch = text[i];
    if (ch == '*' || ch == '_' || ch == '`') {
      i++;
      continue;
    }
    if (_ws.hasMatch(ch)) {
      var j = i;
      while (j + 1 < text.length && _ws.hasMatch(text[j + 1])) {
        j++;
      }
      norm.write(' ');
      startOf.add(i);
      endOf.add(j);
      i = j + 1;
      continue;
    }
    var out = (ch == '‘' || ch == '’') ? "'" : ch;
    out = out.toLowerCase();
    for (var k = 0; k < out.length; k++) {
      norm.write(out[k]);
      startOf.add(i);
      endOf.add(i);
    }
    i++;
  }
  final n = norm.toString();
  final found = <QueuedSpan>[];
  for (final line in queuedApplyLines) {
    final needle = line.toLowerCase();
    var at = n.indexOf(needle);
    while (at >= 0) {
      found.add(QueuedSpan(startOf[at], endOf[at + needle.length - 1] + 1));
      at = n.indexOf(needle, at + needle.length);
    }
  }
  found.sort((a, b) => a.start.compareTo(b.start));
  final out = <QueuedSpan>[];
  for (final s in found) {
    if (out.isNotEmpty && s.start < out.last.end) continue;
    out.add(s);
  }
  return out;
}

/// The one word for a settled sentence, or null while a card is still live.
String? _settledWord(QueuedLineState state) {
  if (!state.linked) return kQueuedSettledNoCard;
  final facts = state.facts;
  if (facts.isEmpty) return kQueuedSettledNoCard;
  if (facts.contains(IntentFact.live)) return null;
  final applied = facts.where((f) => f == IntentFact.applied).length;
  final partial = facts.contains(IntentFact.partial);
  if (partial || (applied > 0 && applied < facts.length)) {
    return kQueuedSettledAppliedInPart;
  }
  if (applied == facts.length) return kQueuedSettledApplied;
  if (facts.every((f) => f == IntentFact.dismissed)) {
    return kQueuedSettledDismissed;
  }
  return kQueuedSettledNotApplied;
}

/// Pure. [text] with every prescribed "tap APPLY" sentence replaced by the
/// word [state] calls for; byte for byte [text] when it holds no such sentence
/// or while a linked card is still live.
String settleQueuedLines(String text, {required QueuedLineState state}) {
  final spans = findQueuedSpans(text);
  if (spans.isEmpty) return text;
  final word = _settledWord(state);
  if (word == null) return text;
  final b = StringBuffer();
  var at = 0;
  for (final s in spans) {
    b.write(text.substring(at, s.start));
    b.write(word);
    at = s.end;
  }
  b.write(text.substring(at));
  return b.toString();
}

/// The fact for one linked intent. Markers first (they outlive the provider
/// state across a restart), then the live intent. Reads only what the screen
/// shows: a `pending` intent past its TTL still shows its APPLY card, so it
/// stays `live` here.
IntentFact intentFactOf({
  required ToolIntentRef ref,
  required ToolIntent? live,
  required bool hasDispatchedMarker,
  required bool hasDismissedMarker,
}) {
  if (hasDispatchedMarker) {
    return live?.outcomeNote != null ? IntentFact.partial : IntentFact.applied;
  }
  if (hasDismissedMarker) return IntentFact.dismissed;
  if (live == null) return IntentFact.gone;
  switch (live.status) {
    case ToolIntentStatus.executed:
      return live.outcomeNote != null
          ? IntentFact.partial
          : IntentFact.applied;
    case ToolIntentStatus.rejected:
      return IntentFact.dismissed;
    case ToolIntentStatus.pending:
    case ToolIntentStatus.confirming:
    case ToolIntentStatus.executing:
    case ToolIntentStatus.failed:
      return IntentFact.live;
    case ToolIntentStatus.expired:
      return IntentFact.gone;
  }
}

/// The text a reply bubble shows. Cheap for every ordinary reply (one scan, no
/// Hive read); the facts are gathered only when a prescribed sentence is there.
String settledReplyText({
  required String text,
  required List<ToolIntentRef> refs,
  required List<ToolIntent> liveIntents,
}) {
  if (!queuedLineSettleEnabled) return text;
  if (findQueuedSpans(text).isEmpty) return text;
  if (refs.isEmpty) {
    return settleQueuedLines(text, state: QueuedLineState.unlinked);
  }
  final facts = <IntentFact>[];
  for (final ref in refs) {
    ToolIntent? live;
    for (final i in liveIntents) {
      if (i.id == ref.id) {
        live = i;
        break;
      }
    }
    var dispatched = false;
    var dismissed = false;
    try {
      final box = HiveService.instance.coachBox;
      dispatched = box.get(dispatchedMarkerKey(ref.id)) != null;
      dismissed = box.get(dismissedMarkerKey(ref.id)) != null;
    } catch (_) {
      // An unreadable box is no marker: the live state decides.
    }
    facts.add(intentFactOf(
      ref: ref,
      live: live,
      hasDispatchedMarker: dispatched,
      hasDismissedMarker: dismissed,
    ));
  }
  return settleQueuedLines(text,
      state: QueuedLineState(linked: true, facts: facts));
}
