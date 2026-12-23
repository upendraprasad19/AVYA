// AS5c-2 (plan docs/plans/athlete-state-as5c2-volume-step.md, D2): the muscles
// the user agreed to plan one set a week less for. The memory is the T3 accepts
// of the decision log; `VolumeTitration.resolveDeltas` applies them to each new
// phase.

import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/budget_muscle_groups.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';

import 'chosen_training_days.dart' show kProposalValueKey;

/// The payload key of the change in sets a week, beside the group under
/// [kProposalValueKey].
const String kStepKey = 'step';

/// How long an accept holds: the two or three phases built in it. After it the
/// user's own workouts decide again.
const int kStepHoldDays = 84;

const String _keyPrefix = 't3:', _fewer = ':fewer';

/// The key of the card about [group].
String volumeStepKeyOf(String group) => '$_keyPrefix$group$_fewer';

/// The card and the plan ask the same two switches.
bool get volumeStepEnabled =>
    ProposalsFlag.enabled && PlanEngineFlags.learnedVolumeStepEnabled;

/// The day of the latest answer, of any kind, to the card about each group.
/// [decisions] in the order of the log.
Map<String, String> volumeStepAnswers(List<ProposalDecision> decisions) => {
  for (final d in decisions)
    if (d.code == ProposalCode.t3 &&
        d.key.length > _keyPrefix.length + _fewer.length &&
        d.key.startsWith(_keyPrefix) &&
        d.key.endsWith(_fewer))
      d.key.substring(_keyPrefix.length, d.key.length - _fewer.length): d.day,
};

/// The groups with an accept in force. Empty with a switch off, signed out, or
/// while the log is not read.
Set<String> acceptedVolumeSteps() {
  if (!volumeStepEnabled) return const {};
  final today = parseDayKey(istTodayStr());
  if (today == null) return const {};
  final out = <String>{};
  for (final d in ProposalDecisionStore.ordered()) {
    if (d.code != ProposalCode.t3 || d.kind != ProposalDecisionKind.accepted) {
      continue;
    }
    final day = parseDayKey(d.day);
    if (day == null || today.difference(day).inDays >= kStepHoldDays) continue;
    final value = d.payload[kProposalValueKey];
    if (d.payload[kStepKey] != -1 || value is! List) continue;
    out.addAll(
      value.whereType<String>().where(BudgetMuscleGroups.groups.contains),
    );
  }
  return out;
}
