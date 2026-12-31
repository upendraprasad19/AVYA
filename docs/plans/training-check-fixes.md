# Three small things from the training checks (O16, O17, O18)

Founder, 2026-12-31, checks 16 to 24 on the web app: "Ok with discipline". Tier M. No server, no database, one web build. Execution: inline, this worktree. Another session (VPS) waits for this merge before it touches `edit_profile_screen.dart`.

## 1. O16: a search in the swap sheet hides matches of other categories

**Today.** `narrowPickerRows` (founder 2026-12-10): query AND chip narrow; `PickerChipHint` counts the rest in one small grey line. In the swap sheet the APP preselects the chip (category of the outgoing exercise, `exercise_swap_sheet.dart` initState). The founder swapped a Push Up, searched "Farmers Carry", saw nothing and did not notice the line.

**New rule (replaces the 2026-12-10 one while a search is typed; without a search nothing changes).** The chip decides the ORDER of a search, not what is found: its matches first, then all others under the heading `IN OTHER CATEGORIES`.

- `narrowPickerRows` returns `({shown, others})`: `others` = rows that match the query but not the chip, in list order; empty without a search and under All.
- Swap sheet: chip matches, own exercises (they ignore the chip, as today), MORE FROM THE LIBRARY (chip matches outside the equipment), then the heading and `matching.others` followed by `other.others`. The heading `RESULTS · PUSH` is drawn only over rows (today it can stand over nothing, also when only own exercises or only rows outside the equipment match); without a search `LIBRARY · PUSH` stays as it is. "No matching exercises found" only when all five lists are empty.
- Add sheet: the same heading and rows at the end of its one list; without a chip match the heading is the first row. The row is built by one method for both parts: a tap adds it, a taken one stays dead with its tag. "No exercises found" only when both parts are empty.
- No name twice: `PickerRows.arrange` gives one row a name; pinned over all parts.
- `PickerChipHint` is replaced by `PickerOthersHeading` (one widget, both sheets) in the same file, renamed `picker_others_heading.dart` (with the `paths:` entry of `swaps-and-pickers.md`, or the rules stop loading for it; the imports in `screen.dart` and the swap sheet; two tests); no tap, the chip does not move, a header for a screen reader.

## 2. O17: "Injuries: 1 → 1 listed"

**Today.** `edit_profile_screen.dart` `_save` counts lists that hold the word `none`. Two sisters count as well: "Equipment customized: 0 → 2 excluded", "Equipment owned: 0 → 1 item(s)".

**New.** One pure function `listChangeLine(title, before, after, label)`: names, not counts: `Injuries: none → Knee`, `Injuries: Knee, Hip → Knee`, `Equipment you don't have: none → Bench`, `Extra equipment you have: none → Kettlebell` (the form's own words, :1697 and :1769). `none` stands for an empty list and for `['none']`. Labels: `InjuryVocab.chipLabel`, `EquipmentVocab.chipLabel`. The names stand in one order on both sides (sorted by label), so the same choice reads the same. It returns null when both sides hold the same names, and the caller adds no line then.

The dialog gets `scrollable: true`: the names of a long list outgrow a small phone.

**With it:** `computePlanChanged` compares these three lists in order, so an injury taken off and put back (`[knee, hip]` to `[hip, knee]`) asks to rebuild the plan for nothing. It compares them as sets now (one helper for the prompt, its lines and the lock: `sameChoices`, `none` stripped, so `[]` equals `['none']`), as the unsaved-changes check does (`_anyOrder`). `edit_profile_plan_changed_test.dart` pins the opposite ("order matters", "should still trigger") and gives no reason beyond the code of that day; the plan reads these lists as sets (`InjuryVocab.normalize`, exclusion and capability sets), so an order alone changes no plan. That test is turned round, and so is `edit_profile_coach_extraction_lock_test.dart:56`, which followed it: an order alone is no edit, so it locks nothing. `computeCoachExtractionFieldsToLock` the same for injuries.

## 3. O18: no LAST line on a body-weight exercise

**Today.** `ExerciseLastTryLines` draws LAST only when `topWeight > 0`. Hanging Leg Raise, Push Up, Plank: nothing, though the logs are there.

**New.** Without a load, LAST names the best set of the last session: `LAST: 15 REPS`, for a hold `LAST: 45 SEC` (under two minutes in seconds, from there `formatExactDuration` in capitals: `10 MIN`).

- `LastPerformanceData` gets `bestReps` and `bestSeconds`, worked out in `_getLastPerformance` from the SAME row as today: the most reps, else the longest time, over its sets (reps: `reps` or `reps_completed`; time: `duration_seconds` or `duration_sec`), only for the logging types `bodyweight_reps`, `reps_only`, `weighted_bodyweight`, `weight_reps` (reps) and `timed` (seconds). `cardio` and `distance` keep no line: one number does not say what was done.
- 0 is null (a live hold stores `reps: 0`). A row without a `sets` list gives nothing: its `reps_completed` is a sum. Null as well for an assisted lift (`isAssistedLift`, decided there because the data carries no name).
- Both new values come from `bestReps` / `bestSeconds` alone, never from `lastReps` or `topReps` (`learned_try_line_test.dart:109` pins that shape: no line).
- A set of warm-up reps carries no mark in the log and can be the best one. Accepted: it was done.
- A body-weight row with a load (dips with 5 kg) keeps the load line.
- The type is the one the ROW was logged under, so an exercise whose type changed later keeps what was done that day; a row without a type has no line.
- Of the two spellings of a field the larger counts, so a stored 0 hides nothing.
- The words come from one function `lastLineText(LastPerformanceData)`: a load above 0 as today, word for word; else reps; else seconds; else null.
- `hasData` is true for a hold too, or the widget returns before the line.
- No TRY, no prefill and no PR changes: `lastReps`, `lastWeight`, `topReps`, `learnedTry` are untouched. `hasData` has one reader, the widget; the prefill and the arrow read `lastWeight` and `lastReps`.
- `ExpandableDayCard` has its own LAST words but is built nowhere (`sot_registry.yaml`): untouched.

## 4. Tests

- `picker_narrowing_test.dart` (rule), `picker_chip_narrows_search_test.dart` renamed in its words (swap sheet, real widget: order, heading, no hint, nothing under an empty heading), `exercise_name_unique_screen_test.dart` (add sheet, real screen: found and picked under another chip).
- `edit_profile_plan_changed_test.dart`: the line and the set comparison.
- New `last_line_text_test.dart` (pure words, widget) and a behavioural test over the real box for `_getLastPerformance` (`last_performance_refresh_behavioral_test.dart`).
- Large text (scale 2.0) and narrow: LAST at 126 dp, the heading at 320 dp in both sheets. 119 s is `119 SEC`, 120 s `2 MIN`, 150 s `2 MIN 30 S`. A restored set (`duration_seconds`, no reps key) and a live one (`duration_sec`, `reps: 0`). Assisted Pull Up at 0 kg: no line. Unchanged and named: `learned_try_line_test.dart:109`, `learned_try_behavioral_test.dart` ('No Load', 'Dip').
- Each guard broken once.

## 5. Docs

Rule rows in `swaps-and-pickers.md` and `prs-and-suggestions.md`, `edit-profile.md`, sot registry row of the LAST line, naming (`others`, `bestReps`), three diagnose-docs.

## 6. Reviews

**Round 1** (context-blind, a4f710ddf): needs-changes; one P1 (the lock test), eight P2, four P3. All folded; kept as they are: warm-up reps (said above), and the heading without a chip match (`IN OTHER CATEGORIES` says it).

**Round 2** (context-blind, 20780629b): needs-changes; one P1 (the dialog does not scroll, against what round 1 noted here), three P3 (the heading for a screen reader; a stored 0 beside the other spelling, and a changed type; the one `hasData` reader). All folded into sections 1 to 3; each has a test.

## 7. Breaks

25 deliberate breaks on GitHub (`remote_mutants`, run 52918899644, at 3c474c44e): 24 caught. `dialog does not scroll` survived: the test looked at the buttons only. It now asks that the last line can be scrolled above the buttons; with the break its lower edge stands at 2146 where at most 350 is allowed (red), with the fix green.
