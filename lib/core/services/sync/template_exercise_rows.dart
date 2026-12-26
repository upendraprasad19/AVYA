// OI-771 (diagnose 6d2f94): the exercises of a template as the restore writes
// them. The cloud's `template_exercises` holds four things of an exercise: its
// name, sets, reps and type (no rest since migration 067). What it does not hold
// comes from the row that stands on this phone, else from the exercise
// itself: the library's, or the user's own.

import 'package:hive/hive.dart';

import '../../../shared/repositories/exercise_repository.dart';
import '../../utils/exercise_name_identity.dart';
import '../hive_service.dart';

/// The exercises of [cloudRows], which stand in their order. [held]: the
/// exercises of the same template or day on this phone.
List<Map<String, dynamic>> templateExercisesFromCloud(
  List<dynamic> cloudRows, {
  Object? held,
}) {
  final here = <String, Map<dynamic, dynamic>>{
    if (held is List)
      for (final row in held.reversed)
        if (row is Map) exerciseNameKey(exerciseRowName(row) ?? ''): row,
  };
  return [
    for (final raw in cloudRows)
      if (raw is Map)
        withExerciseDefaults({
          ...?here[exerciseNameKey('${raw['exercise_name'] ?? ''}')]
              ?.map((k, v) => MapEntry('$k', v)),
          'exercise_name': raw['exercise_name'],
          'name': raw['exercise_name'],
          'logging_type': raw['logging_type'] ?? 'weight_reps',
          'sets': _setsOf(raw['prescribed_sets']),
          // A text: the library has ranges such as "8-12".
          'reps': raw['prescribed_reps']?.toString() ?? '10',
        }),
  ];
}

/// [row] with what it lacks of its exercise: the rest between sets, and what
/// the warm-up and the time estimate read.
Map<String, dynamic> withExerciseDefaults(Map<dynamic, dynamic> row) {
  final out = {for (final e in row.entries) '${e.key}': e.value};
  const from = {
    'rest_seconds': 'default_rest_secs',
    'category': 'category',
    'exercise_type': 'exercise_type',
    'equipment_needed': 'equipment_needed',
  };
  if (from.keys.every((k) => out[k] != null)) return out;
  final exercise = _exerciseNamed(exerciseRowName(row) ?? '');
  if (exercise == null) return out;
  from.forEach((to, source) {
    if (out[to] == null && exercise[source] != null) out[to] = exercise[source];
  });
  return out;
}

/// What the cloud's copy of a template says, as one text: two equal texts are
/// the same template. A day carries it (`template_mark`), so a later start
/// knows whether the template was changed on another phone since.
String templateMarkOf(List<dynamic> cloudRows) => [
      for (final raw in cloudRows)
        if (raw is Map)
          [
            exerciseNameKey('${raw['exercise_name'] ?? ''}'),
            raw['prescribed_sets'],
            raw['prescribed_reps'],
            raw['logging_type'],
          ].join('|'),
    ].join('\n');

int _setsOf(Object? v) => switch (v) {
      final num n => n.toInt(),
      final String s => int.tryParse(s) ?? 3,
      _ => 3,
    };

/// The library's exercise of that name, else the user's own. Null when neither
/// box is open or knows it.
Map<dynamic, dynamic>? _exerciseNamed(String name) {
  final key = exerciseDuplicateKey(name);
  try {
    final hive = HiveService.instance;
    return ExerciseRepository.firstExactNameWhere(
            hive.exerciseBox, key, (_) => true) ??
        _own(hive.customBox, key);
  } catch (_) {
    return null;
  }
}

Map<dynamic, dynamic>? _own(Box<dynamic> box, String key) {
  for (final k in box.keys) {
    final row = box.get(k);
    if (row is Map &&
        ExerciseRepository.isCustomExerciseRow(k, row) &&
        exerciseDuplicateKey('${row['name'] ?? ''}') == key) {
      return row;
    }
  }
  return null;
}
