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
({String? id, String name, bool known}) coachLogExercise(String typed,
    {DateTime? day}) {
  try {
    final date = day ?? utcDateOfIstDateStr(istTodayStr());
    final plan = date == null
        ? null
        : WorkoutScheduleReadService.instance.rawScheduleRow(date);
    if (plan?['exercises'] case final List planned) {
      final slot =
          SwapService.slotOfCoachExercise(HiveService.instance, planned, typed);
      final row = slot == -1 ? null : planned[slot] as Map;
      final name = row?['exercise_name'];
      if (name is String && name.trim().isNotEmpty) {
        final id = '${row!['exercise_id'] ?? ''}';
        return (id: id.isEmpty ? null : id, name: name, known: true);
      }
    }
    final row = coachExerciseRow(typed);
    if (row != null) return (id: row.id, name: row.name, known: true);
  } catch (_) {
    // no boxes: as it always was
  }
  return (id: null, name: typed, known: false);
}
