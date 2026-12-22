// AS3a: the proposals open today. Plan
// docs/plans/athlete-state-as3a-proposals.md, D5; who gets which, and the
// stopped ones: docs/plans/athlete-state-as3b2-pro-key.md.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show calendarWeekProvider;

import '../services/proposal_catalogue.dart';
import '../services/proposal_decision_store.dart';
import '../services/proposal_engine.dart';
import 'profile_provider.dart' show subscriptionInfoProvider;
import 'proposal_decisions_provider.dart';

/// What the rules raise today, before the user's tier and decisions are asked.
/// Each landing that brings a rule adds it here.
final proposalCandidatesProvider =
    Provider.autoDispose<List<Proposal>>((ref) => fixtureProposals(
        debug: kDebugMode,
        reason: ProposalCopy.fixtureReason,
        fullChange: ProposalCopy.fixtureFull));

/// Empty when signed out. Follows `calendarWeekProvider` for the IST day (the
/// rollover invalidates it at midnight, as it does for `captainsLogProvider`)
/// and PRO, so a purchase or a lapse shows or hides the cards at once.
/// It does NOT watch the Captain's Log: each rule watches only what it needs.
final proposalsProvider = Provider.autoDispose<List<Proposal>>((ref) {
  final token = ref.watch(authUserIdTokenProvider);
  if (token == '<anon>') return const [];
  ref.watch(calendarWeekProvider);
  final decisions = ref.watch(proposalDecisionsProvider);
  return openProposals(
    // A card this user cannot get is dropped here, before it could take one
    // of the open places.
    candidates: raisable(ref.watch(proposalCandidatesProvider),
        // Read after the watch: every change of the log in the box, the first
        // read of an empty cloud too, rebuilds this provider.
        pulled: ProposalDecisionStore.pulled,
        pro: ref.watch(subscriptionInfoProvider.select((s) => s.isPro))),
    decisions: decisions,
    todayKey: istTodayStr(),
  );
});

/// The suggestions the user turned off, of those they can get: to turn one
/// back on must not promise a card that cannot come. The others return to the
/// list with PRO. Signed out, the decisions are empty, and so is this.
final stoppedProposalsProvider =
    Provider.autoDispose<List<ProposalDecision>>((ref) {
  final pro = ref.watch(subscriptionInfoProvider.select((s) => s.isPro));
  return [
    for (final d in stoppedProposals(ref.watch(proposalDecisionsProvider)))
      if (availableTo(d.code, pro: pro)) d,
  ];
});
