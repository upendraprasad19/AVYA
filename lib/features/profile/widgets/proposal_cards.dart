// AS3a: the open proposals, wired once for both places. Plan
// docs/plans/athlete-state-as3a-proposals.md, D5. Mounted only behind
// `ProposalsFlag.enabled` (Home: limit 1; the Captain's Log: limit 3).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/proposal_decisions_provider.dart';
import '../providers/proposals_provider.dart';
import 'proposal_card.dart';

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
                onDecide: (code, key, kind, {variant}) =>
                    decisions.decide(code, key, kind, variant: variant),
              ),
            ),
        ],
      ),
    );
  }
}
