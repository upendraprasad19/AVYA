// AS4b-2 (plan docs/plans/athlete-state-as4b2-usual-foods.md, D3) and AS4b-3
// (athlete-state-as4b3-protein-meal.md, D3): what the Diet Plan screen says
// about an accepted diet plan suggestion, with the way back.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/features/profile/providers/proposal_decisions_provider.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/widgets/stopped_proposals.dart'
    show showProposalLine;

import '../providers/usual_plan_foods_provider.dart';
import '../services/diet_plan_flags.dart';
import '../services/diet_plan_shake.dart';
import '../services/usual_foods_for_plan.dart';

/// Nothing while the usual foods are off. How many of the plan's foods they are,
/// the ones with a star; a plan without any may be older than the accept.
class UsualFoodsLine extends ConsumerWidget {
  const UsualFoodsLine({super.key, this.foodIds = const []});

  /// The foods of the plan on the screen.
  final List<String> foodIds;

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
    if (!DietPlanFlags.curatedEnabled) return const SizedBox.shrink();
    if (!usualFoodsOn(ref.watch(proposalDecisionsProvider))) {
      return const SizedBox.shrink();
    }
    final usual = ref.watch(usualPlanFoodsProvider);
    final here = foodIds.where(usual.contains).length;
    return _PlanMemoryRow(
      name: 'usual_foods',
      // The shake alone is no food a new plan can be made of.
      line: usual.every(isSupplementShake)
          ? ProposalCopy.usualFoodsNone
          : here == 0
              ? ProposalCopy.usualFoodsLine
              : ProposalCopy.usualFoodsHere(here, foodIds.length),
      memory: ProposalCopy.usualFoodsLine,
      onTurnOff: () => _turnOff(context, ref),
    );
  }
}

/// AS4b-3: the same for the meal that new plans put more protein in.
class ProteinMealLine extends ConsumerWidget {
  const ProteinMealLine({super.key});

  /// Where the user stopped the suggestion for another meal, that stays the
  /// last word on suggestions.
  void _turnOff(BuildContext context, WidgetRef ref, String slot) {
    final stopped = lastAnswerTo(
                ProposalCode.n3, ref.read(proposalDecisionsProvider))
            ?.kind ==
        ProposalDecisionKind.stop;
    if (ref.read(proposalDecisionsProvider.notifier).decide(
        ProposalCode.n3,
        proteinMealKey(slot),
        stopped ? ProposalDecisionKind.stop : ProposalDecisionKind.notNow)) {
      showProposalLine(context, ProposalCopy.proteinMealOff);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!DietPlanFlags.curatedEnabled) return const SizedBox.shrink();
    final slot = proteinMealOn(ref.watch(proposalDecisionsProvider));
    if (slot == null) return const SizedBox.shrink();
    return _PlanMemoryRow(
      name: 'protein_meal',
      line: ProposalCopy.proteinMealLine(slot),
      memory: ProposalCopy.proteinMealLine(slot),
      onTurnOff: () => _turnOff(context, ref, slot),
    );
  }
}

class _PlanMemoryRow extends StatelessWidget {
  const _PlanMemoryRow({
    required this.name,
    required this.line,
    required this.memory,
    required this.onTurnOff,
  });

  final String name;
  final String line;

  /// What TURN OFF turns off, for a screen reader.
  final String memory;
  final VoidCallback onTurnOff;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                line,
                key: ValueKey('${name}_line'),
                style: AppTypography.body
                    .copyWith(fontSize: 13, color: AppColors.textDim),
              ),
            ),
            TextButton(
              key: ValueKey('${name}_turn_off'),
              onPressed: onTurnOff,
              style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
              child: Text(ProposalCopy.turnOff,
                  // Two of these rows can stand together.
                  semanticsLabel: '${ProposalCopy.turnOff}: $memory',
                  style: AppTypography.bodySm.copyWith(
                      fontWeight: FontWeight.w700, color: AppColors.accent)),
            ),
          ],
        ),
      );
}
