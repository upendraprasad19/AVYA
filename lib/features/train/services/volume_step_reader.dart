// AS5c-2 (plan docs/plans/athlete-state-as5c2-volume-step.md, D1, D3): feeds
// volume_step.dart from the stored sessions, and asks the plan's own rules
// whether one set less would do anything. The logs, the plan rows and the
// titration are read only for a group over the bar.

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/budget_muscle_groups.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/periodization_engine.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/plan_engine_flags.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/volume_titration.dart';

import 'session_changes.dart';
import 'volume_step.dart';

/// The groups an exercise counts for: those the weekly budget sizes it for. A
/// squat or a lunge is not counted for the glutes, the quieter of the budget's
/// two credits. Also the Progress Review's muscle section (`muscle_week_sets.dart`).
Set<String> budgetGroupsOf(Map<String, dynamic>? row) {
  if (row == null) return const {};
  if (const {'timed', 'cardio', 'distance'}.contains(row['logging_type'])) {
    return const {};
  }
  final muscles = row['primary_muscles'];
  return BudgetMuscleGroups.creditedOf([
    if (muscles is List) ...muscles.whereType<String>(),
    if (muscles is String) muscles,
  ], quadPrimaryCreditsGlutes: false);
}

/// The muscle to ask about as of [todayKey], or null. [planDays] are the rows
/// of the current plan. [leastWeeklySets] is the least a muscle gets a week in
/// the next phase, [nextPhase] its number, [inForce] the groups with an accept
/// that still holds. No day before [firstDay] is read.
GroupSets? muscleDoneShort(
  Box<dynamic> workoutBox, {
  required String todayKey,
  required int nextPhase,
  required int leastWeeklySets,
  required Set<String> inForce,
  required Map<String, String> answeredOn,
  required Iterable<Map<String, dynamic>> Function() planDays,
  String? firstDay,
}) {
  final today = parseDayKey(todayKey);
  if (today == null ||
      !PlanEngineFlags.volumeTitrationEnabled ||
      PeriodizationEngine.archetypeForPhase(nextPhase) == 'deload') {
    return null;
  }
  final repo = ExerciseRepository.instance;
  final seen = <String, Set<String>>{};
  Set<String> groupsOf(SessionLift l) => seen.putIfAbsent(
    '${l.id}|${exerciseNameKey(l.name)}',
    () => budgetGroupsOf(
      (l.id == null ? null : repo.getById(l.id!)) ??
          repo.getByExactName(l.name),
    ),
  );

  final byDay = <String, List<LiftSets>>{};
  final storedDays = <String>{}, windowDays = <String>{};
  for (var i = 0; i < kStepWindowDays; i++) {
    final day = dayKeyOf(today.subtract(Duration(days: i)));
    if (firstDay != null && day.compareTo(firstDay) < 0) break;
    windowDays.add(day);
    final sessions = readSessions(workoutBox.get(sessionChangesKey(day)));
    if (sessions.isEmpty) continue;
    storedDays.add(day);
    byDay[day] = [
      for (final s in sessions)
        ...liftSetsOf(
          s,
          groupsOf: groupsOf,
          same: (a, b) =>
              exerciseNameKey(a.name) == exerciseNameKey(b.name) ||
              a.id != null && a.id == b.id,
          noChat: kChatNone,
        ),
    ];
  }
  final short = [
    for (final g in groupsDoneShort(byDay, answeredOn))
      if (!inForce.contains(g.group)) g,
  ];
  if (short.isEmpty) return null;

  // A day with a log of the muscle and no stored session: the counts miss it.
  final incomplete = <String>{};
  for (final log in WorkoutReadService.exlogRows(workoutBox)) {
    final day = WorkoutReadService.istDateForExlogRow(log);
    if (!windowDays.contains(day) || storedDays.contains(day)) continue;
    final name = log['exercise_name'], id = log['exercise_id'];
    if (name is! String) continue;
    incomplete.addAll(groupsOf((id: id is String ? id : null, name: name)));
  }
  // Read on first use: not at all when no group is left to ask about.
  late final roomFor = groupsWithRoom(planDays(), leastWeeklySets, groupsOf);
  late final deltas = VolumeTitration.resolveDeltas(phase: nextPhase);
  for (final g in short) {
    if (incomplete.contains(g.group) || !roomFor.contains(g.group)) continue;
    if ((deltas[g.group] ?? 0) < 0) continue; // the app already takes one away
    return g;
  }
  return null;
}

/// The groups that have more than [least] sets in the plan's last week that is
/// no deload week, and a lift of three sets or more to take one from. An
/// estimate: the next phase is built afresh (measured by
/// `volume_step_share_test.dart`).
@visibleForTesting
Set<String> groupsWithRoom(
  Iterable<Map<String, dynamic>> planDays,
  int least,
  Set<String> Function(SessionLift) groupsOf,
) {
  final weeks = <int, Map<String, int>>{};
  final canGive = <int, Set<String>>{};
  for (final day in planDays) {
    final week = day['week'], exercises = day['exercises'];
    if (week is! int || exercises is! List) continue;
    if (day['week_character'] == 'deload') continue;
    final sums = weeks[week] ??= {};
    for (final e in exercises.whereType<Map>()) {
      final name = e['exercise_name'], id = e['exercise_id'], sets = e['sets'];
      if (name is! String || sets is! int || e['custom_origin'] != null) {
        continue;
      }
      for (final g in groupsOf((id: id is String ? id : null, name: name))) {
        sums[g] = (sums[g] ?? 0) + sets;
        if (sets >= 3) (canGive[week] ??= {}).add(g);
      }
    }
  }
  if (weeks.isEmpty) return const {};
  final last = weeks.keys.reduce((a, b) => a > b ? a : b);
  return {
    for (final MapEntry(key: g, value: sets) in weeks[last]!.entries)
      if (sets > least && (canGive[last]?.contains(g) ?? false)) g,
  };
}
