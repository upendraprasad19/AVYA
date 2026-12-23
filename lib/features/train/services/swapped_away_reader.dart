// AS5c-1 (plan docs/plans/athlete-state-as5c1-swap-card.md, D1, D3): the one
// walk that feeds swapped_away.dart: the stored sessions of the window, day by
// day, and the exercise logs only when a lift has enough swap days.

import 'package:hive_flutter/hive_flutter.dart';
import 'package:icanbefitter/core/services/workout_read_service.dart';
import 'package:icanbefitter/core/utils/day_key.dart';
import 'package:icanbefitter/core/utils/exercise_name_identity.dart';
import 'package:icanbefitter/shared/repositories/exercise_repository.dart';
import 'package:icanbefitter/shared/repositories/plan_engine/core_list_selector.dart';

import 'session_changes.dart';
import 'swapped_away.dart';

/// Resolves what a session or a log names to its library row: by id, then by
/// name, then by an old name (`name_aliases`). Null for one the exercise box
/// does not have; the user's own exercises have no core level.
Map<String, dynamic>? _libraryRow(NamedLift lift) {
  final repo = ExerciseRepository.instance;
  final id = lift.id;
  final row =
      (id == null ? null : repo.getById(id)) ?? repo.getByExactName(lift.name);
  return row?['id'] is String ? row : null;
}

/// True when one of the rows is the loaded version of the other.
bool _sameMovement(Map row, Map other) =>
    row['same_movement_as'] == other['id'] ||
    other['same_movement_as'] == row['id'];

/// The lifts the user keeps swapping out, as of [todayKey], that the plan
/// builder picks from its core lists at [level]; without those in [putLast]
/// (library ids) and the loaded versions that sink with them.
List<SwappedLift> liftsSwappedAway(
  Box<dynamic> workoutBox, {
  required String todayKey,
  required String level,
  required Set<String> putLast,
}) {
  final today = parseDayKey(todayKey);
  if (today == null) return const [];
  final rows = <String, Map<String, dynamic>?>{};
  Map<String, dynamic>? rowOf(NamedLift l) => rows.putIfAbsent(
    '${l.id}|${exerciseNameKey(l.name)}',
    () => _libraryRow(l),
  );

  final swapDays = <String, Set<String>>{};
  for (var i = 0; i < kSwapWindowDays; i++) {
    final day = dayKeyOf(today.subtract(Duration(days: i)));
    final raw = workoutBox.get(sessionChangesKey(day));
    if (raw == null) continue;
    for (final s in sessionSwaps(readSessions(raw))) {
      final row = rowOf(s.out);
      if (row == null ||
          !CoreListSelector.isCoreAtOrEasier(row, level) ||
          putLast.contains(row['id']) ||
          putLast.contains(row['same_movement_as'])) {
        continue;
      }
      final to = rowOf(s.to);
      if (to != null && _sameMovement(row, to)) continue;
      (swapDays[row['id'] as String] ??= {}).add(day);
    }
  }
  swapDays.removeWhere((_, days) => days.length < kSwapMinDays);
  if (swapDays.isEmpty) return const [];

  final doneDays = <String, Set<String>>{};
  for (final log in WorkoutReadService.exlogRows(workoutBox)) {
    final name = log['exercise_name'], id = log['exercise_id'];
    final day = WorkoutReadService.istDateForExlogRow(log);
    if (name is! String || day == null) continue;
    final rowId = rowOf((id: id is String ? id : null, name: name))?['id'];
    if (swapDays.containsKey(rowId)) {
      (doneDays[rowId as String] ??= {}).add(day);
    }
  }
  return keptSwappingAway(
    swapDays: swapDays,
    doneDays: doneDays,
    todayKey: todayKey,
  );
}
