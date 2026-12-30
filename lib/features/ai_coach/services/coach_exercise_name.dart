import 'package:icanbefitter/core/services/hive_service.dart';
import 'package:icanbefitter/core/services/swap_service.dart';
import 'package:icanbefitter/core/services/workout_schedule_read_service.dart';
import 'package:icanbefitter/core/utils/ist_date.dart';

/// The name a coach `log_set` id stands for: a library row's, then a custom
/// row's (by key, then by its nested `id`), else null (the id is then used as
/// the name). Reads `exerciseBox` and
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

/// The name and id a coach log of [typed] is stored under. Every door of the
/// coach asks here, or a day holds one exercise twice. The exercise of the day's
/// own plan comes first, by the name the plan has for it: Train logs under that
/// name and the day counts by it, also when the library calls it otherwise by
/// now. Then the row the coach means, else the words as typed ([known] false).
/// [day] is UTC midnight of the IST day, null for today.
/// [type] is the library's logging type of the exercise: the plan's name can be
/// one the library no longer knows, and the writer looks a type up by name.
({String? id, String name, bool known, String? type}) coachLogExercise(
    String typed,
    {DateTime? day}) {
  try {
    final row =
        SwapService.resolveCoachExercise(HiveService.instance, typed);
    final type = row?['logging_type'] as String?;
    final planned = _planned(day);
    final slot =
        SwapService.slotOfCoachExercise(HiveService.instance, planned, typed);
    if (slot != -1) {
      final plan = planned[slot] as Map;
      final name = plan['exercise_name'];
      if (name is String && name.trim().isNotEmpty) {
        final id = '${plan['exercise_id'] ?? ''}';
        return (
          id: id.isNotEmpty ? id : row?['id']?.toString(),
          name: name,
          known: true,
          type: type,
        );
      }
    }
    final meant = coachExerciseRow(typed);
    if (meant != null) {
      return (
        id: meant.id,
        name: _swappedOut(planned, typed, meant.id) ?? meant.name,
        known: true,
        type: type,
      );
    }
  } catch (_) {
    // no boxes: as it always was
  }
  return (id: null, name: typed, known: false, type: null);
}

List<dynamic> _planned(DateTime? day) {
  final date = day ?? utcDateOfIstDateStr(istTodayStr());
  final plan = date == null
      ? null
      : WorkoutScheduleReadService.instance.rawScheduleRow(date);
  return plan?['exercises'] is List ? plan!['exercises'] as List : const [];
}

/// The name of an exercise that was swapped out of the day: the day counts its
/// place as done by that name too (`plannedExerciseLoggedName`).
String? _swappedOut(List<dynamic> planned, String typed, String? id) {
  for (final e in planned) {
    final from = e is Map ? e['swapped_from'] : null;
    if (from is! String || from.trim().isEmpty) continue;
    if (from == typed || (id != null && coachExerciseRow(from)?.id == id)) {
      return from;
    }
  }
  return null;
}
