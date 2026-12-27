// AS4a-4, plan docs/plans/athlete-state-as4a4-burn-cards.md, D3 to D5: what the
// decision log says of the calorie target: when the next card may come, and
// whether the first one is still to be had. PURE.

import 'package:icanbefitter/core/utils/day_key.dart';

import 'proposal_catalogue.dart';
import 'proposal_engine.dart';

/// The payload of an accepted N1, N2 or N5 beside `kProposalValueKey` (the
/// percent): the answers it was learned on, and the pair it replaced (0 for
/// none).
const String kCorrectionBasisKey = 'basis';
const String kWasPctKey = 'was_pct';
const String kWasBasisKey = 'was_basis';

/// Marks a "not now" that USE THE FORMULA recorded: the correction changed.
const String kWayBackKey = 'back';

/// The codes that move the correction of the burn.
const Set<ProposalCode> kCalorieCodes = {
  ProposalCode.n1,
  ProposalCode.n2,
  ProposalCode.n5,
};

/// Every accept that moves the calorie target: a slower pace too (AS8b).
const Set<ProposalCode> _targetCodes = {...kCalorieCodes, ProposalCode.n7};

/// IST days after a change of the target from which the way back toward the
/// formula (N5) may be offered: a step that was too much must not wait as long
/// as the next step.
const int kWayBackAfterDays = 14;

/// Whether the target changed too short a time ago for a [code] card, by an
/// accept or by a way back, whatever was answered after it: the weight needs
/// those days to show what it did.
bool calorieCardRests(
    ProposalCode code, List<ProposalDecision> decisions, String todayKey) {
  final today = parseDayKey(todayKey);
  if (today == null) return true;
  return decisions.any((d) {
    if (!_targetCodes.contains(d.code)) return false;
    if (d.kind != ProposalDecisionKind.accepted &&
        !d.payload.containsKey(kWayBackKey)) {
      return false;
    }
    final on = parseDayKey(d.day);
    if (on == null || on.isAfter(today)) return false;
    final days = code == ProposalCode.n5 && d.code != ProposalCode.n5
        ? kWayBackAfterDays
        : returnDaysOf(d.code);
    return today.difference(on).inDays < days;
  });
}

/// Whether the user has not taken a calorie correction yet: the first one is
/// free (founder, 2026-12-23). The way back to the formula (N5) is not one.
bool firstCorrectionIsFree(List<ProposalDecision> decisions) =>
    !decisions.any((d) =>
        d.kind == ProposalDecisionKind.accepted &&
        (d.code == ProposalCode.n1 || d.code == ProposalCode.n2));

/// The last accepted calorie card.
ProposalDecision? lastCalorieAccept(List<ProposalDecision> decisions) {
  ProposalDecision? last;
  for (final d in decisions) {
    if (d.kind == ProposalDecisionKind.accepted &&
        kCalorieCodes.contains(d.code) &&
        (last == null || d.seq >= last.seq)) {
      last = d;
    }
  }
  return last;
}
