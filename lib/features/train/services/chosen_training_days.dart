// AS5b-2 (plan docs/plans/athlete-state-as5b2-training-days.md, D3): the
// weekdays the user chose to train on, for the paths that build or copy a week
// (the callers: SoT chosen_training_days). The memory is the last accepted T1 suggestion in the decision log: it
// syncs and survives a sign-out, which `preferred_training_days` does not.
// lib/core and lib/shared import this file (the hold week, the phase advance):
// the layering exception that the phase advance's other feature imports make.

import 'package:icanbefitter/core/services/migrated_key.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';

/// The payload key of an accept that holds what was set.
const String kProposalValueKey = 'value';

/// The days chosen for a plan of [daysPerWeek] days, ascending, 0 = Monday (the
/// generators' base), or null: no choice, or one for another number of days.
/// The last accept that fits counts (so 4 days, then 3, then 4 again brings the
/// four back); a later "not now" or "stop" is about the card, not
/// about the days. With the suggestions switched off, or without an accept that
/// fits, the stored `preferred_training_days` counts by the same test.
List<int>? chosenTrainingDays(int daysPerWeek) {
  if (ProposalsFlag.enabled) {
    for (final d in ProposalDecisionStore.ordered().reversed) {
      if (d.code != ProposalCode.t1 ||
          d.kind != ProposalDecisionKind.accepted) {
        continue;
      }
      final iso = d.payload[kProposalValueKey];
      final days = _daysOf(iso, daysPerWeek, first: DateTime.monday);
      if (days != null) return days;
    }
  }
  return _daysOf(MigratedKey.read<dynamic>('preferred_training_days'),
      daysPerWeek, first: 0);
}

/// [raw] as [count] distinct weekdays counted from [first], returned from 0.
List<int>? _daysOf(Object? raw, int count, {required int first}) {
  if (raw is! List || raw.length != count) return null;
  final days = <int>{};
  for (final v in raw) {
    if (v is! int || v < first || v > first + 6) return null;
    days.add(v - first);
  }
  if (days.length != count) return null;
  return days.toList()..sort();
}

/// For a week copied from another: which day of the source week each of the
/// seven days takes, so the k-th session lands on the k-th of [days] and the
/// rest days fill the others, both in order. Null (copy day for day) without
/// [days] or when the source has another number of sessions.
List<int>? layoutOn(List<int>? days, {required List<bool> isSession}) {
  if (days == null || isSession.length != 7) return null;
  final sessions = [for (var i = 0; i < 7; i++) if (isSession[i]) i];
  if (sessions.length != days.length) return null;
  final rests = [for (var i = 0; i < 7; i++) if (!isSession[i]) i];
  var s = 0, r = 0;
  return [
    for (var i = 0; i < 7; i++) days.contains(i) ? sessions[s++] : rests[r++],
  ];
}
