import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart';

/// The name a coach `log_set` id stands for: a library row's, then a custom
/// row's (by key, then by its nested `id`), else null (the id is then used as
/// the name). Top-level so the Log workout sheet resolves a row to exactly
/// the name the dispatcher will log under (OI-693). Reads `exerciseBox` and
/// `customBox` unguarded: a caller outside a signed-in session guards it.
String? coachExerciseNameForId(String exerciseId) =>
    coachExerciseRow(exerciseId)?.name;

/// The exercise the coach means by [idOrName], by the ONE lookup of every coach
/// door (`SwapService.resolveCoachExercise`): its own id (null for a row that has
/// none) and its name. Null when nothing is called that.
({String? id, String name})? coachExerciseRow(String idOrName) {
  final row = SwapService.resolveCoachExercise(HiveService.instance, idOrName);
  final name = row?['name'];
  if (row == null || name is! String || name.trim().isEmpty) return null;
  final id = row['id']?.toString() ?? '';
  return (id: id.isEmpty ? null : id, name: name);
}
