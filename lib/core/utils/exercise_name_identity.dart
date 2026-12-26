/// One exercise name per workout day (OI-358).
///
/// The Active Workout screen keys each card by exercise name (a reorder keeps
/// its card that way), and `WorkoutWriteService.exlogKey` saves one log row per
/// name per date, so two entries with one name cannot work: the screen throws
/// and the logs collapse. These helpers are the one definition of "the same
/// name" for every writer that can add a name to a day.
library;

import 'pg_text.dart';

/// The identity of an exercise name. Keep this equal to the normalisation
/// `WorkoutWriteService.exlogKey` hashes: two names that share a key here save
/// to one log row. Pinned by `exercise_name_unique_in_day_behavioral_test.dart`.
/// Asked of the text that is stored ([pgSafeText], OI-751): whoever asks with a
/// name as it was typed finds the row that holds its clean form.
String exerciseNameKey(String name) => pgSafeText(name).toLowerCase().trim();

/// The one spelling an exercise-log row stores for [callerName] (OI-567,
/// diagnose `b2b6c1`): among [knownNames] (the library's and the user's custom
/// exercises' own names), the names that share [callerName]'s [exerciseNameKey]
/// (the same key `exlogKey` hashes, so the log row's key never changes). Exactly
/// one distinct spelling among them -> that spelling, RAW (untrimmed: the cloud
/// key is the exact stored text, and Train passes the plan's raw copy of it).
/// None, or two or more distinct spellings (ambiguous) -> null: the caller keeps
/// its own name. Aliases are not names here: an alias is a different key.
String? canonicalExerciseSpelling(
  String callerName,
  Iterable<String?> knownNames,
) {
  final key = exerciseNameKey(callerName);
  if (key.isEmpty) return null;
  String? found;
  for (final name in knownNames) {
    if (name == null || exerciseNameKey(name) != key) continue;
    if (found == null) {
      found = name;
    } else if (found != name) {
      return null;
    }
  }
  return found;
}

/// The key for "is this name already taken" when a custom exercise is created:
/// [exerciseNameKey], with every run of spaces (non-breaking ones too) read as
/// one space and curly apostrophes read as straight ones, so neither "Barbell
/// Bench  Press" nor "Child’s Pose" can pose as a new name. Exercise search
/// compares with it too, so a name the guard calls taken is one search finds.
/// Cleaned ([pgSafeText]) before the runs of spaces are read, for a character
/// taken out may join two of them.
/// NOT the log identity: `exlogKey` and the one-per-day rules keep
/// [exerciseNameKey].
String exerciseDuplicateKey(String name) => exerciseNameKey(pgSafeText(name)
    .replaceAll(RegExp('[‘’ʼ]'), "'")
    .replaceAll(RegExp(r'\s+'), ' '));

/// [exerciseDuplicateKey], remembering each answer: for a caller that
/// compares many names against the same rows (the coach's template lookup
/// walks the exercise list once per exercise; OI-538 3d-ii).
String Function(String) cachedExerciseDuplicateKey() {
  final cache = <String, String>{};
  return (name) => cache.putIfAbsent(name, () => exerciseDuplicateKey(name));
}

/// The name on a stored row. Both shapes exist: `exercise_name` on schedule
/// rows and `createTemplate` rows, `name` on library rows and in the template
/// builder, both on restored templates. Null when the row has neither, which
/// includes the empty map a malformed slot parses to.
String? exerciseRowName(Map row) {
  for (final key in const ['exercise_name', 'name']) {
    final value = row[key];
    if (value is String && value.trim().isNotEmpty) return value;
  }
  return null;
}

/// The keys of [names], skipping any without a name. The set is growable: a
/// planner adds each name it hands out.
Set<String> exerciseNameKeysOf(Iterable<String?> names) => {
      for (final name in names)
        if (name != null && name.trim().isNotEmpty) exerciseNameKey(name),
    };

/// [rows] with only the first of each name, in order. A row without a name is
/// not an exercise identity and is always kept.
List<T> firstPerExerciseName<T>(
  Iterable<T> rows,
  String? Function(T row) nameOf,
) {
  final seen = <String>{};
  final kept = <T>[];
  for (final row in rows) {
    final name = nameOf(row);
    if (name == null || name.trim().isEmpty || seen.add(exerciseNameKey(name))) {
      kept.add(row);
    }
  }
  return kept;
}
