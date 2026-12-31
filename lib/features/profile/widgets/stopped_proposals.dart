// AS3b-2: the suggestions the user turned off ("Don't suggest this"), each with
// the way back. Plan docs/plans/athlete-state-as3b2-pro-key.md, D3. Last on
// the Captain's Log.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/proposal_decisions_provider.dart';
import '../providers/proposals_provider.dart';
import '../services/proposal_catalogue.dart';
import '../services/proposal_engine.dart';
import '../services/proposal_name.dart';

/// One line after a suggestion was turned off or on.
void showProposalLine(BuildContext context, String line, {String? spot}) {
  if (!context.mounted) return;
  // Read now: the card may be gone when the action is tapped.
  final router = spot == null ? null : GoRouter.maybeOf(context);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    persist: false,
    action: router == null
        ? null
        : SnackBarAction(
            label: 'OPEN', onPressed: () => openEditProfile(router, spot)),
    content: Text(line,
        style: AppTypography.body.copyWith(color: AppColors.textPrimary)),
    backgroundColor: AppColors.card,
  ));
}

class StoppedProposals extends ConsumerWidget {
  const StoppedProposals({super.key});

  void _turnBackOn(BuildContext context, WidgetRef ref, ProposalCode code) {
    // The list as it is now: a second tap before the row is gone finds
    // nothing to turn on.
    for (final d in ref.read(stoppedProposalsProvider)) {
      if (d.code != code) continue;
      final recorded = ref
          .read(proposalDecisionsProvider.notifier)
          .decide(code, d.key, ProposalDecisionKind.resume);
      if (!recorded) return;
      showProposalLine(context, ProposalCopy.backOn);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stopped = ref.watch(stoppedProposalsProvider);
    if (stopped.isEmpty) return const SizedBox.shrink();
    final text = AppTypography.body.copyWith(color: AppColors.textPrimary);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: WardCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(ProposalCopy.stoppedTitle,
                  style: AppTypography.mono
                      .copyWith(color: AppColors.accent, letterSpacing: 2)),
            ),
            const SizedBox(height: 6),
            Text(ProposalCopy.stoppedLine,
                style: text.copyWith(color: AppColors.textDim)),
            for (final d in stopped)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(proposalNameOf(d.code), style: text),
                    const SizedBox(height: 6),
                    Semantics(
                      button: true,
                      label:
                          ProposalCopy.turnBackOnLabel(proposalNameOf(d.code)),
                      excludeSemantics: true,
                      onTap: () => _turnBackOn(context, ref, d.code),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: WardButton(
                          key: Key('proposal_resume_${d.code.name}'),
                          label: ProposalCopy.turnBackOn,
                          variant: WardButtonVariant.outline,
                          onPressed: () => _turnBackOn(context, ref, d.code),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
