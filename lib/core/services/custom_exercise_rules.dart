/// Pure rules of a user's own custom exercises (plan
/// `docs/plans/custom-exercise-delete.md`, section 1): the key prefix, the id a
/// row SHOWS, and the lock an approved exercise gets. No Hive, no network:
/// `WorkoutWriteService.deleteCustomExercise` and the settle apply them, and the
/// tests pin each on its own. `storedUuidOf` / `isUuidShape` are reused from
/// `custom_food_rules.dart` (one uuid rule for both kinds of custom item).
library;

/// Prefix of a custom exercise's `customBox` key (`custom_exercise_<ms>` for an
/// exercise made on this device, `custom_exercise_<cloud id>` for one restored).
const String kCustomExerciseKeyPrefix = 'custom_exercise_';

/// The id the delete, the settle and the drain group a custom-exercise row by:
/// the stored `id` when it is a non-empty String, else the WHOLE Hive key (NOT
/// the food rule, which returns the key suffix). It agrees with what
/// `ExerciseRepository.getCustomExercises` shows for every row a writer makes
/// (a String id, or none); the repository substitutes the key only for a NULL
/// id, so a hand-made row with an empty or non-String id is shown with that
/// value and grouped here by its key.
String shownCustomExerciseId(String key, Map row) {
  final id = row['id'];
  return id is String && id.isNotEmpty ? id : key;
}

/// An exercise the community approved is locked: the row other users read, so
/// it is not deleted. Server-owned flag, read only through this function.
bool customExerciseLocked(Map row) => row['approved_for_library'] == true;
