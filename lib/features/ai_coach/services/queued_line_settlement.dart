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
//   * `queuedApplyLeadIns`: the model does not always use a prescribed
//     sentence ("Queued. Tap APPLY on the card to log the curd and whey.",
//     diagnose `9d2c7f`). A sentence that STARTS with a lead-in is matched to
//     its FIRST sentence end, so a self-worded queued sentence is settled
//     too. A span that holds an unpaired `**`, `!!` or `++` takes the one
//     next to it along.
//   * `settleQueuedLines`: pure. Words from the facts of the linked intents.
//   * `settledReplyText`: the one entry the chat bubble calls; gathers the
//     facts (live provider state + the coach box markers) only for a reply that
//     holds a queued sentence.
//
// OI-664: three sentence FAMILIES, each settled from its own fact.
//   * apply: the six prescribed "tap APPLY" sentences, the self-worded
//     lead-ins, and the day-swap sentence the server serves only with its
//     write-claim rule switched off (`applyExtraLines`). Fact: the reply's
//     linked typed cards.
//   * tag: the two legacy tag-card sentences (`tagLines`: CONFIRM, SKIP). The
//     tag cards are in memory and unlinked, so the fact is a bool the chat
//     computes from the card providers (`tagLive`); every end state reads the
//     neutral word.
//   * tile: the two completion-tile sentences (`tileLines`). Fact:
//     `tileLiveOf` over `coachBox['completion_prompt_<IST day>']`.
//
// Kill switch `configBox['disable_queued_line_settle']` (read silently,
// unreadable = ON, cleared with the box at sign-out like every `disable_*`).
library;

import '../../../core/services/coach_card_outcome_outbox.dart';
import '../../../core/services/completion_prompt_store.dart';
import '../../../core/services/hive_service.dart';
import '../../../core/utils/ist_date.dart';
import '../models/tool_intent.dart';
import '../models/tool_intent_ref.dart';
import 'coach_action_log.dart';

/// The prescribed "tap APPLY" sentences, exactly the server's:
/// `write_claim_detector.ts` `QUEUED_LINES` (apply_log, apply_confirm,
/// apply_each, apply_save, apply_swap, fc2). The legacy tag-card lines
/// ("... tap CONFIRM", "... unless you tap SKIP") answer a different card:
/// they are [tagLines].
const List<String> queuedApplyLines = [
  'Queued. Tap APPLY to log it.',
  'Queued. Tap APPLY to confirm.',
  'Queued. Tap APPLY on each card.',
  'Queued. Tap APPLY to save it.',
  'Tap APPLY below to swap them.',
  "I've queued that below. Review the details and tap APPLY to confirm.",
];

/// OI-664: the day-swap sentence `day_swap_routing.ts` prescribes when the
/// server's write-claim rule is switched OFF (with it on, the default, the
/// server serves "Tap APPLY below to swap them.", one of the six). Matched as
/// an apply-family sentence: its card is a typed, linked intent.
const List<String> applyExtraLines = ["Confirm below and it's done."];

/// OI-664: the legacy tag-card sentences (`QUEUED_LINES` `confirm`, `skip`),
/// still prescribed by `write_claim_prompt.ts`.
const List<String> tagLines = [
  'Queued. Tap CONFIRM to log it.',
  'Queued. It logs in 5 seconds unless you tap SKIP.',
];

/// OI-664: the completion-tile sentences (`completion_tile_routing.ts`
/// `COMPLETION_TILE_REPLY_LINE`, `COMPLETION_TILE_FC2_AUTO_TEXT`).
const List<String> tileLines = [
  'Tap Complete workout on the tile below to finish today.',
  "Copy that. If today's workout is part way through, tap Complete workout on the tile below.",
];

/// The lead-ins of a queued sentence the model worded ITSELF instead of using a
/// prescribed one ("Queued. Tap APPLY on the card to log the curd and whey.",
/// "Queued. Tap APPLY to confirm the goal switch to cutting."; both read live,
/// diagnose `9d2c7f`). Lower case, in the normalised form `findQueuedSpans`
/// builds. A lead-in counts only at the START of a sentence and the span runs
/// to the END of that sentence, so the whole stale sentence is replaced.
/// "Tap APPLY below ..." is NOT a lead-in: the prompt also uses those words
/// for a reply with no card of its own, and its one prescribed sentence is in
/// the list above (plan review round 1).
const List<String> queuedApplyLeadIns = [
  'queued. tap apply',
  'queued! tap apply',
  'queued, tap apply',
];

/// A self-worded queued sentence longer than this (normalised characters) is
/// not one sentence the matcher understands: it is left as it is.
const int kQueuedVariantMaxLength = 160;

/// The words a settled sentence becomes.
const String kQueuedSettledApplied = 'Applied.';
const String kQueuedSettledAppliedInPart = 'Applied in part.';
const String kQueuedSettledDismissed = 'Dismissed.';
const String kQueuedSettledNotApplied = 'Not applied.';

/// The card says "No changes were made" (the dispatcher's `nothing_changed`).
const String kQueuedSettledNoChange = 'No changes were made.';

/// A reply with no link: every reply written before the link existed, every
/// cloud-restored row, a replayed reply with no card. It can never have a live
/// card (the link is written in the same put as the reply).
const String kQueuedSettledNoCard = 'That card is no longer open.';

/// A fresh reply that says "Queued" and made no card (nothing is waiting).
const String kQueuedSettledUnbacked =
    "I couldn't queue that. Please say it again.";

/// OI-664: a completion-tile sentence whose tile is not open (completed,
/// resolved, or never shown; the row does not record how it ended).
const String kQueuedSettledNoTile = 'That tile is no longer open.';

/// OI-664: how long a tile sentence stays as written while no tile row of its
/// own exists yet (the row is written after the bubble is built). NOT the
/// card TTL.
const Duration kTileSentenceGrace = Duration(minutes: 2);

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

/// What is true of ONE linked intent right now. `unrecorded` (OI-663) is a
/// card of a cloud-restored reply whose outcome the cloud does not hold: it
/// may have been applied (a push that never landed) or never tapped, so the
/// sentence keeps the neutral line.
enum IntentFact { applied, partial, noChange, dismissed, live, gone, unrecorded }

/// The facts a settled sentence is worded from.
class QueuedLineState {
  /// False for a reply that links no intent.
  final bool linked;
  final List<IntentFact> facts;

  /// True for a FRESH reply (younger than a card can live, `kToolIntentTtl`)
  /// that holds a "Queued. Tap APPLY" sentence and links NO card: the model
  /// said "queued" but made no card (diagnose `a4d6f1`, founder web check
  /// 2026-12-09), so there never was a card to be "no longer open".
  final bool unbacked;
  const QueuedLineState(
      {required this.linked, this.facts = const [], this.unbacked = false});

  static const QueuedLineState unlinked = QueuedLineState(linked: false);
  static const QueuedLineState unbackedFresh =
      QueuedLineState(linked: false, unbacked: true);
}

/// OI-664: which card a matched sentence points at.
enum QueuedFamily { apply, tag, tile }

/// One matched sentence: `[start, end)` in the ORIGINAL text.
class QueuedSpan {
  final int start;
  final int end;
  final QueuedFamily family;
  const QueuedSpan(this.start, this.end, [this.family = QueuedFamily.apply]);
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
  var lastWasSpace = false;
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
      // A run of spaces separated only by a stripped character is ONE space
      // (the server strips first, then collapses): extend the last unit.
      if (lastWasSpace) {
        endOf[endOf.length - 1] = j;
      } else {
        norm.write(' ');
        startOf.add(i);
        endOf.add(j);
      }
      lastWasSpace = true;
      i = j + 1;
      continue;
    }
    var out = (ch == '\u2018' || ch == '\u2019') ? "'" : ch;
    out = out.toLowerCase();
    lastWasSpace = false;
    for (var k = 0; k < out.length; k++) {
      norm.write(out[k]);
      startOf.add(i);
      endOf.add(i);
    }
    i++;
  }
  final n = norm.toString();
  final found = <QueuedSpan>[];
  final prescribed = <QueuedSpan>{};
  void exact(List<String> lines, QueuedFamily family) {
    for (final line in lines) {
      final needle = line.toLowerCase();
      var at = n.indexOf(needle);
      while (at >= 0) {
        final span = QueuedSpan(
            startOf[at], endOf[at + needle.length - 1] + 1, family);
        found.add(span);
        prescribed.add(span);
        at = n.indexOf(needle, at + needle.length);
      }
    }
  }

  exact(queuedApplyLines, QueuedFamily.apply);
  exact(applyExtraLines, QueuedFamily.apply);
  exact(tagLines, QueuedFamily.tag);
  exact(tileLines, QueuedFamily.tile);
  for (final leadIn in queuedApplyLeadIns) {
    var at = n.indexOf(leadIn);
    while (at >= 0) {
      final end = _variantSentenceEnd(text, n, startOf, endOf, at, leadIn);
      if (end != null && end > at) {
        found.add(QueuedSpan(startOf[at], endOf[end - 1] + 1));
      }
      at = n.indexOf(leadIn, at + leadIn.length);
    }
  }
  // Earliest first; of two spans with one start the SHORTER wins (a prescribed
  // sentence is never widened by the lead-in rule).
  found.sort((a, b) {
    final c = a.start.compareTo(b.start);
    return c != 0 ? c : a.end.compareTo(b.end);
  });
  final out = <QueuedSpan>[];
  for (final s in found) {
    if (out.isNotEmpty && s.start < out.last.end) {
      // A PRESCRIBED sentence that starts inside the span before it is part of
      // the same stale stretch: its tail must not stay behind. A self-worded
      // span never widens the one before it.
      // OI-664: only within ONE family (each family has its own fact).
      if (prescribed.contains(s) &&
          s.family == out.last.family &&
          s.end > out.last.end) {
        out[out.length - 1] = QueuedSpan(out.last.start, s.end, s.family);
      }
      continue;
    }
    out.add(s);
  }
  for (var i = 0; i < out.length; i++) {
    out[i] = _overUnpairedToken(
      text,
      out[i],
      i == 0 ? 0 : out[i - 1].end,
      i + 1 < out.length ? out[i + 1].start : text.length,
    );
  }
  return out;
}

/// The tokens `ChatBubble` renders in pairs (`**x**`, `!!x!!`, `++x++`). An
/// unpaired one is shown as text.
const List<String> _pairTokens = ['**', '!!', '++'];

/// [s] widened over ONE pair token next to it when the span holds an ODD
/// number of that token: `**Queued.** Tap APPLY on the card.` would otherwise
/// leave the opening `**` behind as text. An even number inside pairs with
/// itself and a span with none is wrapped as a whole (`**<sentence>**` stays
/// accented), so both are left alone. The partner is the token right before
/// the span, else the one right after; never past [floor] or [ceiling] (the
/// neighbouring spans).
QueuedSpan _overUnpairedToken(
    String text, QueuedSpan s, int floor, int ceiling) {
  var start = s.start;
  var end = s.end;
  for (final tok in _pairTokens) {
    var count = 0;
    var i = text.indexOf(tok, s.start);
    while (i >= 0 && i + tok.length <= s.end) {
      count++;
      i = text.indexOf(tok, i + tok.length);
    }
    if (count.isEven) continue;
    if (start - tok.length >= floor &&
        text.substring(start - tok.length, start) == tok) {
      start -= tok.length;
    } else if (end + tok.length <= ceiling &&
        text.substring(end, end + tok.length) == tok) {
      end += tok.length;
    }
  }
  return QueuedSpan(start, end, s.family);
}

const String _sentenceEnders = '.!?\u2026\u3002\u0964';

final RegExp _lineBreak = RegExp('[\\n\\r\\u2028\\u2029\\u0085]');

bool _hasLineBreak(String text, List<int> startOf, List<int> endOf, int unit) =>
    _lineBreak.hasMatch(text.substring(startOf[unit], endOf[unit] + 1));

final RegExp _letterOrDigit = RegExp(r'[\p{L}\p{N}\p{M}]', unicode: true);
const String _openBrackets = '([{';
const String _closeBrackets = ')]}';

/// The exclusive end (a normalised index) of the self-worded queued sentence
/// whose lead-in starts at [at], or null when this is not one: the lead-in is
/// not at the start of a sentence, is the start of a longer word, or the
/// sentence runs past [kQueuedVariantMaxLength] (counted from the lead-in).
///
/// START: the start of the text, after a line break, or when the nearest
/// character before it (spaces skipped) is not a letter, a digit, a comma or a
/// semicolon. So "Aye. Queued. ...", "- Queued. ..." and an emoji before it
/// are starts; "it says queued. tap apply ..." is prose.
///
/// END: the FIRST sentence end, whatever comes after it, so the span never
/// runs into the next sentence (a stale tail is better than a lost sentence).
/// An end is a `.`, `!`, `?`, `\u2026`, `\u3002` or `\u0964`, together with the
/// rest of its run (`...`, `!!`, `?!`, `!?`), except a lone `.` between two
/// digits ("1.5") and the `!!` that opens an accent token. A closing bracket or quote right after it is taken only when
/// it was opened inside the span. Also an end: a line break (kept), a closing
/// bracket that was not opened inside the span (kept), an emoji or symbol
/// (taken: it stands in for the full stop), a dash with a space before it
/// (kept), the end of the text (trailing whitespace is not taken). No abbreviation list, no look at the
/// next word: each of those let a span run into the next sentence (three review
/// rounds, diagnose `9d2c7f`); the cost is a stale tail after "approx. 200 g".
int? _variantSentenceEnd(String text, String n, List<int> startOf,
    List<int> endOf, int at, String leadIn) {
  var p = at - 1;
  var afterBreak = false;
  while (p >= 0 && n[p] == ' ') {
    if (_hasLineBreak(text, startOf, endOf, p)) afterBreak = true;
    p--;
  }
  if (p >= 0 && !afterBreak) {
    final prev = n[p];
    if (prev == ',' || prev == ';' || _letterOrDigit.hasMatch(prev)) {
      return null;
    }
  }
  final after = at + leadIn.length;
  if (after < n.length &&
      n[after] != ' ' &&
      !_sentenceEnders.contains(n[after]) &&
      n[after] != ',') {
    return null;
  }
  var depth = 0;
  var quotes = 0;
  int trimmed(int end) {
    while (end > after && n[end - 1] == ' ') {
      end--;
    }
    return end;
  }

  for (var k = after; k < n.length; k++) {
    if (k - at >= kQueuedVariantMaxLength) return null;
    final ch = n[k];
    if (ch == ' ') {
      if (_hasLineBreak(text, startOf, endOf, k)) return k;
      continue;
    }
    final cu = ch.codeUnitAt(0);
    if (_isPictographUnit(cu)) {
      // An emoji or a symbol used as the terminator, with every part of it.
      var e = k + 1;
      while (e < n.length && _isPictographUnit(n.codeUnitAt(e))) {
        e++;
      }
      return e;
    }
    if ((ch == '\u2013' || ch == '\u2014') && k > 0 && n[k - 1] == ' ') {
      return trimmed(k);
    }
    if (_openBrackets.contains(ch)) {
      depth++;
    } else if (_closeBrackets.contains(ch)) {
      if (depth == 0) return trimmed(k);
      depth--;
    } else if (ch == '"' || ch == '“' || ch == '”') {
      quotes++;
    } else if (_opensPairToken(n, k)) {
      k++; // both characters of the token
    } else if (_sentenceEnders.contains(ch) && !_isDecimalPoint(n, k)) {
      var e = k + 1;
      while (e < n.length && n[e] == ch) {
        e++;
      }
      // "?!" and "!?" are one end.
      if (e < n.length &&
          ((ch == '?' && n[e] == '!') || (ch == '!' && n[e] == '?'))) {
        e++;
      }
      while (e < n.length) {
        final c = n[e];
        if (_closeBrackets.contains(c) && depth > 0) {
          depth--;
        } else if ((c == '"' || c == '\u201D') && quotes.isOdd) {
          quotes++;
        } else {
          break;
        }
        e++;
      }
      return e;
    }
  }
  return trimmed(n.length);
}

/// The `!!` that OPENS an accent token (`!!the card!!`): a space before it and
/// a non-space after it. The same two characters before a space close one or
/// end a sentence.
bool _opensPairToken(String n, int k) =>
    n[k] == '!' &&
    k + 2 < n.length &&
    n[k + 1] == '!' &&
    (k == 0 || n[k - 1] == ' ') &&
    n[k + 2] != ' ' &&
    n[k + 2] != '!';

/// A UTF-16 unit of an emoji or symbol: a surrogate (a pair, a skin tone, a
/// flag), a variation selector, a zero-width joiner, the keycap mark U+20E3,
/// or U+2600-27BF. A lone
/// high surrogate takes only itself (the next unit is then not a surrogate).
bool _isPictographUnit(int cu) =>
    (cu >= 0xD800 && cu <= 0xDFFF) ||
    cu == 0xFE0E ||
    cu == 0xFE0F ||
    cu == 0x200D ||
    cu == 0x20E3 ||
    (cu >= 0x2600 && cu <= 0x27BF);

/// A lone `.` between two digits ("1.5", "7.30") is a decimal point.
bool _isDecimalPoint(String n, int k) =>
    n[k] == '.' &&
    k > 0 &&
    k + 1 < n.length &&
    _digit(n[k - 1]) &&
    _digit(n[k + 1]);

bool _digit(String c) => c.compareTo('0') >= 0 && c.compareTo('9') <= 0;

/// The one word for a settled sentence, or null while a card is still live.
String? _settledWord(QueuedLineState state) {
  if (state.unbacked) return kQueuedSettledUnbacked;
  if (!state.linked) return kQueuedSettledNoCard;
  final facts = state.facts;
  if (facts.isEmpty) return kQueuedSettledNoCard;
  if (facts.contains(IntentFact.live)) return null;
  // OI-663: the cloud cannot say "never applied", so one card with no
  // recorded outcome keeps the whole sentence neutral (never `Not applied.`).
  if (facts.contains(IntentFact.unrecorded)) return kQueuedSettledNoCard;
  if (facts.every((f) => f == IntentFact.noChange)) return kQueuedSettledNoChange;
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

/// Pure. [text] with every prescribed sentence replaced by the word its OWN
/// family's fact calls for (OI-664): an apply sentence by [state] (the linked
/// typed cards, including the unbacked and unlinked states, which are the
/// apply family's alone), a tag sentence by [tagLive], a tile sentence by
/// [tileLive]. Byte for byte [text] when it holds no such sentence, and a
/// sentence whose card is still live is kept as written.
String settleQueuedLines(
  String text, {
  required QueuedLineState state,
  bool tagLive = false,
  bool tileLive = false,
}) {
  final spans = findQueuedSpans(text);
  if (spans.isEmpty) return text;
  final applyWord = _settledWord(state);
  String? wordOf(QueuedFamily f) {
    switch (f) {
      case QueuedFamily.apply:
        return applyWord;
      case QueuedFamily.tag:
        return tagLive ? null : kQueuedSettledNoCard;
      case QueuedFamily.tile:
        return tileLive ? null : kQueuedSettledNoTile;
    }
  }

  final b = StringBuffer();
  var at = 0;
  for (final s in spans) {
    final word = wordOf(s.family);
    if (word == null) continue;
    b.write(text.substring(at, s.start));
    b.write(word);
    at = s.end;
  }
  b.write(text.substring(at));
  return b.toString();
}

/// OI-664. Pure: true while the completion tile a reply asked for is open.
///
/// [rows] are the candidate `completion_prompt_<day>` rows (the reply's IST
/// day and the next: a reply at 23:59 whose tile is written after midnight).
/// The reply's OWN tile is a row stamped at or after [replyAt] (`created_at`
/// is UTC, `reshow` restamps it; an older resolved row of the same day fails
/// this and cannot flash "no longer open" before the reshow write). Live: such
/// a row, unresolved, dated [todayIst] (the chat does not draw an unresolved
/// tile of a past day). No such row yet: live for [kTileSentenceGrace] after
/// [replyAt] (the row is written after the bubble is built), then not.
bool tileLiveOf({
  required Iterable<Map<dynamic, dynamic>> rows,
  required DateTime replyAt,
  required DateTime now,
  required String todayIst,
}) {
  var own = false;
  for (final row in rows) {
    final created = DateTime.tryParse('${row['created_at'] ?? ''}');
    if (created == null || created.isBefore(replyAt)) continue;
    own = true;
    if (row['resolved_at'] == null && row['date'] == todayIst) return true;
  }
  if (own) return false;
  final age = now.difference(replyAt);
  return !age.isNegative && age < kTileSentenceGrace;
}

/// The fact for one linked intent. Markers first (they outlive the provider
/// state across a restart), then the live intent. Reads only what the screen
/// shows: a `pending` intent past its TTL still shows its APPLY card, so it
/// stays `live` here.
///
/// [loggedResult] is the stored `CoachActionLog` result of the action (the six
/// list-applying types, the last three, 24 h): the standing record of a partly
/// applied or no-change action once the intent has left provider state (a
/// prune, an app restart). Null means "no record", read as a full success.
IntentFact intentFactOf({
  required ToolIntentRef ref,
  required ToolIntent? live,
  required bool hasDispatchedMarker,
  required bool hasDismissedMarker,
  String? loggedResult,
}) {
  IntentFact fromLog() {
    switch (loggedResult) {
      case CoachActionResult.appliedInPart:
      case CoachActionResult.changedNotFinished:
        return IntentFact.partial;
      case CoachActionResult.nothingChanged:
        return IntentFact.noChange;
      default:
        return IntentFact.applied;
    }
  }

  IntentFact fromExecuted(ToolIntent i) {
    if (i.outcomeNote != null) return IntentFact.partial;
    if (i.nothingChanged) return IntentFact.noChange;
    return IntentFact.applied;
  }

  if (hasDispatchedMarker) {
    return live != null && live.status == ToolIntentStatus.executed
        ? fromExecuted(live)
        : fromLog();
  }
  if (hasDismissedMarker) return IntentFact.dismissed;
  // OI-663: a cloud-restored row has no marker and no live intent; its ref
  // carries what the cloud recorded. A ref this device wrote has no outcome
  // and falls through to the rules above and below, unchanged.
  if (live == null && ref.outcome != null) {
    switch (ref.outcome) {
      case CoachCardOutcome.applied:
        return IntentFact.applied;
      case CoachCardOutcome.appliedInPart:
        return IntentFact.partial;
      case CoachCardOutcome.nothingChanged:
        return IntentFact.noChange;
      case CoachCardOutcome.dismissed:
        return IntentFact.dismissed;
      default:
        return IntentFact.unrecorded;
    }
  }
  if (live == null) return IntentFact.gone;
  switch (live.status) {
    case ToolIntentStatus.executed:
      return fromExecuted(live);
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

/// The text a reply bubble shows. Cheap for an ordinary reply: a pre-filter
/// (`_mayHoldQueuedLine`), then ONE scan of the text. The Hive reads (the kill
/// switch, the markers, the action log, the tile rows) happen only when a
/// prescribed sentence is found, and only for the families the text holds.
///
/// [tagLive] (OI-664): whether a legacy tag card of THIS reply is still open;
/// the chat computes it from the card providers (`coachTagLiveFor`). [turnAt]
/// is the turn's own time for the tile rule (a rebuilt bubble's [repliedAt]
/// carries a +1 s sort offset); it falls back to [repliedAt].
String settledReplyText({
  required String text,
  required List<ToolIntentRef> refs,
  required List<ToolIntent> liveIntents,
  DateTime? repliedAt,
  DateTime Function()? clock,
  bool tagLive = false,
  DateTime? turnAt,
}) {
  if (!_mayHoldQueuedLine(text)) return text;
  final spans = findQueuedSpans(text);
  if (spans.isEmpty) return text;
  if (!queuedLineSettleEnabled) return text;
  bool has(QueuedFamily f) => spans.any((s) => s.family == f);
  final now = (clock ?? DateTime.now)();

  var tileLive = false;
  if (has(QueuedFamily.tile)) {
    final replyAt = turnAt ?? repliedAt;
    if (replyAt != null) {
      final rows = <Map<dynamic, dynamic>>[];
      try {
        final box = HiveService.instance.coachBox;
        for (final day in [
          istDateStr(replyAt),
          istDateStr(replyAt.add(const Duration(days: 1))),
        ]) {
          final raw = box.get(CompletionPromptStore.keyFor(day));
          if (raw is Map) rows.add(raw);
        }
      } catch (_) {
        // An unreadable box is no row: the grace decides.
      }
      tileLive = tileLiveOf(
          rows: rows, replyAt: replyAt, now: now, todayIst: istDateStr(now));
    }
  }

  var state = QueuedLineState.unlinked;
  if (has(QueuedFamily.apply)) {
    if (refs.isEmpty) {
      // Diagnose a4d6f1: a reply younger than a card can live that links no
      // card never had one ("Queued" with no card made); an older one is a
      // stale row. The APPLY family only (OI-664): a tag or tile reply links
      // no typed card by design.
      final age = repliedAt == null ? null : now.difference(repliedAt);
      final fresh = age != null && !age.isNegative && age < kToolIntentTtl;
      state =
          fresh ? QueuedLineState.unbackedFresh : QueuedLineState.unlinked;
    } else {
      state = QueuedLineState(
          linked: true, facts: _factsOf(refs, liveIntents));
    }
  }
  return settleQueuedLines(text,
      state: state, tagLive: tagLive, tileLive: tileLive);
}

/// OI-664: whether a typed card linked by [refs] is still live (the same facts
/// the apply sentence is worded from). Read by `coachTagLiveFor`.
bool anyLinkedIntentLive(
        List<ToolIntentRef> refs, List<ToolIntent> liveIntents) =>
    refs.isNotEmpty &&
    _factsOf(refs, liveIntents).contains(IntentFact.live);

List<IntentFact> _factsOf(
    List<ToolIntentRef> refs, List<ToolIntent> liveIntents) {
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
    final needsLog = dispatched &&
        (live == null || live.status != ToolIntentStatus.executed);
    facts.add(intentFactOf(
      ref: ref,
      live: live,
      hasDispatchedMarker: dispatched,
      hasDismissedMarker: dismissed,
      loggedResult: needsLog ? CoachActionLog.storedResultOf(ref.id) : null,
    ));
  }
  return facts;
}

/// Every prescribed sentence holds one of the words "apply", "confirm", "skip"
/// or "tile" (OI-664: the tag and tile families). A text with none of the
/// characters the matcher strips (`*`, `_`, backtick) that contains none of
/// them (any case) cannot hold one, so it is skipped without a scan. A text
/// with such a character is scanned (markdown inside the word is absurd but
/// handled).
const List<String> _prefilterWords = ['apply', 'confirm', 'skip', 'tile'];

bool _mayHoldQueuedLine(String text) {
  if (text.length < 'tap apply'.length) return false;
  if (text.contains('*') || text.contains('_') || text.contains('`')) {
    return true;
  }
  final lower = text.toLowerCase();
  return _prefilterWords.any(lower.contains);
}
