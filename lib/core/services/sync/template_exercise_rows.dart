// OI-771 (diagnose 6d2f94): the exercises of a template as the restore writes
// them. The cloud's `template_exercises` holds four things of an exercise: its
// name, sets, reps and type (no rest since migration 067). What it does not hold
// comes from the row that stands on this phone, else from the exercise
// itself: the user's own, or the library's.

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

import '../../../shared/repositories/exercise_repository.dart';
import '../../utils/exercise_name_identity.dart';
import '../auto_appended_custom.dart' show isLibraryRow;
import '../hive_service.dart';

/// The exercises of [cloudRows], which stand in their order. [held]: the
/// exercises of the same template or day on this phone. An empty cloud list is
/// a template that another phone is just sending (its name first, its exercises
/// after it): what is held stays.
List<Map<String, dynamic>> templateExercisesFromCloud(
  List<dynamic> cloudRows, {
  Object? held,
  ExerciseLookup? lookup,
}) {
  final known = lookup ?? ExerciseLookup();
  if (cloudRows.isEmpty && held is List) {
    return [for (final e in held.whereType<Map>()) withExerciseDefaults(e, known)];
  }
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
        }, known),
  ];
}

/// [row] with what it lacks of its exercise: the rest between sets, and what
/// the warm-up and the time estimate read.
Map<String, dynamic> withExerciseDefaults(
    Map<dynamic, dynamic> row, ExerciseLookup lookup) {
  final out = {for (final e in row.entries) '${e.key}': e.value};
  const from = {
    'rest_seconds': 'default_rest_secs',
    'category': 'category',
    'exercise_type': 'exercise_type',
    'equipment_needed': 'equipment_needed',
  };
  if (from.keys.every((k) => out[k] != null)) return out;
  final exercise = lookup.named(exerciseRowName(row) ?? '');
  if (exercise == null) return out;
  from.forEach((to, source) {
    if (out[to] == null && exercise[source] != null) out[to] = exercise[source];
  });
  return out;
}

/// What the push sends of [row], an exercise of a template on this phone.
Map<String, dynamic> templateExerciseToCloud(Map<dynamic, dynamic> row) {
  // F17 (2026-07-02): the exercise's own defaults where the Builder's row has
  // no sets or reps, else the cloud's row says nothing.
  final sets = row['sets'] ?? row['default_sets'];
  final reps = row['reps'] ?? row['default_reps'];
  return {
    'exercise_name': row['exercise_name'] ?? row['name'] ?? '',
    'logging_type': row['logging_type'] ?? 'weight_reps',
    if (sets != null)
      'prescribed_sets': sets is int ? sets : int.tryParse(sets.toString()),
    if (reps != null) 'prescribed_reps': reps.toString(),
  };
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

/// [templateMarkOf] the template as it stands on this phone, once it is sent.
String templateMarkOfHeld(Object? exercises) => templateMarkOf([
      if (exercises is List)
        for (final e in exercises) templateExerciseToCloud(e is Map ? e : const {}),
    ]);

int _setsOf(Object? v) => switch (v) {
      final num n => n.toInt(),
      final String s => int.tryParse(s) ?? 3,
      _ => 3,
    };

/// The exercises of one restore, each looked up once: a search reads the whole
/// library, and an own exercise has fields that stay empty and would be searched
/// again for each of its days at every start.
class ExerciseLookup {
  final _known = <String, Map<dynamic, dynamic>?>{};

  /// The user's own exercise of that name, else the library's, else one of the
  /// community: the order of the pickers and of `SwapService.coachExerciseByName`.
  /// Null when no box is open or knows it, and for no name.
  Map<dynamic, dynamic>? named(String name) {
    final key = exerciseDuplicateKey(name);
    if (key.isEmpty) return null;
    return _known.putIfAbsent(key, () {
      if (debugOnSearchForTests case final hook?) hook(key);
      return _search(key);
    });
  }
}

@visibleForTesting
void Function(String key)? debugOnSearchForTests;

Map<dynamic, dynamic>? _search(String key) {
  try {
    final hive = HiveService.instance;
    return _own(hive.customBox, key) ??
        ExerciseRepository.firstExactNameWhere(
            hive.exerciseBox, key, isLibraryRow) ??
        ExerciseRepository.firstExactNameWhere(
            hive.exerciseBox, key, (row) => !isLibraryRow(row));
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
