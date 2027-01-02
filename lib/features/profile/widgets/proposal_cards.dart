// AS3a: the open proposals, wired once for both places. Plan
// docs/plans/athlete-state-as3a-proposals.md, D5 (Home: limit 1; the
// Captain's Log: limit 3).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:icanbefitter/core/router/landing.dart';
import 'package:icanbefitter/core/constants/app_constants.dart';
import 'package:icanbefitter/core/copy/proposal_copy.dart';
import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/hive_user_session.dart';
import 'package:icanbefitter/core/services/service_providers.dart';
import 'package:icanbefitter/core/utils/clock_text.dart';
import 'package:icanbefitter/core/utils/ist_date.dart' show nowWall;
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
import 'package:icanbefitter/features/train/services/usual_start.dart'
    show kWasTimeKey;
import 'package:icanbefitter/shared/repositories/plan_engine/session_budget.dart';
import 'package:icanbefitter/shared/widgets/paywall_sheet.dart';
import 'package:icanbefitter/shared/widgets/wardroom/wardroom.dart';

import '../providers/card_rights_provider.dart';
import '../providers/profile_provider.dart' show userProfileProvider;
import '../providers/profile_surface_invalidation.dart';
import '../providers/proposal_decisions_provider.dart';
import '../providers/proposals_provider.dart';
import '../services/burn_correction.dart' show BurnCorrectionWrite;
import '../services/burn_correction_accepts.dart';
import '../services/pace_proposal.dart';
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
    this.only,
    this.oneADay = false,
  });

  final int limit;

  /// Home: the one of [homeProposalProvider], none once a card was answered
  /// today. The Captain's Log shows the others all the same.
  final bool oneADay;

  /// Set: of the first [limit] open ones only this one is drawn (the coach's
  /// reply pointed to it, AS6b-1b).
  final (ProposalCode, String)? only;
  final WardCardVariant variant;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = oneADay
        ? [?ref.watch(homeProposalProvider)]
        : [
            for (final p in ref.watch(proposalsProvider).take(limit))
              if (only == null || only == (p.code, p.key)) p,
          ];
    if (open.isEmpty) return const SizedBox.shrink();
    final decisions = ref.read(proposalDecisionsProvider.notifier);
    // Of the frame that drew the card: one that stood on the last day of the
    // review's window is still taken a moment after midnight.
    final reviewOpen = ref.watch(cardRightsProvider).reviewOpen;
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
                  final payload = variant == ProposalVariant.gentle
                      ? p.gentlePayload ?? p.payload
                      : p.payload;
                  bool record() {
                    final done = decisions.decide(code, key, kind,
                        variant: variant,
                        payload: kind == ProposalDecisionKind.accepted
                            ? payload
                            : const {});
                    if (done && kind == ProposalDecisionKind.stop) {
                      // The way back is on another screen than Home.
                      showProposalLine(context, ProposalCopy.stopped, tone: WardMessageTone.ok);
                    }
                    return done;
                  }

                  // A no changes nothing and is never gated.
                  if (kind != ProposalDecisionKind.accepted) return record();
                  FutureOr<bool> accept() => switch (code) {
                        ProposalCode.n2 || ProposalCode.n5 => _oneTarget(
                            () => _setCalories(context, p, payload, record)),
                        ProposalCode.n7 =>
                          _oneTarget(() => _slowDown(context, p, record)),
                        ProposalCode.n6 => _recordAndSay(
                            context, record, ProposalCopy.n6Done),
                        ProposalCode.t1 => _moveDays(context, p, record),
                        ProposalCode.t2 => _planShorter(context, p, record),
                        ProposalCode.r1 => _setUsualTime(context, p, record),
                        ProposalCode.n3 => _openNewPlan(context, record,
                            ProposalCopy.n3Done(proteinMealOfKey(p.key)!)),
                        ProposalCode.n4 => _openNewPlan(
                            context, record, ProposalCopy.n4Done),
                        _ => record(),
                      };
                  // What a user without PRO gets asks no gate.
                  if (availableTo(code, (
                    pro: false,
                    firstCorrectionFree: firstCorrectionIsFree(
                        ref.read(proposalDecisionsProvider)),
                    reviewOpen: reviewOpen,
                  ))) {
                    return accept();
                  }
                  // PRO may have run out since the card was drawn. The gate
                  // answers before it returns: this key is not one the server
                  // verifies.
                  FutureOr<bool> recorded = false;
                  unawaited(ref.read(subscriptionServiceProvider).gateAndVerify(
                        AppConstants.featureWeeklyCheck,
                        onPro: () => recorded = accept(),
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

/// N6: nothing changes but the record; the line says where the days are counted.
bool _recordAndSay(
    BuildContext context, bool Function() record, String done) {
  if (!record()) return false;
  if (context.mounted) showProposalLine(context, done, tone: WardMessageTone.ok);
  return true;
}

/// N3 and N4: the record, then the Diet Plan with a new plan: with a saved one
/// the tap would otherwise show nothing.
bool _openNewPlan(
    BuildContext context, bool Function() record, String done) {
  if (!record()) return false;
  if (context.mounted) {
    showProposalLine(context, done, tone: WardMessageTone.ok);
    context.go(newDietPlanAddress(DateTime.now()));
  }
  return true;
}

/// One answer of the profile first, then the record. [change] decides on the
/// stored profile: null, and nothing happens, when the answer is no longer the
/// one the card spoke of: changed by hand, or a tap on the card's other place
/// came first.
Future<bool> _changeProfile(
    BuildContext context, Proposal p, bool Function() record,
    {required Map<String, dynamic>? Function(Map<String, dynamic>) change,
    required String notSaved,
    String? notSavedSpot}) async {
  final owner = HiveUserSession.currentOwnerFullId;
  if (owner == null) return false;
  final container = ProviderScope.containerOf(context, listen: false);
  final bool wrote;
  try {
    wrote = await container.read(userProfileProvider.notifier).updateProfileIf(
          change,
          stillOwner: () => HiveUserSession.currentOwnerFullId == owner,
        );
  } catch (_) {
    // The write service reported it.
    if (context.mounted) {
      showProposalLine(context, notSaved, spot: notSavedSpot, tone: WardMessageTone.bad);
    }
    return false;
  }
  return wrote && _recordAfter(container, p, record);
}

/// T2: the profile's session length.
Future<bool> _planShorter(
    BuildContext context, Proposal p, bool Function() record) {
  final from = p.payload[kFromMinutesKey], to = p.payload[kProposalValueKey];
  return _changeProfile(context, p, record,
      change: (profile) => SessionBudget.initialSessionDuration(profile) == from
          ? {'session_duration_minutes': to}
          : null,
      notSaved: ProposalCopy.notSaved,
      notSavedSpot: Spot.sessionLength);
}

/// R1: the usual training time, in the shape Edit Profile writes.
Future<bool> _setUsualTime(
    BuildContext context, Proposal p, bool Function() record) async {
  final to = clockOf(p.payload[kProposalValueKey]);
  if (to == null) return false;
  final done = await _changeProfile(context, p, record,
      change: (profile) =>
          clockOf(profile['preferred_workout_time']) == p.payload[kWasTimeKey]
              ? {'preferred_workout_time': to}
              : null,
      notSaved: ProposalCopy.r1NotSaved);
  if (done && context.mounted) {
    showProposalLine(context, ProposalCopy.r1Done(clockWords(to)),
        tone: WardMessageTone.ok);
  }
  return done;
}

bool _targetMoving = false;

/// Two cards may ask for another target at once, and the answer to one rests
/// the other: a tap on the second while the first is being stored does nothing.
Future<bool> _oneTarget(Future<bool> Function() change) async {
  if (_targetMoving) return false;
  _targetMoving = true;
  try {
    return await change();
  } finally {
    _targetMoving = false;
  }
}

/// N7: the slower pace and the targets it gives, worked out again on the stored
/// profile. Nothing happens, and that is said, when the pace is another one by
/// now.
Future<bool> _slowDown(
    BuildContext context, Proposal p, bool Function() record) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final owner = HiveUserSession.currentOwnerFullId;
  PaceProposal? step;
  var changed = false;
  final done = await _changeProfile(context, p, record, change: (profile) {
    final now = slowerPace(profile,
        now: nowWall(),
        bodyFatCalcDisabled:
            HiveService.instance.configBox.get('disable_bodyfat_calc') == true);
    if (now == null ||
        now.from != p.payload[kWasPaceKey] ||
        now.to != p.payload[kProposalValueKey]) {
      changed = true;
      return null;
    }
    step = now;
    return now.patch;
  }, notSaved: ProposalCopy.n7NotSaved);
  if (changed && context.mounted) {
    showProposalLine(context, ProposalCopy.calorieChanged, tone: WardMessageTone.bad);
  }
  // Stored, though its record may not have followed: the screens and the user
  // are told all the same, and the target's history rests the card.
  final set = step;
  if (set == null ||
      HiveUserSession.currentOwnerFullId != owner ||
      container.read(userProfileProvider)[kPaceKey] != set.to) {
    return done;
  }
  invalidateProfileDerivedSurfaces(container.invalidate, source: 'slower_pace');
  if (context.mounted) {
    showProposalLine(
        context, ProposalCopy.n7Done(paceNameOf(set.to), set.caloriesAfter),
        tone: WardMessageTone.ok);
  }
  return done;
}

/// N2 and N5: the calorie target first, then the record. Nothing happens when
/// another correction than the one the card spoke of is stored by now.
Future<bool> _setCalories(BuildContext context, Proposal p,
    Map<String, dynamic> payload, bool Function() record) async {
  final owner = HiveUserSession.currentOwnerFullId;
  if (owner == null) return false;
  final container = ProviderScope.containerOf(context, listen: false);
  final BurnCorrectionWrite outcome;
  try {
    final answer =
        await container.read(userProfileProvider.notifier).setBurnCorrection(
              payload[kProposalValueKey] as int,
              basis: payload[kCorrectionBasisKey] as String?,
              expected: payload[kWasPctKey] as int,
              stillOwner: () => HiveUserSession.currentOwnerFullId == owner,
            );
    outcome = answer.outcome;
  } catch (_) {
    // The write service reported it.
    if (context.mounted) {
      showProposalLine(context, ProposalCopy.calorieNotSaved, tone: WardMessageTone.bad);
    }
    return false;
  }
  void say(String line, {WardMessageTone tone = WardMessageTone.plain}) {
    if (context.mounted) showProposalLine(context, line, tone: tone);
  }

  switch (outcome) {
    case BurnCorrectionWrite.otherUser:
      return false;
    case BurnCorrectionWrite.changedSince:
      say(ProposalCopy.calorieChanged, tone: WardMessageTone.bad);
      return false;
    case BurnCorrectionWrite.refused:
      say(ProposalCopy.calorieNotSaved, tone: WardMessageTone.bad);
      return false;
    case BurnCorrectionWrite.written:
      break;
    case BurnCorrectionWrite.unchanged:
      // Stored already: by an accept in the log (another phone's), or by a tap
      // whose record did not follow.
      final last =
          lastCalorieAccept(container.read(proposalDecisionsProvider))?.payload;
      if (last != null &&
          last[kProposalValueKey] == payload[kProposalValueKey] &&
          last[kCorrectionBasisKey] == payload[kCorrectionBasisKey]) {
        return true;
      }
  }
  invalidateProfileDerivedSurfaces(container.invalidate,
      source: 'burn_correction');
  final now = container.read(userProfileProvider)['daily_calories'];
  if (now is num && now.isFinite) {
    say(ProposalCopy.calorieDone(now.round(),
        onFormula: payload[kProposalValueKey] == 0),
        tone: WardMessageTone.ok);
  }
  return _recordAfter(container, p, record);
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
      showProposalLine(context, ProposalCopy.movedNone, tone: WardMessageTone.bad);
    case TrainingDaysMove.busy:
      showProposalLine(context, ProposalCopy.moveBusy, tone: WardMessageTone.bad);
  }
  return recorded;
}
