// AS3a (design §4): which proposals are open today. Plan
// docs/plans/athlete-state-as3a-proposals.md, D3. PURE: values in, list out;
// it never writes.

import 'package:icanbefitter/core/utils/day_key.dart';

import 'proposal_catalogue.dart';

enum ProposalDecisionKind { accepted, notNow, tooMuch, stop, resume }

enum ProposalVariant { full, gentle }

/// What the user did with a proposal. The engine reads [code], [kind], [day]
/// and [seq]; the log (`proposal_decision_store.dart`) holds the rest.
class ProposalDecision {
  const ProposalDecision({
    required this.code,
    required this.key,
    required this.kind,
    required this.day,
    required this.seq,
    this.variant,
    this.id = '',
    this.payload = const {},
  });

  /// The event's id in the log (AS3b); empty for a decision built by hand.
  final String id;

  final ProposalCode code;
  final String key;
  final ProposalDecisionKind kind;

  /// Full or Gentle, for [ProposalDecisionKind.accepted] only.
  final ProposalVariant? variant;

  /// The IST day (`yyyy-MM-dd`) it was made on, never later than the server's
  /// day for one the cloud confirmed.
  final String day;

  /// The place in the log (`compareProposalEvents`).
  final int seq;

  /// What an accept set and what was there before (AS4a on); else empty.
  final Map<String, dynamic> payload;
}

/// The most proposals open at once.
const int kMaxOpenProposals = 3;

/// The open proposals: [candidates] less what the user's last decision per
/// code holds back, one per code, in catalogue order, at most three. Beside an
/// open T2 (the workouts are too long) there is no T3 (one muscle's sets are
/// not done): the last lifts of a day are often one muscle, and one cause gets
/// one card.
List<Proposal> openProposals({
  required List<Proposal> candidates,
  required List<ProposalDecision> decisions,
  required String todayKey,
}) {
  final last = _lastPerCode(decisions);
  final today = parseDayKey(todayKey);
  final seen = <ProposalCode>{};
  final open = [
    for (final p in candidates)
      if (seen.add(p.code) && !_heldBack(last[p.code], today)) p,
  ]..sort((a, b) => a.code.index.compareTo(b.code.index));
  if (open.any((p) => p.code == ProposalCode.t2)) {
    open.removeWhere((p) => p.code == ProposalCode.t3);
  }
  return open.take(kMaxOpenProposals).toList();
}

/// The stop of each code the user turned off and has not turned back on, in
/// catalogue order.
List<ProposalDecision> stoppedProposals(List<ProposalDecision> decisions) => [
      for (final d in _lastPerCode(decisions).values)
        if (d.kind == ProposalDecisionKind.stop) d,
    ]..sort((a, b) => a.code.index.compareTo(b.code.index));

/// The latest day, up to [todayKey], on which the user accepted a [code] card,
/// whatever was answered after it. Null: never, or not readable.
String? lastAcceptedOn(
    List<ProposalDecision> decisions, ProposalCode code, String todayKey) {
  String? last;
  for (final d in decisions) {
    if (d.code != code || d.kind != ProposalDecisionKind.accepted) continue;
    if (parseDayKey(d.day) == null || d.day.compareTo(todayKey) > 0) continue;
    if (last == null || d.day.compareTo(last) > 0) last = d.day;
  }
  return last;
}

/// Whether the user answered a card on [todayKey]: Home then shows no other one
/// until the next day. Turning a stopped one back on is no answer. The day is
/// [ProposalDecision.day], the earlier of the phone's and the server's: on a
/// phone whose clock is a day ahead an answer counts for yesterday once synced.
bool answeredAnyOn(List<ProposalDecision> decisions, String todayKey) =>
    decisions.any(
        (d) => d.day == todayKey && d.kind != ProposalDecisionKind.resume);

/// The user's last answer to [code], or null.
ProposalDecision? lastAnswerTo(
        ProposalCode code, List<ProposalDecision> decisions) =>
    _lastPerCode(decisions)[code];

/// Whether that answer still keeps the [code] card away on [todayKey]: for a
/// rule whose evidence costs something to work out. [openProposals] asks it
/// again.
bool heldBack(ProposalCode code, List<ProposalDecision> decisions,
        String todayKey) =>
    _heldBack(lastAnswerTo(code, decisions), parseDayKey(todayKey));

/// The user's last decision per code, by [ProposalDecision.seq]; of two with
/// one seq, the later in the list.
Map<ProposalCode, ProposalDecision> _lastPerCode(
    List<ProposalDecision> decisions) {
  final last = <ProposalCode, ProposalDecision>{};
  for (final d in decisions) {
    final held = last[d.code];
    if (held == null || d.seq >= held.seq) last[d.code] = d;
  }
  return last;
}

bool _heldBack(ProposalDecision? d, DateTime? today) {
  if (d == null) return false;
  switch (d.kind) {
    case ProposalDecisionKind.resume:
      return false;
    case ProposalDecisionKind.stop:
      return true;
    case ProposalDecisionKind.accepted:
    case ProposalDecisionKind.notNow:
    case ProposalDecisionKind.tooMuch:
      final day = parseDayKey(d.day);
      // No readable today: hold back (code review of PR 595, finding 8; a
      // declined card must not come straight back).
      if (today == null) return true;
      // An unreadable day, or one after today (a clock set back), holds
      // nothing back: the card may come back early, never stay away for good.
      if (day == null || day.isAfter(today)) return false;
      return today.difference(day).inDays < returnDaysOf(d.code);
  }
}
