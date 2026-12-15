# One number field, no backspacing — unit 3c: coach and train fields (founder 2026-12-14)

Status: plan v7, CONVERGED for every unit. Round 6 (3c-1, 3c-2a, 3c-2c): no P0/P1; 3c-2c CONVERGED; 3c-1 and 3c-2a had wording and mechanical items only (`mechanical_only: true`), folded in "Round 6 folds". Earlier: plan v6, for review round 6 of 3c-1, 3c-2a and 3c-2c (round 5: 3c-2b and 3c-2d CONVERGED; 3c-1, 3c-2a, 3c-2c HARDEN with 4 P2, no P0/P1, folded in "Round 5 folds", which win over every earlier section). Round 4: HARDEN, 14 P2, folded in "Round 4 folds". Earlier history: plan v4, for review round 4 of 3c-1 and 3c-2 (round 1: HARDEN, 5 P1
+ 8 P2; round 2: 3c-0 CONVERGED, 3c-1 and 3c-2 HARDEN with 2 P1 + 7 P2;
round 3: HARDEN, 1 P1 + 7 P2 + nits; all folded, see the folds sections).
3c-0 is BUILT and landing (PR 523, diagnose `7b3d9e`; its B-pass moved the
Train card's `?? 8` into one `trainPlanReps`). **v4 splits 3c-2 into four
PRs (§4.12.1: round 3 still found new material issues), so each piece can
converge alone.** Where v4 and an earlier bullet disagree, the "Round 3
folds" section wins.
Founder approval: the founder approved this in chat on 2026-12-14 ("let's go with your
recommendations"), which means ONE shared number field on every screen. Unit 3a
built the field (`WardNumberInput`, `lib/shared/widgets/wardroom/ward_number_input.dart`)
and its rules (`NumberInputFormatter` / `parseNumberInput`,
`lib/core/utils/number_input.dart`). See `docs/plans/number-field-3a.md`.
Unit 3b covers the nutrition fields (`docs/plans/number-field-3b.md`); it adds
`enabled` and `fieldKey` to `WardNumberInput` and lands before 3c-1.
Task board: https://claude.ai/artifact/XyRQrAHEa9GVQVi9rg3qP3
Inventory: a read-only sweep of `lib/features/train` and `lib/features/ai_coach`
(2026-12-14). All number fields are in the six files below. Every other
TextField in those features is text.
Execution: inline, one worktree per branch, each branch cut from `main` after
the previous one merged.

## Slicing

Six PRs (3c-0, 3c-1, 3c-2a..d), each its own branch from `main`, each through CI and a B-pass.
- **3c-0, the crash** (branch `number-field-3c`): bug 1 only (one reader, one
  pure prefill function, the fixtures). No shared-code change, so it ships at
  once and the coach sheet stops crashing while 3c-1 is reviewed.
- **3c-1, coach fields** (branch `number-field-3c-1`, after 3b merges):
  `log_workout_sheet.dart` fields, `workout_log_confirm_card.dart` (bug 2) and
  the shared deletion rule (below).
- **3c-2a, the set row** (branch `number-field-3c-2a`, after 3c-1):
  `set_input_row.dart`, the shared faded-box tap option, bugs 3, 7 and 8.
- **3c-2b, the finish dialog** (branch `number-field-3c-2b`): bug 4.
- **3c-2c, the edit-workout-log sheet** (branch `number-field-3c-2c`): bug 5.
- **3c-2d, the custom exercise sheet** (branch `number-field-3c-2d`): bug 6
  and its coach-one-rule row.
  Each 3c-2 piece is cut from `main` after the previous one merged (they share
  `log_exercise_logic.dart` and `set_log_copy.dart`).
Tier: M for 3c-0 and 3c-1 (ai_coach and shared widget code). 3c-2 adds a
coach-one-rule parity test and a `docs/architecture/coach-one-rule.md` row
(bug 6), so it is M with that doc row reviewed; no Edge Function changes, no
schema, `plan_generator.dart` untouched.

## Shared field changes (round 1 P1-1, P1-4)

1. **3c-1: a deletion may repair a malformed value** (round 2 P1-A). The
   coach can draft a negative weight or reps (`_ExerciseRow._badSet`,
   `workout_log_confirm_card.dart:~503`); `DraftSetInputFormatter` let
   backspace walk `-5.0` down to empty
   (`workout_log_confirm_card_saved_signal_test.dart:~1330-1345`); the shared
   formatter refuses `-5.0 -> -5.` and `-5 -> -`. The rule added to
   `NumberInputFormatter.formatEditUpdate`, in this order:
   - **Text unchanged** (`newValue.text == oldValue.text`, e.g. a selection or
     composing change only): return `newValue` as given (today an invalid
     `-5.0` with a new composing range returns `oldValue` and drops it). The
     composing test (`:1317-1324`) pins exactly this: same text, the new
     composing range kept.
   - **Pure deletion from a MALFORMED old text**: when the OLD text fails the
     shape check (`-5.0`, `1.2.3`) and the new text is the old text with one
     contiguous range removed (shorter, common prefix, old tail == new tail:
     the definition of `DraftSetInputFormatter.isDeletion`, `:681-688`),
     accept it. The result holds only characters of the old text. A paste that
     happens to have that form is accepted the same way (harmless for the
     same reason).
   - **Otherwise the normal rule**, unchanged. A shape-valid old text is never
     helped by the deletion rule, so deleting the dot of `12.34` in a 3.2
     box (giving `1234`, 4 integer digits) is still refused: limits always
     hold for a shape-valid value.
   Tests in `test/core/number_input_test.dart`: `-5.0 -> -5. -> -5 -> - -> ''`
   accepted step by step; `1.2.3` minus one dot accepted; `12.34 -> 1234` in
   a 3.2 field refused; `100.5 -> 1005` in a 3.1 field refused; a text-equal
   update keeps its composing range. No existing 3a case expects a deletion
   to be refused (reviewer read the file); the full file is re-run. The
   walk-down widget case stays in the confirm card test.
2. **3c-2: `selectAllOnEveryTap`** (bool, default false) on `WardNumberInput`:
   when true, every tap selects the whole text, not only the focusing tap.
   The set row passes `selectAllOnEveryTap: faded`: a faded box holds the
   app's own prefill, and today every tap on it selects all
   (`set_input_row.dart:~249`; test P3, `log_exercise_card_flip_test.dart:~134-153`,
   stays green unchanged). A typed (non-faded) box follows the shared rule.
   `test/widgets/wardroom/ward_number_input_test.dart` gains the option's test
   (two taps on a box with the option both select all; without it the second
   places the caret).

## Bugs found by the inventory (each verified in code, 2026-12-14)

### 3c-0

1. **The coach's Log workout sheet throws on every planned day.**
   - Reproduced 2026-12-14: `type 'String' is not a subtype of type 'num?'`.
   - Writer: `PlannedExercise.toMap` (`lib/shared/repositories/plan_engine/models.dart:227`)
     stores `'reps': reps` with `final String reps` (:125). Every other writer of
     `schedule_` exercises also writes a String (`swap_service.dart:833`,
     `lib/core/services/template_service.dart:363`,
     `lib/core/services/sync/sync_workout.dart:2266`, `:2871`,
     `lib/features/train/repositories/workout_repository.dart:1565`). Reader: `log_workout_sheet.dart:136`,
     `m['reps'] as num?`, inside `_load`, called from `initState`.
   - The tests missed it because their fixtures seed `'reps': 8`, an int (the
     reader's type): `log_workout_sheet_completed_day_test.dart:151`, `:171`
     and `compass_redesign_test.dart:215`, `:222`, `:294`, `:461`, `:548`,
     `:602`, `:649`. Recurrence class: a fixture seeded with the reader's key
     or type hides drift (memory `feedback_fixture_seeded_with_readers_key_hides_drift`).
   - Fix: read reps as num OR String. A pure `planRepsPrefill(String) -> int?`
     in `lib/features/train/services/log_exercise_logic.dart` (moved from
     `_parseRepsMidpoint`, `exercise_card.dart:444`; callers `:298`, `:864`,
     `:931`): the midpoint of a range, the number for a plain number, and NULL
     for text it cannot read (`AMRAP`, `30s`, `30s sprint / 60s walk`). The
     Train card keeps its `?? 8` at its call sites (behaviour unchanged there);
     the coach sheet shows a blank box for null, so a plank or cardio finisher
     is never pre-logged as 8 reps. The sheet's plan weight prefill uses
     `formatWeightDisplayValue` (moved to `lib/core/utils/weight_text.dart`,
     `screen.dart` re-exports nothing; `exercise_card_weight_display_format_test.dart`
     changes its import) instead of `toString()` (no `27.900000000000002`).
   - Commit `fix(ai_coach): the log workout sheet opens on a planned day`, with a
     diagnose doc and regression tests: the sheet seeded through
     `PlannedExercise.toMap` with `'8-12'`, `'10'` and `'AMRAP'`; the
     `planRepsPrefill` table (pure). Every int-reps fixture above is reseeded
     through `PlannedExercise.toMap`.

### 3c-1

2. **The confirm card's edit sheet rounds a weight the user never touched.**
   - `workout_log_confirm_card.dart:736` prefills `s.weightKg?.toStringAsFixed(1)`.
     `_save` (:754-775) parses every row's text and writes every set back
     (`updateSet` replaces the whole `DraftSet`, `ai_coach_provider.dart:2339-2357`).
   - So an untouched SAVE CHANGES turns a draft weight of 62.25 into 62.3.
   - Fix: prefill with `formatWeightDisplayValue` (2 decimals, a clean `.0`
     dropped). `_save` compares PER FIELD: a field whose text equals its
     prefill keeps the draft's own value (62.123 stays 62.123 when only reps
     change); a changed field is parsed with `parseNumberInput`; a non-empty
     unparseable text (a lone `.`, a `-5.` left by a deletion) blocks the save
     with the inline message the sheet already uses for a bad set. Stated
     corners (round 2 P2-F): retyping the prefill's own text (`62.12` over a
     draft of 62.123) equals the prefill and keeps 62.123; an UNEDITED
     seeded negative saves unchanged, as today; a seeded `-5` edited to `-`
     is non-empty and unparseable and blocks. Next order follows the row's
     fields as shown: weight then reps for a weighted row, reps alone for an
     unweighted row (`isWeighted`). The card's
     summary text (`_badSet` / `_summary`, `:~523`, `:~555`) stays 1 decimal:
     it is display only.
   - `DraftSetInputFormatter` is deleted; its users are only these two fields
     and its test (`:1299-1303`), which moves onto `NumberInputFormatter` cases
     (the deletion rule above carries its walk-down behaviour).
   - Commit `fix(ai_coach): saving a workout draft keeps the weights you did not
     edit`, with a diagnose doc and regression tests (62.25 untouched stays
     62.25; 62.123 with only reps changed stays 62.123; a lone `.` blocks).

### 3c-2

3. **The set row's SEC box cannot hold its own maximum.**
   - `set_input_row.dart:252-255` caps int boxes at 4 characters, but
     `kMaxSetDurationSec` is 21600 (`workout_write_service.dart:85`). `10800`
     typed is cut to `1080` (18 minutes instead of 3 hours).
   - Fix: the shared formatter with per-box limits (below); refused, never cut.
   - Cloud caveat (round 1 P2-5): the cloud per-set CHECK is still 0..3600
     until OI-391, and `sync_workout.dart:~522` clamps the pushed per-set
     duration to 3600, so a 3-hour set saves locally but restores as 1 hour on
     a new device. That is OI-391's open defect, cited in the diagnose doc and
     the device check; 3c does not change the cloud.
   - Commit `fix(train): a set's seconds box takes up to 6 hours`.
4. **The finish dialog changes the duration without saying so.**
   - `finish_dialog.dart:200-203`: `(int.tryParse(text) ?? elapsed).clamp(0, 999)`
     and `.clamp(0, 59)`. A pasted `90` seconds saves as 59; an empty field
     saves the timer's value; `-5` saves as 0.
   - Fix: the shared field (minutes 3.0, seconds 2.0). The dialog body becomes
     a private `StatefulWidget` (`_FinishDurationDialog`) that owns both
     controllers, listens to them, and disposes them in its own
     `State.dispose` (never after the `await showDialog`, which completes while
     the exit transition still shows the fields; round 2 P2-D). It builds the
     whole `AlertDialog`, so COMPLETE (in `actions`) rebuilds per keystroke:
     `onPressed: blocked || !durationValid ? null : ...`, keeping today's
     `blocked` rule; `durationValid` = both texts parse, seconds <= 59. The
     `MIN : SEC` line turns `AppColors.warn` while invalid. No clamp remains. The
     56 dp minutes box with 3 digits at font size 22 is measured with the real
     font (memory `feedback_measure_the_font_before_claiming_a_layout`); widened
     if it does not fit.
   - Commit `fix(train): the workout duration you finish with is the one you typed`.
5. **The edit-workout-log sheet saves a mistyped number as nothing.**
   - `edit_workout_log_sheet.dart:477-482`, `:624-629` allow `[0-9.]` with no
     cap; `double.tryParse(...) ?? 0` (:1042, :1154) makes `1.2.3` or `.` 0,
     the set map drops it (`if (weight > 0)`, :1051), and the sheet says
     "Workout log updated".
   - Fix:
     - The shared field. The formatter still allows `.` and `5.` while typing,
       so the save checks every number box: a non-empty text that
       `parseNumberInput` cannot read blocks the save with an inline message,
       beside the existing `minutesBox` check (`:~1015-1030`).
     - Per-set reps: the live path's 1..60 rule's UPPER bound only, extracted
       from the nested closure in `validateSetInputs`
       (`log_exercise_logic.dart:116`) into a top-level pure
       `repsAboveCeiling(String text, String loggingType) -> bool` (true for
       a rep-counting type, `_repsCeilingTypes`, and a parsed value above
       `kLogRepsMax`), used by both. A blank or 0 stays acceptable in the
       edit sheet (today `if (reps > 0)` drops the set); `validateSetInputs`
       keeps its own "empty" failure in its own branch (round 2 P2-E).
     - "Changed" baseline: `EditLogSetRow` / `EditLogExerciseRow` gain the
       box's initial text (`initialReps`, and for the unparseable check every
       number box's initial text), set in `fromLog`; a box counts as changed
       when its text differs from that (a retype of the same text is
       unchanged). The reps ceiling and the unparseable check apply to
       CHANGED boxes only, so a legacy row with reps above 60, or a blank,
       never blocks a save of another field.
     - Refusal path: `editSheetUpdatesFor` returns two new error codes,
       `reps_above_max` and `number_unreadable`; `toFailureCopy` and
       `partialSaveCopy` (`lib/core/copy/set_log_copy.dart:29-71`) map them to
       `kRepsTooHighMessage` (bug 8's wording) and `Check the numbers: one
       box is not a number.`; the row is refused and the snackbar names it, as
       the existing `minutes_format` code does.
     - `Total Reps` (4.0, up to 9999): `workout_log_exercises.reps` holds the
       cumulative total, written from `reps_completed` and clamped to 0..10000
       (`sync_workout.dart:~437-451`); migration 084 widened
       `wle_reps_realistic` to `<= 10000` (060's 0..60 is superseded), 085 did
       the same for `wls_reps_realistic`. No new bound.
   - Commit `fix(train): editing a workout log never saves a typo as nothing`.
6. **The create-custom-exercise sheet saves any number.**
   - Sets `int.tryParse(...) ?? 3` (`create_custom_exercise_sheet.dart:340`,
     :379); duration `?? 30` (:345, :384); reps any text (:342, :381). The
     writer (`workout_repository.dart:~1456-1462`, `createCustomExercise`) has
     no bound; readers cast plainly (`exercise_selector.dart:954`, `:1071`,
     `session_estimate.dart:114`), so a stored 0 means 0 sets.
   - Coach and app use one rule (rule 25): the coach tool already bounds
     these (`supabase/functions/_shared/tools/workout/createCustomExercise.ts:41-48`:
     sets 1..10, reps 1..100 integer, duration 5..3600 s). The app adopts
     the same numbers as ONE record `kCustomExerciseDefaultBounds`
     (`({int setsMin, int setsMax, int repsMin, int repsMax, int durationMin,
     int durationMax})`) in `lib/features/train/repositories/workout_repository.dart`
     (the file `tool_dispatcher.dart` already imports). A Dart parity test
     (`test/contracts/custom_exercise_bounds_parity_test.dart`) reads the
     `.ts` schema with `test/helpers/ts_string_lexer.dart`, anchors on each
     field name (`defaultSets`, `defaultReps`, `defaultDurationSeconds`),
     fails loudly on no match, and compares `min(...)` / `max(...)` with the
     record. `docs/architecture/coach-one-rule.md` gains a NEW row for
     `tool:createCustomExercise` numbers, status `test:`, App rule
     `lib/features/train/repositories/workout_repository.dart kCustomExerciseDefaultBounds`,
     test the parity file (which names the symbol on a code line, T4); the
     existing `OI-604` row (names, categories, logging types) is unchanged.
   - Where the bound lives (round 2 P1-B):
     - CREATE: `WorkoutRepository.createCustomExercise` (`:~1456-1462`), the
       one create door for the sheet (`create_custom_exercise_sheet.dart:374`)
       and the coach (`tool_dispatcher.dart:654`), refuses an out-of-range
       `defaultSets` / `defaultReps` / `defaultDurationSeconds` with
       `CreateCustomExerciseException('invalid_input', <message>)`, which the
       dispatcher already handles (`:663-668`) and the sheet shows (it maps
       the code to the message, beside `duplicate_name`).
     - EDIT: bounded in the sheet only, by a pure
       `customExerciseDefaultsError(Map old, Map edited) -> String?` that
       compares each field against the stored row (reading
       `default_duration_secs ?? default_duration_seconds`, the twin keys at
       `:184`) and checks only fields whose value changed; a legacy exercise
       with 12 stored sets saves when only its name or sharing changes. The
       sheet shows the message inline and does not call the writer.
       `upsertCustomExercise` (`workout_write_service.dart:1738`) is
       unchanged (generic persistence).
     - RESTORE (`sync_community.dart:729`, `customBox.put`) is never bounded.
   - A blank sets or duration field keeps today's default (3 / 30), now
     stated in the field's hint (`3 if empty`, `30 s if empty`).
   - Reps text: a reps-only formatter (not the shared one) on a
     `TextInputType.text` keyboard (a number pad cannot type `-`): accepts
     `N`, `N-` while typing and `N-M`, digits only, at most 3 digits each,
     never stricter than the old text and always accepting a pure deletion
     (a legacy `AMRAP` or `8 to 12` prefill can be backspaced). At save, on a
     CHANGED reps field, `N` and `M` are each 1..100 and `M >= N` (`12-8`
     refused). Round-trip test: a stored `8-12` and a `100` reload and parse
     through `session_budget.dart:347` and `planTopReps` unchanged.
   - Commit `fix(train): a custom exercise keeps the coach's limits for sets,
     reps and duration`.
7. **The per-set validator reads cardio minutes as a whole number.**
   - `exercise_card.dart:978-980` uses `int.tryParse` on the cardio MIN box,
     so `12.5` reads as empty and the set is refused (only with
     `enable_log_exercise_button` OFF; `_valuesOf`, :879, already uses
     `cardioMinutesToSeconds`).
   - Fix: the same `cardioMinutesToSeconds` call. Commit `fix(train): a cardio
     set of 12.5 minutes can be marked complete` (regression test with the
     switch off).
8. **The reps message says something false** (round 1, bug 5 check).
   - `kRepsTooHighMessage` (`log_exercise_logic.dart:93`): "Typo? Cloud
     rejects values above this." The cloud accepts up to 10000 (migrations
     084/085); 1..60 is the app's own rule. 3c-2 would show it on a second
     surface.
   - The same string lives in two sources: `log_exercise_logic.dart:92-93`
     (`kRepsTooHighMessage`) and its verbatim copy on the flag-OFF path
     (`exercise_card.dart:954`); `log_exercise_logic_test.dart:119`
     source-greps the OFF path for the old literal (round 2 P2-B).
   - Fix: the OFF path uses `kRepsTooHighMessage` itself (one string), worded
     "Reps must be ≤ 60 per set. Typo?" (the bound stays). The pin at
     `log_exercise_logic_test.dart:119` is repointed to assert the OFF path
     references the constant; `rep_input_validation_test.dart` pins
     `Reps must be ≤ $_repsMax per set`, which still holds. The stale "cloud
     CHECK added in migration 060" comments (`exercise_card.dart:940-947`,
     `log_exercise_logic.dart:83-85`) say the bound is the app's own
     (migrations 084/085 allow 10000).
   - Commit `fix(train): the reps limit message no longer blames the cloud`.

Not changed (by design, recorded):
- The set row's prefill is last session's weight and reps as TEXT (faded until typed
  over), founder-approved (`active_workout_weight_prefill`, `lib/features/train/CLAUDE.md`).
- The live path keeps the last VALID value for a logged set while the box shows a new
  invalid one (`exercise_card.dart:676-684`).
- Code writes into other rows' controllers (`_onFieldChanged` / `_mirrorFrom`)
  are never judged by the formatter.

## Fields, limits and Next / Done (round 1 P1-5)

| File | Field | Limits | `last:` |
|---|---|---|---|
| `ai_coach/widgets/log_workout_sheet.dart` | SETS, REPS, KG per row | 2.0, 3.0, 4.2 (number pad for SETS and REPS; reps 3.0 because the coach's `logSet` allows 1..100, rule 25) | Next along the rows; `last: true` on the final row's KG |
| `ai_coach/widgets/workout_log_confirm_card.dart` | `draft_weight_$i`, `draft_reps_$i` | 4.2, 3.0 (as above) | Next; `last: true` on the final row's reps |
| `train/widgets/set_input_row.dart` | KG, REPS, SEC, MIN, KM | 4.2, 2.0, 5.0, 3.2, 3.2 | `last: true` on EVERY box: Done unfocuses, as today (no `textInputAction` today, so Done); Next would jump to buttons or the card behind |
| `train/screens/active_workout/finish_dialog.dart` | MIN, SEC | 3.0, 2.0 | MIN Next, SEC `last: true` |
| `train/widgets/edit_workout_log_sheet.dart` | per-set weight, reps, s, min, km; aggregate Sets, Total Reps, weights, Total Duration (s), Duration (min), Distance (km), Load (kg) | weights 4.2, per-set reps 2.0, Sets 2.0, Total Reps 4.0, seconds 5.0, minutes 3.2, km 3.2 | Next within a set row; `last: true` on each row's final box and on the last aggregate field |
| `train/widgets/create_custom_exercise_sheet.dart` | Default Sets, Default Duration (sec) | 2.0, 4.0 (bounds in bug 6) | Next; `last: true` on the final numeric field shown for the logging type |

Fit checks: `formatWeightDisplayValue` (2 decimals) and `secondsToMinutesInput`
fit 4.2 and 3.2; cardio minutes up to `kMaxSetDurationSec / 60` = 360 and km
up to 300 fit 3 digits. The edit sheet's prefills (`fmtDouble`, `:760`, `:958`,
`toString()`) become `formatWeightDisplayValue` for weight and km (no float
noise shown or saved).

A keyboard-action test per file: Next moves to the field named above; Done on
a `last:` box unfocuses.

## Tests

- Finders (round 1 P2-1, exhaustive):
  - Index finders on `find.byType(TextField)` are unchanged (one `TextField`
    per field, same order): `card_harness.dart:295`, `harness_spike_test.dart:99`,
    `log_exercise_card_test.dart:34`, `log_exercise_rows_edge_test.dart:67`,
    `exercise_media_viewer_test.dart:83-94`, `exercise_entry_handle_test.dart:77-83`,
    `exercise_header_tile_test.dart:462`, `log_exercise_finish_dialog_test.dart:39-42`.
  - `find.widgetWithText(TextField, ...)` (`compass_redesign_test.dart:238`,
    `:568`) and the fade test's `tester.widget<TextField>(fieldAt(i)).style`
    (`log_exercise_card_flip_test.dart:18`) are unchanged.
  - Keys go on the inner `TextField` through 3b's `fieldKey`, so
    `workout_log_confirm_card_saved_signal_test.dart:1337-1340`
    (`tester.widget<TextField>(find.byKey(...))`) keeps working.
  - `exercise_card_weight_display_format_test.dart` changes its import (bug 1).
  - `log_exercise_finish_dialog_test.dart:~45` (`completeEnabled`) is re-read
    against the `StatefulBuilder` dialog.
  - Int-reps fixtures reseeded (bug 1, done in 3c-0).
  - `test/features/train/edit_sheet_cardio_test.dart:116`, `:137` type
    `12.5.`, which the shared formatter now refuses, so the `minutes_format`
    path is unreachable by typing: those assertions move to the pure
    `editSheetUpdatesFor(row)` (`@visibleForTesting`) with a row holding the
    bad text, and one widget case asserts a second dot is refused.
- `selectAllOnFocus` also selects when code calls `requestFocus`: a test on
  the blocked-LOG focus path (`_focusFailingField`, `exercise_card.dart:~787-806`, `requestFocus` at `:~805`) asserts the box's
  text is selected and unchanged.
- New behavioural tests per bug, in `test/contracts/`.
- Mutations (rule 21), each applied once, asserted applied, counted:
  - the reps cast restored; `planRepsPrefill` returning 8 for unparseable text;
  - the confirm card prefill back to `toStringAsFixed(1)`; `_save` comparing
    per row instead of per field; the lone-`.` block removed;
  - the deletion rule removed from `NumberInputFormatter`;
  - `selectAllOnEveryTap` ignored;
  - the SEC limit back to 4;
  - the finish dialog clamp restored with COMPLETE always enabled;
  - the edit sheet reps rule applied to untouched boxes; applied to `timed`;
    the unparseable-text block removed;
  - the custom-exercise sets bound removed from the writer; a parity-test
    constant changed;
  - the per-set cardio check back to `int.tryParse`.

## SoT and docs (round 1 P2-2)

- Every structured cite of every diffed file is mapped through
  `git diff -U0 origin/main HEAD -- <file>` after the last commit of each
  branch (skip 1-9999 sentinels; re-cite by anchor any cite inside a hunk):
  - `finish_dialog.dart` 12-25; `create_custom_exercise_sheet.dart` 222-428;
  - `edit_workout_log_sheet.dart` 52-73, 99-198 and the cite at 992-1094,
    which is already stale (`EditLogExerciseRow.fromLog` starts at `:880`,
    `:992+` is `editSheetUpdatesFor`): re-cited from its anchor;
  - `exercise_card.dart` 685-713, 746-780, 812-843, 1031-1320 and the
    method-only cites (shift from removing `formatWeightDisplayValue` and
    `_parseRepsMidpoint`);
  - `log_exercise_logic.dart` 365-376, 521-615, 650-747, 656-732 (shift from
    `planRepsPrefill` and `repsBoundError`);
  - `workout_repository.dart` cites near `createCustomExercise`.
- `lib/features/train/CLAUDE.md`, `lib/features/ai_coach/CLAUDE.md`,
  `lib/shared/widgets/wardroom/CLAUDE.md` (deletion rule, `selectAllOnEveryTap`),
  `docs/architecture/coach-one-rule.md` (bug 6).
- Eight diagnose docs; closure ledger `docs/audit/number_field_3c.closure.yaml`
  (Gate 40) on 3c-2, listing all eight bugs with their commits.
- Plan-review record per branch.

## Device checks owed (founder)

- Active workout on Android: tap a faded box and type; tap it again (still
  selects); tap a typed box (focusing tap selects, second tap places the
  caret); a 3-hour timed set (saves; on a new device it restores as 1 hour
  until OI-391); a 2.5 kg plate step.
- The coach Log workout sheet opens on a planned day and logs; a plank row
  starts with a blank reps box.
- A confirm card draft saved untouched keeps its weights; a drafted negative
  weight can be backspaced away.
- The finish dialog with seconds above 59 (COMPLETE disabled).

## Round 1 folds (reviewer: context-blind Sonnet, 2026-12-14)

- P1-1 (deletion rule): shared change 1; `DraftSetInputFormatter` tests kept.
- P1-2 (a lone `.` still saved as 0; reps rule scope): bug 5 and bug 2's
  save-time unparseable check; `repsBoundError` extracted for certain, rep
  types and changed boxes only.
- P1-3 (invented limits): bug 6 adopts the coach tool's numbers with a parity
  test, bound in the writer, changed fields only on edit.
- P1-4 (faded-box tap regression): shared change 2, P3 unchanged.
- P1-5 (Next / Done): the `last:` column.
- P2-1 finders, P2-2 SoT, P2-3 the finish dialog rebuild and font, P2-4
  `planRepsPrefill` null and the plan weight, P2-5 OI-391, P2-6 per-field
  compare, P2-7 edit sheet prefill noise, P2-8 reps round-trip and `M >= N`:
  folded above. The reviewer's slicing advice (the crash on its own PR) is
  3c-0. The false cloud claim in `kRepsTooHighMessage` is bug 8.

## Round 2 folds (reviewer: context-blind Sonnet, 2026-12-14)

- 3c-0 CONVERGED and built (`7b3d9e`): the tolerant reads cover sets and the
  plan weight too; `planRepsPrefill` keeps the old partial-range results, so
  Train is unchanged.
- P1-A (the deletion rule could break the limits, and its "does not parse"
  claim was false): the rule now helps only a MALFORMED old text; a
  text-equal update passes through.
- P1-B (the writer cannot tell changed fields): the bound is in
  `createCustomExercise` only; edits are checked in the sheet against the
  stored row (both duration keys); upsert and restore untouched.
- P2-A tests that break (`edit_sheet_cardio_test`), P2-B bug 8's second copy
  and its pin, P2-C coach reps 3.0, P2-D the dialog widget and disposal,
  P2-E the changed baseline, error codes and copy, P2-F the per-field
  corners and Next order, P2-G the reps keyboard and formatter, one record,
  a new coach-one-rule row: folded above. Nits: paths corrected, the focus
  path cited, 3c-1 starts only after 3b merges.

## Round 3 folds (reviewer: context-blind Sonnet, 2026-12-14) — v4

These override the bullets above where they differ.

- **P1 (bug 5, edit sheet): an untouched stored value must never be
  rewritten by its prefill.** Moving the prefill to `formatWeightDisplayValue`
  (2 decimals) would turn a stored 5.123 km or 22.679 kg into 5.12 / 22.68 on
  any SAVE. Fix: every number box of `EditLogSetRow` / `EditLogExerciseRow`
  keeps its INITIAL TEXT and its STORED VALUE (set in `fromLog`); at save a
  box whose text equals its initial text writes the stored value unchanged
  (the confirm card's per-field rule, bug 2), a changed box is parsed with
  `parseNumberInput`. Test: a log with 22.679 kg and 5.123 km saved after
  editing only reps keeps 22.679 and 5.123 (mutant: always parse the text).
- **P2-1 (bug 2): the confirm card's edit sheet has no error UI.** Add an
  `_error` String? state shown as one `AppColors.warn` line above SAVE
  CHANGES, set when a changed field is non-empty and unreadable, cleared on
  the next edit. Copy `WorkoutDraftCopy.numberUnreadable` = `Check the
  numbers: one box is not a number.` (the same sentence as bug 5, one
  constant in `lib/core/copy/set_log_copy.dart`). Test: a lone `.` shows
  the line and saves nothing.
- **P2-2 (3c-1): `compass_redesign_test.dart:567-577` types `'abc'`** into a
  sheet field, which the shared formatter now refuses before any parse. The
  case is repointed to `'.'` (accepted while typing, unreadable at save), so
  it still reaches the save-time check it was written for.
- **P2-3 (3c-1): the coach sheet's reps limit 3.0 is NOT rule 25.** The
  coach's `logSet` bounds are not a shared rule today; the "rule 25" wording
  is dropped. REPS keeps 3.0 as a field width only (the sheet has no reps
  bound of its own today, and adds none). An OI is minted at build time with
  `sh scripts/mint_oi.sh "Coach logSet reps/weight bounds are not shared with
  the app (rule 25)"`, cross-referenced from OI-604, so the parity question
  is filed, not decided here.
- **P2-4 (3c-2a, bug 8): `rep_input_validation_test.dart:89` pins the
  literal** at `exercise_card.dart:~934`. Moving the OFF path onto
  `kRepsTooHighMessage` changes that line: the pin is REPOINTED to assert the
  OFF path names the constant and the constant's text holds
  `Reps must be ≤ 60 per set` (never loosened). `kRepsTooHighMessage` moves
  to `lib/core/copy/set_log_copy.dart` (nit: `set_log_copy.dart` already
  feeds `toFailureCopy`; `log_exercise_logic.dart` re-exports nothing and
  imports it, so there is no import cycle with `exercise_card.dart`).
- **P2-5 (3c-2b): `active_workout_set_logging_behavioral_test.dart:~498-510`
  pins the finish dialog's `ctx` order** (the dialog body reads the route's
  context before the controllers). The new `_FinishDurationDialog` keeps the
  `Navigator.of(ctx).pop(...)` call with the dialog's own context; the pin is
  re-read against the new class and REPOINTED (same assertion, new symbol)
  before the change, never deleted.
- **P2-6 (3c-2d): default reps 100 vs `kLogRepsMax` 60.** The coach tool
  allows `defaultReps` up to 100; the live set row refuses reps above 60 for
  a rep-counting type, so a custom exercise created with 80 default reps
  prefills a value the LOG button refuses. Decision for 3c-2d: the app
  adopts the coach's 1..100 (rule 25: one rule with the coach) and the sheet
  states the live limit in the field's helper (`Logged sets allow up to 60`)
  for a rep-counting logging type; the gap itself (should the tool bound
  `defaultReps` at 60 for rep types?) needs an Edge Function deploy and is
  minted as an OI at build time for the founder's call. No silent change to
  either number.
- **P2-7 (3c-2d): the create sheet shows `e.message` in a snackbar that
  sits behind the sheet.** The bounds are checked first by the pure
  `customExerciseDefaultsError` (now used for CREATE as well as edit, against
  an empty old map), shown inline in the sheet; the writer's
  `CreateCustomExerciseException('invalid_input')` stays as the backstop for
  the coach door and, if it ever fires from the sheet, goes to the same
  inline line (`_showError`), never a snackbar.
- **Nits, all folded:**
  - `-100.5` in a 3.1 box: deleting the `.` gives `-1005`; the deletion rule
    accepts it (old text malformed, characters of the old text only) and the
    save-time check refuses it (unreadable as a non-negative number). Stated
    in the test table.
  - `isDeletion` is re-homed as a private helper in
    `lib/core/utils/number_input.dart` (the confirm card's copy is deleted
    with `DraftSetInputFormatter`).
  - `workout_log_confirm_card_saved_signal_test.dart:~1346` expects the
    walk-down to reach `-5` as an intermediate step now (the shared formatter
    keeps the `-5.0 -> -5.` deletion); the case is updated, not removed.
  - T20 / T30 in `log_exercise_finish_dialog_test.dart` stay widget tests and
    type `'.'` instead of a letter.
  - `repsAboveCeiling(text, loggingType)` reads the existing
    `_repsCeilingTypes` set; no second list of types.
  - The OFF path's timed branch (`exercise_card.dart`, flag
    `enable_log_exercise_button` OFF) gets the same SEC bound as the set row
    (`kMaxSetDurationSec`), so both paths refuse the same values.
  - A SoT concept `train_number_field_bounds` lists the bounds' one home
    (`kMaxSetDurationSec`, `kLogRepsMax`, `kCustomExerciseDefaultBounds`) and
    their readers, with the behavioural tests as `behavioral_test_path`.
  - The `exercise_card.dart` 919-990 cites are re-cited by anchor on 3c-2a
    (bug 7 and bug 8 edit lines inside them).
  - Blank finish fields: today an empty MIN or SEC saves the timer's value;
    with v4 an empty field disables COMPLETE. This is a behaviour change,
    stated in the 3c-2b diagnose doc and the device checks.

## Round 4 folds (reviewer: context-blind Sonnet, 2026-12-14) — v5

No P0 / P1. Every P2 folded; these win over every earlier bullet.

- **P2-1 (3c-1) walk-down test.** With the prefill on `formatWeightDisplayValue`,
  a drafted `-5.0` kg shows `-5`. `workout_log_confirm_card_saved_signal_test.dart`
  `:~1342` changes its seed expectation to `'-5'` and walks `['-', '']`. The
  `-5.0 -> -5. -> -5 -> - -> ''` walk moves to a pure `NumberInputFormatter`
  case in `test/core/number_input_test.dart`.
- **P2-2 (3c-1) copy.** `WorkoutDraftCopy` does not exist. The message is a
  top-level `const String kNumberUnreadableMessage = 'Check the numbers: one box
  is not a number.';` in `lib/core/copy/set_log_copy.dart`, used by the confirm
  card's `_error` line (3c-1) and by `toFailureCopy` / `partialSaveCopy` for
  `number_unreadable` (3c-2c).
- **P2-3 (3c-1) deletion rule limits.** The deletion branch accepts a pure
  deletion from a malformed old text only when the RESULT is still malformed or
  passes the normal rule (`numberInputAccepts(result, ...)` with the same
  limits). So `1.234.5 -> 1234.5` in a 3.1 box is refused, while `-5.0 -> -5.`
  (malformed) and `1.2.3 -> 1.2` (valid, within limits) are accepted. The
  claim "limits always hold for a shape-valid value" is now true for every
  result. Test cases: both of those, plus `-100.5 -> -1005` accepted (still
  malformed) and refused at save (`parseNumberInput` null).
- **P2-4 (3c-2a) compile break.** `test/features/train/log_exercise/log_exercise_logic_test.dart:37`
  uses `kRepsTooHighMessage`; the test adds the import
  `package:icanbefitter/core/copy/set_log_copy.dart` in the same commit, beside
  the `:119` repoint.
- **P2-5 (3c-2a) the OFF path mirrors all three bounds.** The flag-OFF
  validator (`exercise_card.dart` `_validateSetInputs`, by anchor) gets the
  live validator's own checks, not copies: timed SEC above `kMaxSetDurationSec`,
  cardio MIN above `kMaxSetDurationSec / 60` and KM failing `kmTooFar`
  (`log_exercise_logic.dart`, by anchor). Tests with the flag OFF and ON for
  each.
- **P2-6 (3c-2a) cites and flag states.** Every `exercise_card.dart` cite is
  re-taken by anchor on the 3c-2a base (3c-0 moved code): `_valuesOf`,
  `_focusFailingField`, the OFF cardio check. Bug 7's regression test runs
  with the flag OFF (the bug) and ON (already right, must stay right).
- **P2-7 (3c-2b) U-D5.** The minutes box stays 56 dp. If three digits at font
  size 22 do not fit (measured with the real DM Sans advance widths), the
  box's horizontal `contentPadding` is lowered instead of widening it, so
  `log_exercise_finish_dialog_test.dart:205-223` (U-D5, 5 px slack at 380 dp)
  stays green. U-D5 is named as a must-stay-green test.
- **P2-8 (3c-2b) cites.** T20 and T30 are in `test/features/train/edit_sheet_cardio_test.dart`
  (3c-2c), not in the finish dialog test. The pin at
  `active_workout_set_logging_behavioral_test.dart:498-510` is an ORDER pin:
  `onComplete?.call();` then `Navigator.of(ctx).pop();` then
  `.completeWorkout();`, found by `indexOf`. The new `_FinishDurationDialog`
  keeps those literal statements (with `final ctx = context;` in its handler),
  so the pin stays green unchanged. `finish_dialog.dart` is `part of
  'screen.dart'`: the `WardNumberInput` import goes in `screen.dart`, and
  analyze runs on the whole project (§4.9 part-file row). "StatefulBuilder"
  in the Tests section reads "StatefulWidget".
- **P2-9 (3c-2c) precedence.** A cardio minutes box keeps `minutes_format`
  (`cardio_duration_distance_writer_to_reader_test.dart:866` stays green);
  every other unreadable changed box gives `number_unreadable`. Checked in
  that order.
- **P2-10 (3c-2c) T20 / T30 stay widget tests.** They type `'.'` instead of
  `'12.5.'` (accepted while typing, `minutes_format` at save), keeping their
  sheet-open, copy, partial-failure, named-row, invalidation and `_prBuilds`
  assertions. The "unreachable by typing" claim is withdrawn.
- **P2-11 (3c-2c) the stored value.** "Stored value" = the value the box's text
  was derived from, as `fromLog` / `fromSetDetail` compute it: weight, reps and
  km as shown only when above 0 (`weight > 0 ? weight : 0`, etc.), cardio
  duration as the integer seconds (never re-read from the lossy
  `secondsToMinutesInput` text), and for the aggregate row the separately
  computed `sets`, `reps`, `weight`, `duration`, `distance`. An unchanged box
  writes that value, so a stored negative weight still drops from the set map
  as today. Tests: 22.679 kg and 5.123 km kept on a reps-only edit; a 755 s
  cardio set kept on a km-only edit; an aggregate row kept on a sets-only
  edit.
- **P2-12 (3c-2c) hand-fold count.** `test/contracts/exercise_volume_hand_fold_ban_test.dart:26`
  allows exactly 4 `weight * reps` products in `edit_workout_log_sheet.dart`.
  The rewrite keeps the variable names `weight` and `reps` in those four
  lines, so the count holds; the test is named as must-stay-green. The SoT
  section's `repsBoundError` reads `repsAboveCeiling`.
- **P2-13 (3c-2d) reps text at the writer.** One pure
  `customRepsTextError(String? text) -> String?` in
  `lib/features/train/repositories/workout_repository.dart` beside
  `kCustomExerciseDefaultBounds`: null or empty is fine (the default), `N` or
  `N-M` with each 1..100 and `M >= N` is fine, anything else is an error. The
  writer (create only) and the sheet (create, and edit on a CHANGED reps field
  only) both call it. So `custom_exercises_mutations_behavioral_test.dart:363`
  (`'8-12'`) stays green, and a legacy `AMRAP` survives an edit that does not
  touch reps. The coach door sends a number (stringified by
  `tool_dispatcher.dart:660`), which passes.
- **P2-14 hygiene.** The closure ledger `docs/audit/number_field_3c.closure.yaml`
  lands with 3c-2d (the last piece, the only one that can cite every commit).
  The Tier line reads: M for 3c-1, 3c-2a, 3c-2b and 3c-2c; 3c-2d M with its
  coach-one-rule row reviewed. Bug 8's constant lives in `set_log_copy.dart`
  (Round 3 P2-4), not `log_exercise_logic.dart:93`.
- **Nits.** The coach sheet's rows are in a lazy `ListView.separated`; Next
  from the last BUILT row may not reach an unbuilt one, so `WardNumberInput`'s
  default `scrollPadding` is kept and a device check is added (a long plan,
  Next through every row). The set row's reps cap goes from 4 characters to
  2.0 digits (the table already says so; bug 3's text now says it too). The
  Total Duration box at 5.0 refuses NEW input above 99999 s and still lets an
  existing larger total be edited ("never stricter than the old value").

## Round 5 folds (reviewer: context-blind Sonnet, 2026-12-14) — v6

3c-2b and 3c-2d CONVERGED at round 5. These win over every earlier section.

- **P2-A (3c-1) the deletion branch, exactly.** In
  `NumberInputFormatter.formatEditUpdate`, after the text-equal pass-through:
  when the OLD text fails the shape check and the new text is a pure deletion
  of it (`_isDeletion`, re-homed private helper), return `newValue` if
  `!_shape.hasMatch(newText) || numberInputAccepts(newText, oldText: oldText,
  maxIntDigits: ..., maxDecimals: ...)`, else `oldValue`. The floor is the old
  text's own digit counts, as today (`intLimit` / `decLimit`), so the claim is:
  **a result is never beyond the old text's own digit counts, nor beyond the
  field's limits where the old text was within them.** The existing case
  `_edit('1.2.3','1.23') == '1.23'` stays green unchanged. New cases:
  `1.234.5 -> 1234.5` refused in a 3.1 box (4 integer digits, old floor 1);
  `1.234.5 -> 1.2345` accepted (within the old text's 4 decimals after its
  first dot, stated); the walk-down, `-100.5 -> -1005`, and empty always
  accepted. No stranding: any deletion either stays malformed or lowers the
  counts.
- **P2-B (3c-2a) one home for the OFF path's bounds.** `kmTooFar` and the
  timed / cardio duration bounds are closures inside `validateSetInputs`
  (`log_exercise_logic.dart:~149`, `:~164`, `:~172`). 3c-2a extracts three
  top-level pure functions there, `timedSecondsTooLong(String text)`,
  `cardioMinutesTooLong(String text)` (`cardioMinutesToSeconds(t) >
  kMaxSetDurationSec`) and `kmTooFar(String text)`, which `validateSetInputs`
  and the flag-OFF `_validateSetInputs` both call (no copies). The OFF path's
  reps check keeps `_repsMax` for its comparison (so it is not an unused field
  and analyze stays clean) and `_repsMin`, and the pins at
  `log_exercise_logic_test.dart:100-122` (the four `kEnter...` literals,
  `static const int _repsMin = 1;`, `_repsMax = 60;`) and
  `rep_input_validation_test.dart:62-110` (3+ `_validateRepsBound(` calls in
  the window) stay green; only the reps MESSAGE literal is repointed (bug 8).
- **P2-C (3c-2a / 3c-2c) `kRepsTooHighMessage` stays where it is.** Its text
  interpolates `kLogRepsMax` (`log_exercise_logic.dart:85`), and
  `set_log_copy.dart` (core) cannot import a features file. Round 3 P2-4's move
  is WITHDRAWN: the constant stays in `log_exercise_logic.dart`, so
  `log_exercise_logic_test.dart:37` needs no new import (Round 4 P2-4 is void).
  The OFF path in `exercise_card.dart` (which already imports that file) uses
  it. For the edit sheet (3c-2c), `toFailureCopy` / `partialSaveCopy` take the
  reps message as a parameter (`repsTooHighMessage`), passed by
  `edit_workout_log_sheet.dart` (which imports `log_exercise_logic.dart`); the
  copy file holds no second "60". `kNumberUnreadableMessage` has no number and
  stays in `set_log_copy.dart`. The pin `rep_input_validation_test.dart:89`
  is repointed (Round 3 wins over Round 2's "still holds").
- **P2-D (3c-2c) the cardio-seconds test is withdrawn.** `secondsToMinutesInput`
  is exact to the second (2 decimals, rounding back), so a 755 s set cannot
  tell the mutant from the fix. The discriminating cases stay: 22.679 kg and
  5.123 km kept on a reps-only edit, and an aggregate row with a weight of
  62.125 kept on a sets-only edit. The stored-duration rule is kept as a
  harmless guard, stated as such.
- **Nits.** `screen.dart` already imports `wardroom/wardroom.dart`, which
  exports `ward_number_input.dart`: no new import for the finish dialog. The
  create sheet substitutes `'10'` for blank reps (`create_custom_exercise_sheet.dart:~345`):
  `customRepsTextError` is called on the text as the user left it (blank is
  fine), never on the substituted default. The finish dialog: an elapsed time
  above 999 minutes now saves as typed (no clamp), stated in the 3c-2b
  diagnose doc.

## Round 6 folds (reviewer: context-blind Sonnet, 2026-12-14) — v7, mechanical only

- **3c-1, claim wording (P2-A).** Read: *a SHAPE-VALID result never exceeds
  the old text's own digit counts nor, where the old text was within them,
  the field's limits; a still-malformed result (`-100.5 -> -1005`) is always
  accepted and refused at save (`parseNumberInput` null).* The rule itself
  is unchanged.
- **3c-2a, the `:116-120` pin.** `log_exercise_logic_test.dart:116-120`
  (the OFF window's reps literal) is repointed in the bug 8 commit to assert
  that the OFF window names `kRepsTooHighMessage`. The `_repsMin` / `_repsMax`
  asserts at `:121-122` and the four `kEnter...` literals stay verbatim in the
  OFF window, including in the new timed and cardio branches.
- **3c-2a, the OFF path's messages.** The three extracted helpers return
  bool; the OFF path shows `kSetSecondsMaxMessage`, `kSetMinutesMaxMessage`,
  `kSetKmMaxMessage` from `lib/core/copy/set_log_copy.dart`. `exercise_card.dart`
  is `part of 'screen.dart'`, so the import of `set_log_copy.dart` is added to
  `screen.dart`.
- **3c-2c nit.** `toFailureCopy` / `partialSaveCopy` take an OPTIONAL named
  `String? repsTooHighMessage` (null falls back to the generic line), so the
  test callers (`cardio_duration_distance_writer_to_reader_test.dart:809-820`,
  `edit_sheet_cardio_test.dart:142`) compile unchanged. The new code is
  `kRepsAboveMaxCode = 'reps_above_max'` (none exists today). The 62.125
  aggregate test's comment says it discriminates only because the prefill moves
  to `formatWeightDisplayValue` in the same PR.
