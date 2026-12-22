// AS3a: the open proposals, wired once for both places. Plan
// docs/plans/athlete-state-as3a-proposals.md, D5. Mounted only behind
// `ProposalsFlag.enabled` (Home: limit 1; the Captain's Log: limit 3).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/proposal_decisions_provider.dart';
import '../providers/proposals_provider.dart';
import '../services/proposal_catalogue.dart';
import '../services/proposal_engine.dart';
import 'proposal_card.dart';
import 'stopped_proposals.dart' show showProposalLine;

class ProposalCards extends ConsumerWidget {
  const ProposalCards({
    super.key,
    required this.limit,
    this.variant = WardCardVariant.standard,
    this.padding = EdgeInsets.zero,
  });

  final int limit;
  final WardCardVariant variant;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(proposalsProvider).take(limit).toList();
    if (open.isEmpty) return const SizedBox.shrink();
    final decisions = ref.read(proposalDecisionsProvider.notifier);
    return Padding(
      padding: padding,
      child: Column(
        children: [
          for (final p in open)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ProposalCard(
                key: ValueKey('proposal_${p.code.name}'),
                proposal: p,
                variant: variant,
                onDecide: (code, key, kind, {variant}) {
                  bool record() {
                    final done =
                        decisions.decide(code, key, kind, variant: variant);
                    if (done && kind == ProposalDecisionKind.stop) {
                      // The way back is on another screen than Home.
                      showProposalLine(context, ProposalCopy.stopped);
                    }
                    return done;
                  }

                  // A no is never gated, nor is a card open to everyone.
                  if (kind != ProposalDecisionKind.accepted ||
                      !needsWeeklyCheck(code)) {
                    return record();
                  }
                  // PRO may have run out since the card was drawn. The gate
                  // answers before it returns: this key is not one the server
                  // verifies.
                  var recorded = false;
                  unawaited(ref.read(subscriptionServiceProvider).gateAndVerify(
                        AppConstants.featureWeeklyCheck,
                        onPro: () => recorded = record(),
                        onFree: () {
                          if (!context.mounted) return;
                          showPaywallSheet(context,
                              feature: ProposalCopy.paywallFeature);
                        },
                      ));
                  return recorded;
                },
              ),
            ),
        ],
      ),
    );
  }
}
