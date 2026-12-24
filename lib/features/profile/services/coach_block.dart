// AS6a: what the coach reads of the Captain's Log. Pure. Plan
// docs/plans/athlete-state-as6a-coach-reads-log.md, D1. AS6b-1: and of the
// suggestion Home shows. Plan docs/plans/athlete-state-as6b1-open-suggestion.md.

import 'package:icanbefitter/core/copy/proposal_copy.dart';

import 'captains_log.dart';
import 'captains_log_text.dart';
import 'proposal_catalogue.dart';
import 'proposal_name.dart';

/// The snapshot key of a chat turn. Never in the daily push.
const String kCaptainsLogSnapshotKey = 'captains_log';

/// The entries the coach has no other source for, in the order they are fitted
/// in. Not here on purpose: the direction of the weight, which would be a second
/// number beside `weight_trend.change`, and food logging, protein by meal, sleep
/// and steps, which the snapshot holds as counts and trends.
const List<CaptainsLogKind> kCoachLogKinds = [
  CaptainsLogKind.trainingDays,
  CaptainsLogKind.dailyBurn,
  CaptainsLogKind.liftProgress,
  CaptainsLogKind.favouriteFoods,
];

/// Title to sentences, as the user reads them on the screen; only entries that
/// say something. An entry the app does not show this user is not in [log].
Map<String, List<String>> coachBlockOf(CaptainsLog log) => {
      for (final kind in kCoachLogKinds)
        for (final entry in log.entries)
          if (entry.kind == kind && entry.state == CaptainsLogState.known)
            captainsLogTitleOf(kind): _sentencesOf(captainsLogTextOf(entry)),
    };

List<String> _sentencesOf(CaptainsLogText text) => [...text.lines, ?text.detail];

/// The snapshot key of a chat turn. Never in the daily push.
const String kOpenSuggestionSnapshotKey = 'open_suggestion';

/// The suggestion in the words of its card, or null for the one the coach is
/// not told of: its reason is about the user's body.
Map<String, String>? openSuggestionOf(Proposal p) {
  if (p.reason == ProposalCopy.calorieNotForThem) return null;
  final gentle = p.gentleChange;
  return {
    'about': proposalNameOf(p.code),
    'why': p.reason,
    'change':
        p.askLabel == null ? ProposalCopy.fullLine(p.fullChange) : p.fullChange,
    'gentler': ?(gentle == null ? null : ProposalCopy.gentleLine(gentle)),
    'button': ?p.askLabel,
    'note': ?p.note,
  };
}

/// What the coach says when it has given the suggestion (captains_log_prompt.ts
/// holds the same words; a test compares them).
const String kSuggestionPointer = 'The card is on your Home screen. Your call.';

/// Whether [reply] points to the card. The whole sentence is asked for: with a
/// health reason the coach does not recommend the change and leaves "Your call."
/// out, and the card must not stand under that answer. A reply that words it
/// otherwise only goes without the card; Home has it.
bool pointsToCard(String reply) => reply
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase()
    .contains(kSuggestionPointer.toLowerCase());
