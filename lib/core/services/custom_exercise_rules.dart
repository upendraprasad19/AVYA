/// Pure rules of a user's own custom exercises (plan
/// `docs/plans/custom-exercise-delete.md`, section 1): the key prefix, the id a
/// row SHOWS, and the lock an approved exercise gets. No Hive, no network:
/// `WorkoutWriteService.deleteCustomExercise` and the settle apply them, and the
/// tests pin each on its own. `storedUuidOf` / `isUuidShape` are reused from
/// `custom_food_rules.dart` (one uuid rule for both kinds of custom item).
library;

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:icanbefitter/core/utils/pg_text.dart';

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

/// The type of an own exercise whose row carries none (an older build's): the
/// one the create sheet starts on. The cloud's column takes no null.
const String kCustomExerciseDefaultType = 'weight_reps';

/// The longest name of a custom exercise or a template, after `trim()`, in
/// characters as a person counts them ([shownLength]; OI-604, OI-756).
const int kCustomNameMax = 60;

/// The most UTF-16 units such a name may take. A character a person sees can
/// be built from any number of code points (marks piled on one letter), so the
/// count alone bounds nothing that is stored. 600 holds 60
/// Hindi conjuncts (3 to 6 each); of the longest emoji (11 to 15) about 50.
const int kCustomNameMaxUnits = 600;

/// How many characters a person sees in [s]: what a text field's `maxLength`
/// counts, so a field and the rule behind it never differ (OI-756: the rule
/// counted UTF-16 units and refused a Hindi name of 40 letters). The server
/// counts the same with `Intl.Segmenter`
/// (`supabase/functions/_shared/custom_name_rules.ts` `shownLength`).
int shownLength(String s) => s.characters.length;

/// OI-604: the one name rule of a NEW custom exercise or template, or null
/// when the name is fine: not blank after `trim()`, at most [kCustomNameMax]
/// characters and [kCustomNameMaxUnits] units after it, both asked of the text
/// that is stored ([pgSafeText], OI-751). [what] is `Exercise` or `Template`.
/// Coach and app use one rule (rule 25): the server port is
/// `supabase/functions/_shared/custom_name_rules.ts` `customNameError`, and
/// both read `_shared/testdata/custom_name_fixture.json`
/// (`test/contracts/custom_name_parity_test.dart`).
String? customNameError(String raw, {required String what}) {
  final t = pgSafeText(raw).trim();
  if (t.isEmpty) return '$what name cannot be empty.';
  if (t.length > kCustomNameMaxUnits || shownLength(t) > kCustomNameMax) {
    return '$what name must be $kCustomNameMax characters or less.';
  }
  return null;
}

/// The bounds of a custom exercise's defaults (number-field 3c-2d, 9b4f2e).
/// Here, pure, beside the other custom-exercise rules: the create writer
/// (`WorkoutRepository.createCustomExercise`) and the sheet both read it.
/// Coach and app use one rule (rule 25): these are the coach tool's own
/// numbers (`supabase/functions/_shared/tools/workout/createCustomExercise.ts`
/// `defaultSets` / `defaultReps` / `defaultDurationSeconds`), pinned by
/// `test/contracts/custom_exercise_bounds_parity_test.dart`. Reps top out at
/// 60, the same as a logged set (`kLogRepsMax`, founder call 2026-12-15,
/// OI-689; the parity test pins all three together).
const kCustomExerciseDefaultBounds = (
  setsMin: 1,
  setsMax: 10,
  repsMin: 1,
  repsMax: 60,
  durationMin: 5,
  durationMax: 3600,
);

final String kCustomSetsBoundMessage =
    'Default sets: ${kCustomExerciseDefaultBounds.setsMin} to '
    '${kCustomExerciseDefaultBounds.setsMax}.';
final String kCustomRepsBoundMessage =
    'Default reps: ${kCustomExerciseDefaultBounds.repsMin} to '
    '${kCustomExerciseDefaultBounds.repsMax}, like 10 or 8-12.';
final String kCustomDurationBoundMessage =
    'Default duration: ${kCustomExerciseDefaultBounds.durationMin} to '
    '${kCustomExerciseDefaultBounds.durationMax} seconds.';

/// A custom exercise's reps text: null when fine. Null or empty is fine (the
/// default); `N` or `N-M` with each in the bounds and `M >= N` is fine;
/// anything else (`12-8`, `0`, `AMRAP`) is [kCustomRepsBoundMessage]. The
/// writer (create) and the sheet (create, and edit on a CHANGED reps field
/// only) both call it, so a legacy `AMRAP` survives an edit that leaves it.
String? customRepsTextError(String? text) {
  final t = text?.trim() ?? '';
  if (t.isEmpty) return null;
  final m = RegExp(r'^(\d{1,3})(?:-(\d{1,3}))?$').firstMatch(t);
  if (m == null) return kCustomRepsBoundMessage;
  final b = kCustomExerciseDefaultBounds;
  final low = int.parse(m.group(1)!);
  final high = m.group(2) == null ? low : int.parse(m.group(2)!);
  if (low < b.repsMin || high > b.repsMax || high < low) {
    return kCustomRepsBoundMessage;
  }
  return null;
}

/// The first bound a custom exercise's [edited] defaults break, or null.
/// Checks only the fields whose value differs from [old] (the stored row; an
/// empty map for a create), so a legacy exercise with 12 stored sets saves
/// when only its name, muscles or sharing change. Keys: `default_sets` (int),
/// `default_reps` (the text as the user left it; blank is fine),
/// `default_duration_seconds` (int; the stored row may carry the cloud twin
/// `default_duration_secs`). A key absent from [edited] is not checked.
String? customExerciseDefaultsError(
    Map<String, dynamic> old, Map<String, dynamic> edited) {
  final b = kCustomExerciseDefaultBounds;
  bool changed(String key, Object? oldValue) =>
      edited.containsKey(key) &&
      // Trimmed both sides: the sheet trims what it reads, so a legacy
      // " AMRAP " that is left alone is not a change (3c-2d B-pass nit 3).
      '${edited[key]}'.trim() != '${oldValue ?? ''}'.trim();
  if (changed('default_sets', old['default_sets'])) {
    final v = edited['default_sets'];
    if (v is! int || v < b.setsMin || v > b.setsMax) {
      return kCustomSetsBoundMessage;
    }
  }
  if (changed('default_reps', old['default_reps'])) {
    final error = customRepsTextError(edited['default_reps']?.toString());
    if (error != null) return error;
  }
  if (changed('default_duration_seconds',
      old['default_duration_secs'] ?? old['default_duration_seconds'])) {
    final v = edited['default_duration_seconds'];
    if (v is! int || v < b.durationMin || v > b.durationMax) {
      return kCustomDurationBoundMessage;
    }
  }
  return null;
}
