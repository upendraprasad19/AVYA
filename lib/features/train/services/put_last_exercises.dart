// AS5c-1 (plan docs/plans/athlete-state-as5c1-swap-card.md, D2): the lifts the
// user agreed to plan last. The memory is the T4 accepts of the decision log;
// `TrainingHistoryAnalyzer.demotedExercises` adds them to the names a new
// phase sorts last in their slot.

import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/features/profile/services/proposal_catalogue.dart';
import 'package:icanbefitter/features/profile/services/proposal_decision_store.dart';
import 'package:icanbefitter/features/profile/services/proposal_engine.dart';
import 'package:icanbefitter/features/profile/services/proposals_flag.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';

import 'chosen_training_days.dart' show kProposalValueKey;

/// The payload key of the library ids, beside the names under
/// [kProposalValueKey].
const String kPutLastIdsKey = 'ids';

/// How long an accept holds. A lift that sorts last is rarely planned, so
/// nothing the user does could bring it back sooner.
const int kPutLastDays = 365;

const String _keyPrefix = 't4:';

/// The key of the card about the library row [id].
String swapAwayKeyOf(String id) => '$_keyPrefix$id';

/// The day of the latest answer, of any kind, to the card about each lift, by
/// library id. [decisions] in the order of the log.
Map<String, String> swapAwayAnswers(List<ProposalDecision> decisions) => {
  for (final d in decisions)
    if (d.code == ProposalCode.t4 && d.key.startsWith(_keyPrefix))
      d.key.substring(_keyPrefix.length): d.day,
};

/// The accepts in force: library id to the name it had. Empty with the
/// suggestions switched off, signed out, or while the log is not read.
Map<String, String> putLastById() {
  if (!ProposalsFlag.enabled) return const {};
  final today = parseDayKey(istTodayStr());
  if (today == null) return const {};
  final out = <String, String>{};
  // Accepts only: the log also knows `revert`, which nothing writes yet; a way
  // to take an accept back must be read here.
  for (final d in ProposalDecisionStore.ordered()) {
    if (d.code != ProposalCode.t4 || d.kind != ProposalDecisionKind.accepted) {
      continue;
    }
    final day = parseDayKey(d.day);
    if (day == null || today.difference(day).inDays >= kPutLastDays) continue;
    final ids = d.payload[kPutLastIdsKey], names = d.payload[kProposalValueKey];
    if (ids is! List || names is! List || ids.length != names.length) continue;
    for (var i = 0; i < ids.length; i++) {
      final id = ids[i], name = names[i];
      if (id is String && name is String) out[id] = name;
    }
  }
  return out;
}

/// The names of [putLastById], as the library spells them today.
Set<String> putLastExercises() => {
  for (final MapEntry(key: id, value: name) in putLastById().entries)
    switch (ExerciseRepository.instance.getById(id)?['name']) {
      final String now => now,
      _ => name,
    },
};
