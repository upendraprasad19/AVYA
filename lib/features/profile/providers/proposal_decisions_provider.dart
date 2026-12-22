// AS3a, durable since AS3b-1: what the user did with each proposal. Plans
// docs/plans/athlete-state-as3a-proposals.md (D5) and
// docs/plans/athlete-state-as3b1-decision-log.md (D2).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/sync_service.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';

import '../services/proposal_catalogue.dart';
import '../services/proposal_decision_store.dart';
import '../services/proposal_engine.dart';
import '../services/proposals_flag.dart';

/// The log of [ProposalDecisionStore], in order. Watches ONLY the auth token
/// and the log's own key: no meal or calendar change rebuilds it.
class ProposalDecisionsNotifier extends Notifier<List<ProposalDecision>> {
  String? _token;

  /// The user of both the token and the open boxes; null while they disagree
  /// (signed out, an account switch under way).
  String? _owner;

  @override
  List<ProposalDecision> build() {
    _token = ref.watch(authUserIdTokenProvider);
    final owner = HiveUserSession.currentOwnerFullId;
    _owner = owner == _token ? owner : null;
    if (_owner == null) return const [];
    final sub = ProposalDecisionStore.changes()?.listen((_) {
      // Always a new list, so a change of the log that adds no decision (the
      // first read of an empty cloud) reaches `proposalsProvider` too.
      if (ref.mounted && _isMine) state = ProposalDecisionStore.ordered();
    }, onError: (Object _) {});
    ref.onDispose(() => sub?.cancel());
    return ProposalDecisionStore.ordered();
  }

  bool get _isMine =>
      _owner != null && HiveUserSession.currentOwnerFullId == _owner;

  /// False when nothing was recorded: signed out, no or another owner, the
  /// flag off. The state changes at once; the box and the cloud follow.
  bool decide(ProposalCode code, String key, ProposalDecisionKind kind,
      {ProposalVariant? variant, Map<String, dynamic> payload = const {}}) {
    if (!ProposalsFlag.enabled || !ref.mounted) return false;
    if (_token != ref.read(authUserIdTokenProvider) || !_isMine) return false;
    final event = ProposalDecisionStore.add(code, key, kind,
        variant: variant, payload: payload);
    state = ProposalDecisionStore.ordered();
    unawaited(_store(event, _owner!));
    return true;
  }

  static Future<void> _store(Map<String, dynamic> event, String owner) async {
    if (!await ProposalDecisionStore.append(event, expectedOwner: owner)) {
      return;
    }
    await SyncService.instance.syncProposalDecisions(owner);
  }
}

final proposalDecisionsProvider =
    NotifierProvider<ProposalDecisionsNotifier, List<ProposalDecision>>(
        ProposalDecisionsNotifier.new);
