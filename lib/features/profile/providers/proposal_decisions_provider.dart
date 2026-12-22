// AS3a: what the user did with each proposal, held in memory until AS3b makes
// it durable. Plan docs/plans/athlete-state-as3a-proposals.md, D5.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/auth/providers/auth_invalidation_provider.dart';

import '../services/proposal_catalogue.dart';
import '../services/proposal_engine.dart';
import '../services/proposals_flag.dart';

/// Watches ONLY the auth token: a sign-out or another account empties it, and
/// no log, meal or calendar change rebuilds it (a derived provider would lose
/// every decision on the next write).
class ProposalDecisionsNotifier extends Notifier<List<ProposalDecision>> {
  String? _token;
  String? _owner;
  int _seq = 0;

  @override
  List<ProposalDecision> build() {
    _token = ref.watch(authUserIdTokenProvider);
    _owner = HiveUserSession.currentOwnerFullId;
    _seq = 0;
    return const [];
  }

  /// False when nothing was recorded: signed out, no or another owner, the
  /// flag off.
  bool decide(ProposalCode code, String key, ProposalDecisionKind kind,
      {ProposalVariant? variant}) {
    if (!ProposalsFlag.enabled || !ref.mounted) return false;
    if (_token == '<anon>' || _token != ref.read(authUserIdTokenProvider)) {
      return false;
    }
    final owner = HiveUserSession.currentOwnerFullId;
    if (owner == null || owner != _owner) return false;
    state = [
      ...state,
      ProposalDecision(
        code: code,
        key: key,
        kind: kind,
        variant: kind == ProposalDecisionKind.accepted ? variant : null,
        day: istTodayStr(),
        seq: ++_seq,
      ),
    ];
    return true;
  }
}

final proposalDecisionsProvider =
    NotifierProvider<ProposalDecisionsNotifier, List<ProposalDecision>>(
        ProposalDecisionsNotifier.new);
