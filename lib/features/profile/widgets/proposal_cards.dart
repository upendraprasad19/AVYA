// AS3a: the open proposals, wired once for both places. Plan
// docs/plans/athlete-state-as3a-proposals.md, D5. Mounted only behind
// `ProposalsFlag.enabled` (Home: limit 1; the Captain's Log: limit 3).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/features/home/providers/home_provider.dart';
import 'package:icanbefitter/features/nutrition/services/diet_plan_address.dart';
import 'package:icanbefitter/features/nutrition/services/usual_foods_for_plan.dart'
    show proteinMealOfKey;
import 'package:icanbefitter/features/train/providers/train_provider.dart'
    show currentPlanProvider;
import 'package:icanbefitter/features/train/services/chosen_training_days.dart'
    show kProposalValueKey;
import 'package:icanbefitter/features/train/services/session_length.dart'
    show kFromMinutesKey;
import 'package:icanbefitter/features/train/services/training_days_mover.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/profile_provider.dart' show userProfileProvider;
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
                runningLabel: p.code == ProposalCode.t1
                    ? ProposalCopy.moving
                    : ProposalCopy.saving,
                onDecide: (code, key, kind, {variant}) {
                  bool record() {
                    final done = decisions.decide(code, key, kind,
                        variant: variant,
                        payload: kind == ProposalDecisionKind.accepted
                            ? p.payload
                            : const {});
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
                  FutureOr<bool> recorded = false;
                  unawaited(ref.read(subscriptionServiceProvider).gateAndVerify(
                        AppConstants.featureWeeklyCheck,
                        onPro: () => recorded = switch (code) {
                          ProposalCode.t1 => _moveDays(context, p, record),
                          ProposalCode.t2 => _planShorter(context, p, record),
                          ProposalCode.n3 => _openNewPlan(context, record,
                              ProposalCopy.n3Done(proteinMealOfKey(p.key)!)),
                          ProposalCode.n4 => _openNewPlan(
                              context, record, ProposalCopy.n4Done),
                          _ => record(),
                        },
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

/// Records an accept whose change took a wait. "Don't suggest this" on the
/// card's other place, given meanwhile, must stay the last answer.
bool _recordAfter(
    ProviderContainer container, Proposal p, bool Function() record) {
  final stopped = container
      .read(stoppedProposalsProvider)
      .any((d) => d.code == p.code);
  final recorded = record();
  if (recorded && stopped) {
    container
        .read(proposalDecisionsProvider.notifier)
        .decide(p.code, p.key, ProposalDecisionKind.stop);
  }
  return recorded;
}

/// N3 and N4: the record, then the Diet Plan with a new plan: with a saved one
/// the tap would otherwise show nothing.
bool _openNewPlan(
    BuildContext context, bool Function() record, String done) {
  if (!record()) return false;
  if (context.mounted) {
    showProposalLine(context, done);
    context.go(newDietPlanAddress(DateTime.now()));
  }
  return true;
}

/// T2: the profile's session length first, then the record. Nothing happens
/// when the length is no longer the one the card spoke of: changed by hand, or
/// a tap on the card's other place came first.
Future<bool> _planShorter(
    BuildContext context, Proposal p, bool Function() record) async {
  final owner = HiveUserSession.currentOwnerFullId;
  if (owner == null) return false;
  final container = ProviderScope.containerOf(context, listen: false);
  final from = p.payload[kFromMinutesKey], to = p.payload[kProposalValueKey];
  final bool wrote;
  try {
    wrote = await container.read(userProfileProvider.notifier).updateProfileIf(
          (profile) => SessionBudget.initialSessionDuration(profile) == from
              ? {'session_duration_minutes': to}
              : null,
          stillOwner: () => HiveUserSession.currentOwnerFullId == owner,
        );
  } catch (_) {
    // The write service reported it.
    if (context.mounted) showProposalLine(context, ProposalCopy.notSaved);
    return false;
  }
  return wrote && _recordAfter(container, p, record);
}

/// T1: the sessions move first, and only a finished move is recorded, so the
/// log never names days the plan is not on. All that is needed after the wait
/// is taken before it: the card may be gone by then.
Future<bool> _moveDays(
    BuildContext context, Proposal p, bool Function() record) async {
  final owner = HiveUserSession.currentOwnerFullId;
  if (owner == null) return false;
  final container = ProviderScope.containerOf(context, listen: false);
  final result = await TrainingDaysMover.move(
    days: List<int>.from(p.payload[kProposalValueKey] as List),
    fromMonday: p.payload['from'] as String,
    owner: owner,
  );
  final recorded =
      result == TrainingDaysMove.moved && _recordAfter(container, p, record);
  if (result == TrainingDaysMove.moved || result == TrainingDaysMove.partly) {
    container
      ..invalidate(currentPlanProvider)
      ..invalidate(todayWorkoutProvider)
      ..invalidate(calendarWeekProvider) // the card's own rule follows it
      ..invalidate(aiInsightProvider);
  }
  if (!context.mounted) return recorded;
  switch (result) {
    case TrainingDaysMove.moved:
      break;
    case TrainingDaysMove.partly:
      showProposalLine(context, ProposalCopy.movedPartly);
    case TrainingDaysMove.none:
      showProposalLine(context, ProposalCopy.movedNone);
    case TrainingDaysMove.busy:
      showProposalLine(context, ProposalCopy.moveBusy);
  }
  return recorded;
}
