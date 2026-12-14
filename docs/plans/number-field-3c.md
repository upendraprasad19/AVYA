# One number field, no backspacing — unit 3c: coach and train fields (founder 2026-12-14)

Status: plan v2, for review round 2 (round 1: HARDEN, 5 P1 + 8 P2, all folded;
see "Round 1 folds" at the end).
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

Three PRs, each its own branch from `main`, each through CI and a B-pass.
- **3c-0, the crash** (branch `number-field-3c`): bug 1 only (one reader, one
  pure prefill function, the fixtures). No shared-code change, so it ships at
  once and the coach sheet stops crashing while 3c-1 is reviewed.
- **3c-1, coach fields** (branch `number-field-3c-1`, after 3b merges):
  `log_workout_sheet.dart` fields, `workout_log_confirm_card.dart` (bug 2) and
  the shared deletion rule (below).
- **3c-2, train** (branch `number-field-3c-2`, after 3c-1 merges):
  `set_input_row.dart`, `finish_dialog.dart`, `edit_workout_log_sheet.dart`,
  `create_custom_exercise_sheet.dart`, the shared faded-box tap option (below),
  bugs 3-8.
Tier: M for 3c-0 and 3c-1 (ai_coach and shared widget code). 3c-2 adds a
coach-one-rule parity test and a `docs/architecture/coach-one-rule.md` row
(bug 6), so it is M with that doc row reviewed; no Edge Function changes, no
schema, `plan_generator.dart` untouched.

## Shared field changes (round 1 P1-1, P1-4)

1. **3c-1: a pure deletion is always accepted** by `NumberInputFormatter`.
   "Pure deletion": the new text is the old text with one contiguous range
   removed and nothing inserted. Why: the coach can draft a negative weight or
   reps (`_ExerciseRow._badSet`, `workout_log_confirm_card.dart:~503`);
   `DraftSetInputFormatter` let backspace walk `-5.0` down to empty
   (`workout_log_confirm_card_saved_signal_test.dart:~1330-1345`), while the
   shared formatter refuses `-5.0 -> -5.` and `-5 -> -` (reviewer ran it). A
   deletion can leave a text that does not parse (`-5.`, or `125` from `12.5`
   in a 2.1 field); every save path parses with `parseNumberInput` and treats a
   non-empty unparseable text as invalid (bug 5 rule), so nothing bad is saved.
   `test/core/number_input_test.dart` is re-run; any 3a case that expected a
   deletion to be refused is rewritten and listed in the diagnose doc. The
   "seeded negative walks down" test is kept as a `NumberInputFormatter` case
   and a widget case. The composing case (`:1317-1324`) is rewritten to the
   shared rule's result.
2. **3c-2: `selectAllOnEveryTap`** (bool, default false) on `WardNumberInput`:
   when true, every tap selects the whole text, not only the focusing tap.
   The set row passes `selectAllOnEveryTap: faded`: a faded box holds the
   app's own prefill, and today every tap on it selects all
   (`set_input_row.dart:~249`; test P3, `log_exercise_card_flip_test.dart:~134-153`,
   stays green unchanged). A typed (non-faded) box follows the shared rule.
   `test/shared/ward_number_input_test.dart` gains the option's test.

## Bugs found by the inventory (each verified in code, 2026-12-14)

### 3c-0

1. **The coach's Log workout sheet throws on every planned day.**
   - Reproduced 2026-12-14: `type 'String' is not a subtype of type 'num?'`.
   - Writer: `PlannedExercise.toMap` (`lib/shared/repositories/plan_engine/models.dart:227`)
     stores `'reps': reps` with `final String reps` (:125). Every other writer of
     `schedule_` exercises also writes a String (`swap_service.dart:833`,
     `template_service.dart:363`, `sync_workout.dart:2266`, `:2871`,
     `workout_repository.dart:1565`). Reader: `log_workout_sheet.dart:136`,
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
     with the inline message the sheet already uses for a bad set. The card's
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
     a `StatefulBuilder` listening to both controllers, so COMPLETE is disabled
     while either field is empty or unparseable or the seconds exceed 59, and
     the `MIN : SEC` line turns `AppColors.warn`. No clamp remains. The
     controllers are disposed when the dialog closes (today they leak). The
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
     - Per-set reps: the live path's 1..60 rule, extracted from the nested
       closure in `validateSetInputs` (`log_exercise_logic.dart:116`) into a
       top-level pure `repsBoundError(String text, String loggingType)`
       (null = fine), used by both. It applies only to rep-counting types
       (`weight_reps`, `bodyweight_reps`, `weighted_bodyweight`, as
       `_repsCeilingTypes`) and only to a reps box the user CHANGED: legacy
       rows can hold reps above 60 or blank (migration 060 names 110-150 rows),
       and opening the sheet to fix a weight must not be blocked by an
       untouched field.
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
     these (`_shared/tools/workout/createCustomExercise.ts:41-48`: sets 1..10,
     reps 1..100 integer, duration 5..3600 s). The app adopts the same numbers
     as Dart constants (`kCustomExerciseSetsMin/Max`, `...RepsMin/Max`,
     `...DurationSecMin/Max` in `lib/shared/repositories/workout_repository.dart`
     beside the writer), pinned by a Dart parity test that reads the `.ts`
     schema's `min(...)`/`max(...)` for those three fields. The
     `tool:createCustomExercise` row in `docs/architecture/coach-one-rule.md`
     gains these numbers under `test:` (its OI-604 entry for names,
     categories and logging types is unchanged).
   - The bound lives in the WRITER (`createCustomExercise` /
     `upsertCustomExercise` refuse out-of-range values with an error the
     sheet shows), and the sheet checks it at save too. On the edit path the
     bound applies only to a field the user changed, so an existing custom
     exercise with 12 stored sets still saves. A blank sets or duration field
     keeps today's default (3 / 30), now stated in the field's hint.
   - Reps text: a reps-only formatter (not the shared one) that accepts `N`,
     `N-` while typing, and `N-M`, digits only, at most 3 digits each; at save
     `N` and `M` are each 1..100 and `M >= N` (`12-8` is refused). Round-trip
     test: a stored `8-12` and a `100` reload and parse through
     `session_budget.dart:347`'s `split('-')` and `planTopReps` unchanged.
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
   - Fix: "Reps must be ≤ 60 per set. Typo?" (the bound stays). The pins in
     `test/contracts/rep_input_validation_test.dart` (`:43-44`, `:65-66`,
     `:77`, `:89`) are read first; any that pins the old string is updated
     in the same commit, never loosened.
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
| `ai_coach/widgets/log_workout_sheet.dart` | SETS, REPS, KG per row | 2.0, 2.0, 4.2 (number pad for SETS and REPS) | Next along the rows; `last: true` on the final row's KG |
| `ai_coach/widgets/workout_log_confirm_card.dart` | `draft_weight_$i`, `draft_reps_$i` | 4.2, 2.0 | Next; `last: true` on the final row's reps |
| `train/widgets/set_input_row.dart` | KG, REPS, SEC, MIN, KM | 4.2, 2.0, 5.0, 3.2, 3.2 | `last: true` on EVERY box: Done unfocuses, as today (no `textInputAction` today, so Done); Next would jump to buttons or the card behind |
| `train/screens/active_workout/finish_dialog.dart` | MIN, SEC | 3.0, 2.0 | MIN Next, SEC `last: true` |
| `train/widgets/edit_workout_log_sheet.dart` | per-set weight, reps, s, min, km; aggregate Sets, Total Reps, weights, Total Duration (s), Duration (min), Distance (km), Load (kg) | weights 4.2, per-set reps 2.0, Sets 2.0, Total Reps 4.0, seconds 5.0, minutes 3.2, km 3.2 | Next within a set row; `last: true` on each row's final box and on the last aggregate field |
| `train/widgets/create_custom_exercise_sheet.dart` | Default Sets, Default Duration (sec) | 2.0, 4.0 (max 3600) | Next; `last: true` on the final numeric field shown for the logging type |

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
  - Int-reps fixtures reseeded through `PlannedExercise.toMap` (bug 1).
- `selectAllOnFocus` also selects when code calls `requestFocus`: a test on
  the blocked-LOG focus path (`exercise_card.dart:566-590`) asserts the box's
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
