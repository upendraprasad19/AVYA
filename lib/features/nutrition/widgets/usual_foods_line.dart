// AS4b-2 (plan docs/plans/athlete-state-as4b2-usual-foods.md, D3): says on the
// Diet Plan screen that new plans use the user's usual foods, with the way back.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart'
    show restoreCompletedTickProvider;
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/widgets/stopped_proposals.dart'
    show showProposalLine;

import '../providers/diet_plan_provider.dart';
import '../services/learned_diet_plan_flag.dart';
import '../services/usual_foods_for_plan.dart';

/// Nothing while the usual foods are off. It speaks of new plans only: the one
/// on screen may be older than the accept.
class UsualFoodsLine extends ConsumerWidget {
  const UsualFoodsLine({super.key});

  /// Off at once, and the card may come back after its days. Not a "stop": the
  /// user turned the foods off, not the suggestion.
  void _turnOff(BuildContext context, WidgetRef ref) {
    if (ref.read(proposalDecisionsProvider.notifier).decide(
        ProposalCode.n4, kUsualFoodsKey, ProposalDecisionKind.notNow)) {
      showProposalLine(context, ProposalCopy.usualFoodsOff);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!LearnedDietPlanFlag.enabled) return const SizedBox.shrink();
    if (!usualFoodsOn(ref.watch(proposalDecisionsProvider))) {
      return const SizedBox.shrink();
    }
    // The food type or the strategy may leave none of them, and a restore
    // brings the log back.
    final plan = ref.watch(dietPlanRequestProvider);
    ref.watch(restoreCompletedTickProvider);
    final some = usualFoodsForPlan(plan.foodType, plan.request).isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              some ? ProposalCopy.usualFoodsLine : ProposalCopy.usualFoodsNone,
              key: const ValueKey('usual_foods_line'),
              style: AppTypography.body
                  .copyWith(fontSize: 13, color: AppColors.textDim),
            ),
          ),
          TextButton(
            key: const ValueKey('usual_foods_turn_off'),
            onPressed: () => _turnOff(context, ref),
            style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
            child: Text(ProposalCopy.turnOff,
                style: AppTypography.bodySm.copyWith(
                    fontWeight: FontWeight.w700, color: AppColors.accent)),
          ),
        ],
      ),
    );
  }
}
