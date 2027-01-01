// The finish screen's two earned moments and its rank row (first month 1c,
// plan docs/plans/2026-12-29-first-month-1c-finish-moments.md). Pure.

import 'package:icanbefitter/core/services/rank_ladder_data.dart';
import 'package:icanbefitter/core/services/rank_service.dart';
import 'package:icanbefitter/core/utils/count_label.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';

/// userBox: FINISH gave the "Four weeks done" headline (cleared at sign-out).
const String kFourWeeksShownKey = 'phase1_four_weeks_shown';

/// Weeks 1-4 of the first phase, as trained.
typedef FourWeeks = ({int done, int planned, List<bool> weekDone});

/// Non-null when this session closes week 4 of phase 1: it is dated inside week
/// 4 and no week-4 training day after it is still open.
///
/// [weeks] are the schedule rows of weeks 1 to 4. Hold rows are not counted.
/// `done` counts every completed day, capped at the training days planned: a
/// missed day done on a rest day is saved on the rest day's row.
FourWeeks? fourWeeksOf({
  required DateTime sessionDate,
  required List<List<Map<String, dynamic>>> weeks,
  required int? currentPhase,
}) {
  if (weeks.length != 4) return null;
  final rows = [
    for (final w in weeks) [for (final r in w) if (r['is_hold'] != true) r],
  ];
  final last = rows[3];
  final session = istDateStr(sessionDate);
  if (!last.any((r) => r['date'] == session)) return null;
  var phase = currentPhase ?? 1;
  for (final r in last) {
    final p = r['phase'];
    if (p is int) {
      phase = p;
      break;
    }
  }
  if (phase != 1) return null;

  bool training(Map<String, dynamic> r) =>
      !PlanEngineFlags.isRestDayConsideringLogged(r['type'] as String?);
  final openLater = last.any((r) {
    final date = r['date'];
    return training(r) &&
        date is String &&
        date.compareTo(session) > 0 &&
        r['status'] != 'completed' &&
        r['status'] != 'skipped';
  });
  if (openLater) return null;

  var planned = 0;
  var done = 0;
  final weekDone = <bool>[];
  for (final week in rows) {
    planned += week.where(training).length;
    final completed = week.where((r) => r['status'] == 'completed').length;
    done += completed;
    weekDone.add(completed > 0);
  }
  if (done > planned) done = planned;
  if (planned == 0 || done == 0) return null;
  return (done: done, planned: planned, weekDone: weekDone);
}

/// The rank row: the next rank, the streak towards it and one line.
typedef FinishRankRow = ({String title, int have, int need, String line});

/// One more streak day gives the rank.
bool isOneDayAway(FinishRankRow rank) =>
    rank.need - rank.have == 1 && rank.line == _oneMoreDay;
final String _oneMoreDay = _daysLine(1);
String _daysLine(int days) =>
    '${countLabel(days, 'more streak day')} and you are promoted.';

/// Null unless the streak (with service weeks) is all that stands between the
/// user and the next rank: the row never promises what another gate holds back.
FinishRankRow? finishRankRow(NextRankView view) {
  if (view is! NextRankReady) return null;
  if (view.inputsNotReady || view.otherGatesOpen.isNotEmpty) return null;
  final need = kRankGates[view.entry.code]?.streakAtLeast;
  if (need == null) return null;
  final daysLeft = need - view.streak;
  final weeksLeft = view.entry.minWeeks - view.walkWeeks;
  if (daysLeft <= 0 && weeksLeft <= 0) return null;
  final days = countLabel(daysLeft, 'more streak day');
  final weeks = countLabel(weeksLeft, 'more week');
  final line = daysLeft <= 0
      ? 'Keep your streak: $weeks of service.'
      : weeksLeft <= 0
          ? _daysLine(daysLeft)
          : '$days and $weeks of service.';
  return (
    title: view.entry.displayName,
    have: view.streak > need ? need : view.streak,
    need: need,
    line: line,
  );
}
