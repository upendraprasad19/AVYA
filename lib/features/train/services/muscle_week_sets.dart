// OI-793 (plan docs/plans/progress-review-six-sections.md, D8): the sets a week
// each muscle got beside the sets the plan had for it. The plan's own numbers,
// never a range: a lighter phase asks for less on purpose, and somebody who did
// all of it is not behind. For the Progress Review.

import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/budget_muscle_groups.dart';

import 'session_changes.dart' show storedSetCount;
import 'volume_step_reader.dart' show budgetGroupsOf;

/// Sets a week, rounded.
typedef MuscleWeek = ({String group, int done, int planned});

/// [unknownSets]: logged sets of exercises the library does not know, in the
/// weeks that count; they are in no group.
typedef MuscleWeekSets = ({List<MuscleWeek> groups, int unknownSets});

/// The weeks looked at: 7-day blocks before today.
const int kMuscleWeeks = 4;

/// Fewer weeks with a plan than this say nothing.
const int kMuscleWeeksNeeded = 3;

/// Null: too few weeks count. [dueDays] are the due days of the one walk
/// (`getDayOfWeekCompletionStats`), [rowOf] a day's plan row, [logs] the
/// exercise logs, [groupsOf] an exercise's groups or null for one nobody knows.
///
/// A week counts when a due day in it has its exercises on this phone and no
/// due day lacks them (a restored phone); both sides are taken over the weeks
/// that count, so a week off or a week before joining moves neither.
MuscleWeekSets? muscleWeekSetsOf({
  required String todayKey,
  required Iterable<String> dueDays,
  required Map<dynamic, dynamic>? Function(String day) rowOf,
  required Iterable<Map<String, dynamic>> logs,
  required Set<String>? Function(String? id, String name) groupsOf,
}) {
  final today = parseDayKey(todayKey);
  if (today == null) return null;
  int? weekOf(String? day) {
    final d = day == null ? null : parseDayKey(day);
    if (d == null) return null;
    final ago = today.difference(d).inDays;
    return ago < 1 || ago > kMuscleWeeks * 7 ? null : (ago - 1) ~/ 7;
  }

  // One look at the library for each exercise, not for each log.
  final known = <(String?, String), Set<String>?>{};
  Set<String>? groupsFor(Object? id, String name) {
    final key = (id is String ? id : null, name);
    return known.containsKey(key)
        ? known[key]
        : known[key] = groupsOf(key.$1, name);
  }

  final planned = <int, Map<String, int>>{};
  final broken = <int>{};
  for (final day in dueDays) {
    final week = weekOf(day);
    if (week == null) continue;
    final row = rowOf(day);
    final exercises = row?['exercises'];
    if (exercises is! List || exercises.isEmpty) {
      // A workout done without a plan has nothing planned; any other row lost it.
      if (row?['type'] != 'logged') broken.add(week);
      continue;
    }
    final sums = planned[week] ??= {};
    for (final e in exercises) {
      final name = e is Map ? e['exercise_name'] : null;
      final sets = e is Map ? _setsOf(e['sets']) : null;
      if (name is! String || sets == null) {
        broken.add(week);
        break;
      }
      for (final g
          in groupsFor((e as Map)['exercise_id'], name) ?? const <String>{}) {
        sums[g] = (sums[g] ?? 0) + sets;
      }
    }
  }
  final weeks = planned.keys.toSet().difference(broken);
  if (weeks.length < kMuscleWeeksNeeded) return null;

  final due = <String, int>{}, done = <String, int>{};
  for (final w in weeks) {
    planned[w]!.forEach((g, n) => due[g] = (due[g] ?? 0) + n);
  }
  var unknown = 0;
  for (final log in logs) {
    if (!weeks.contains(weekOf(WorkoutReadService.istDateForExlogRow(log)))) {
      continue;
    }
    final name = log['exercise_name'];
    if (name is! String) continue;
    final sets = WorkoutReadService.aggregateSetCount(log);
    final groups = groupsFor(log['exercise_id'], name);
    if (groups == null) unknown += sets;
    for (final g in groups ?? const <String>{}) {
      done[g] = (done[g] ?? 0) + sets;
    }
  }
  int perWeek(int? n) => ((n ?? 0) / weeks.length).round();
  return (
    groups: [
      for (final g in BudgetMuscleGroups.groups)
        if (perWeek(due[g]) > 0 || perWeek(done[g]) > 0)
          (group: g, done: perWeek(done[g]), planned: perWeek(due[g])),
    ],
    unknownSets: unknown,
  );
}

int? _setsOf(Object? sets) => switch (sets) {
      final num n => n.toInt(),
      final String s => storedSetCount(s),
      _ => null,
    };

/// The groups of the library's exercise [id], else of the one named [name];
/// null when it knows neither. The same for a planned and a logged set.
Set<String>? libraryGroupsOf(String? id, String name) {
  final repo = ExerciseRepository.instance;
  final row = (id == null ? null : repo.getById(id)) ?? repo.getByExactName(name);
  return row == null ? null : budgetGroupsOf(row);
}

/// Fewer planned sets a week than this are no part to be behind in.
const int _behindMinPlanned = 4;

/// The muscle furthest behind its plan, under two thirds of it; never one of
/// [asked]: an open suggestion asks about that one already.
MuscleWeek? muscleFurthestBehind(
    List<MuscleWeek> groups, bool Function(String group) asked) {
  MuscleWeek? out;
  for (final g in groups) {
    if (g.planned < _behindMinPlanned || g.done * 3 >= g.planned * 2) continue;
    if (asked(g.group)) continue;
    if (out == null || g.done * out.planned < out.done * g.planned) out = g;
  }
  return out;
}
