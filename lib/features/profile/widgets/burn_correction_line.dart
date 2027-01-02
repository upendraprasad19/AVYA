// AS4a-4 (OI-706), plan docs/plans/athlete-state-as4a4-burn-cards.md, D5: the
// line in the Captain's Log while a calorie correction is stored, with the way
// back. For every tier and at any time: a correction syncs, and whoever has one
// must be able to undo it.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/error_telemetry.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/theme/colors.dart';
import 'package:icanbefitter/core/theme/spacing.dart';
import 'package:icanbefitter/core/theme/typography.dart';
import 'package:icanbefitter/core/utils/burn_correction_rule.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/profile_provider.dart';
import '../providers/profile_surface_invalidation.dart';
import '../providers/proposal_decisions_provider.dart';
import '../services/burn_correction.dart';
import '../services/burn_correction_accepts.dart';
import '../services/proposal_catalogue.dart';
import '../services/proposal_engine.dart';
import 'stopped_proposals.dart' show showProposalLine;

class BurnCorrectionLine extends ConsumerWidget {
  const BurnCorrectionLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider);
    final stored = storedBurnCorrection(
        profile[kBurnCorrectionPctKey], profile[kBurnCorrectionBasisKey]);
    if (stored == null) return const SizedBox.shrink();
    final inForce = _inForce(profile, stored);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: WardCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              inForce
                  ? ProposalCopy.burnLine(_shareNow(profile) ?? stored.pct)
                  : ProposalCopy.burnLineAtRest(stored.pct),
              key: const Key('burn_correction_line'),
              style: AppTypography.body.copyWith(color: AppColors.textPrimary),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: WardButton(
                    key: const Key('burn_correction_formula'),
                    label: ProposalCopy.useFormula,
                    variant: WardButtonVariant.outline,
                    onPressed: () => _useFormula(context, ref, stored)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

bool _inForce(Map<String, dynamic> profile, BurnCorrection stored) =>
    burnCorrectionInForce(stored, lifestyle: profile['lifestyle_activity']) !=
    null;

/// How far the target stands from the formula now, in percent. Null without the
/// answers it is worked out from, one of a wrong type included.
int? _shareNow(Map<String, dynamic> profile) {
  try {
    final inputs = inputsOfStoredTargets(profile,
        now: nowWall(),
        bodyFatCalcDisabled:
            HiveService.instance.configBox.get('disable_bodyfat_calc') == true);
    return inputs == null ? null : (burnShareInForce(inputs) * 100).round();
  } catch (_) {
    return null; // the line shows what is stored
  }
}

/// Takes the correction off, after a dialog that says what happens to the target.
/// The card that would bring the change back stays away for its days.
Future<void> _useFormula(
    BuildContext context, WidgetRef ref, BurnCorrection stored) async {
  final owner = HiveUserSession.currentOwnerFullId;
  if (owner == null) return;
  final container = ProviderScope.containerOf(context, listen: false);
  final profile = container.read(userProfileProvider);
  BurnCorrectionChange? change;
  try {
    change = burnCorrectionPatch(profile, 0,
        now: nowWall(),
        bodyFatCalcDisabled:
            HiveService.instance.configBox.get('disable_bodyfat_calc') == true);
  } catch (e, st) {
    // An answer of a wrong type: no target can be worked out.
    unawaited(ErrorTelemetry.recordNonFatal(e, st, reason: 'use_the_formula'));
  }
  if (change == null) {
    showProposalLine(context, ProposalCopy.calorieNotSaved, tone: WardMessageTone.bad);
    return;
  }
  final sure = await _ask(
      context,
      [
        ProposalCopy.targetMoves(
            change.caloriesBefore ?? change.caloriesAfter,
            change.caloriesAfter),
        if (!_inForce(profile, stored)) ProposalCopy.formulaForgets(stored.pct),
      ].join(' '));
  if (sure != true) return;

  final BurnCorrectionWrite outcome;
  try {
    outcome = (await container
            .read(userProfileProvider.notifier)
            .setBurnCorrection(0,
                expected: stored.pct,
                stillOwner: () => HiveUserSession.currentOwnerFullId == owner))
        .outcome;
  } catch (_) {
    // The write service reported it.
    if (context.mounted) {
      showProposalLine(context, ProposalCopy.calorieNotSaved, tone: WardMessageTone.bad);
    }
    return;
  }
  if (outcome == BurnCorrectionWrite.otherUser) return;
  if (outcome != BurnCorrectionWrite.written) {
    if (context.mounted) {
      showProposalLine(
          context,
          outcome == BurnCorrectionWrite.changedSince
              ? ProposalCopy.calorieChanged
              : ProposalCopy.calorieNotSaved,
          tone: outcome == BurnCorrectionWrite.changedSince
              ? WardMessageTone.plain
              : WardMessageTone.bad);
    }
    return;
  }
  invalidateProfileDerivedSurfaces(container.invalidate,
      source: 'burn_correction');

  // A "not now" on the card that leads away from the formula. Where the user had
  // stopped that suggestion, that stays the last word on it.
  const code = ProposalCode.n2;
  final stopped = lastAnswerTo(code, container.read(proposalDecisionsProvider))
          ?.kind ==
      ProposalDecisionKind.stop;
  container.read(proposalDecisionsProvider.notifier).decide(
      code,
      '${code.name}:back:${istTodayStr()}',
      stopped ? ProposalDecisionKind.stop : ProposalDecisionKind.notNow,
      payload: {
        kWayBackKey: true,
        kWasPctKey: stored.pct,
        kWasBasisKey: stored.basis,
      });
  if (context.mounted) {
    showProposalLine(context, ProposalCopy.calorieSet(change.caloriesAfter),
        tone: WardMessageTone.ok);
  }
}

Future<bool?> _ask(BuildContext context, String line) =>
    showDialog<bool>(
      context: context,
      builder: (ctx) {
        TextButton button(String label, Key key, bool answer, Color color) =>
            TextButton(
              key: key,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.of(ctx).pop(answer),
              child: Text(label,
                  style: AppTypography.bodySm
                      .copyWith(fontWeight: FontWeight.w700, color: color)),
            );
        return AlertDialog(
          key: const Key('burn_correction_dialog'),
          backgroundColor: AppColors.card,
          scrollable: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.cardM),
            side: const BorderSide(color: AppColors.border),
          ),
          title: Text(ProposalCopy.formulaTitle,
              style: AppTypography.titleS
                  .copyWith(color: AppColors.textPrimary)),
          content: Text(line,
              style: AppTypography.body.copyWith(color: AppColors.textPrimary)),
          actions: [
            button(ProposalCopy.keepIt, const Key('burn_correction_keep'),
                false, AppColors.textDim),
            button(ProposalCopy.useFormula, const Key('burn_correction_sure'),
                true, AppColors.accent),
          ],
        );
      },
    );
