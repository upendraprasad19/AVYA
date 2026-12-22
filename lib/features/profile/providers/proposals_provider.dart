// AS3a: the proposals open today. Plan
// docs/plans/athlete-state-as3a-proposals.md, D5.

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
import 'proposal_decisions_provider.dart';

/// Empty when signed out. Follows `calendarWeekProvider` for the IST day (the
/// rollover invalidates it at midnight, as it does for `captainsLogProvider`).
/// It does NOT watch the Captain's Log: each rule watches only what it needs,
/// and the fixture needs nothing.
final proposalsProvider = Provider.autoDispose<List<Proposal>>((ref) {
  final token = ref.watch(authUserIdTokenProvider);
  if (token == '<anon>') return const [];
  ref.watch(calendarWeekProvider);
  final decisions = ref.watch(proposalDecisionsProvider);
  return openProposals(
    candidates: raisable(
        fixtureProposals(
            debug: kDebugMode,
            reason: ProposalCopy.fixtureReason,
            fullChange: ProposalCopy.fixtureFull),
        // Read after the watch: every change of the log in the box, the first
        // read of an empty cloud too, rebuilds this provider.
        pulled: ProposalDecisionStore.pulled),
    decisions: decisions,
    todayKey: istTodayStr(),
  );
});
