// AS6a: what the coach reads of the Captain's Log. Pure. Plan
// docs/plans/athlete-state-as6a-coach-reads-log.md, D1.

import 'captains_log.dart';
import 'captains_log_text.dart';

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
