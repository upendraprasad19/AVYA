---
reviewed_at: 2026-12-26T15:28:06+05:30
staged_against: 95a7923d604329b4e17cb356b23a637453abc1bc
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal
---

# Code Review: carry-in-metres (a228c6f19..95a7923d6)

Result in one line: no P0, no P1. No way found by which a box is filled in one unit and read in the other, in any of the three forms; stored stays km; 0 of 6 findings change a stored value. One P2 (a guard no test holds), five P3.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/train/widgets/edit_workout_log_sheet.dart:1164 (`distanceBox`: `return asksMetres(row.loggingType) ? v / 1000 : v;`)
- **claim:** The one line that keeps a CHANGED run's km box in km (harm (a): a stored distance wrong by 1000, of rows that were right before) is held by no test. Every test of the diff and of the old file that edits a distance box in the edit sheet edits a carry; the run tests only read the prefill (`'5'`, `'5.12'`) or blank the box.
- **verification:** Break in my own tree: that line to `return v / 1000;`. `test/contracts/edit_log_number_boxes_behavioral_test.dart` 29 passed, `test/features/train/edit_sheet_cardio_test.dart` 8 passed. `grep -rn distanceCtrl test` shows no assignment of a number to a cardio distance box (only '' at cardio_duration_distance_writer_to_reader_test.dart:901 and :938; that file was not in my list to run, read only). The same family of breaks on the other two forms is held where I ran it: `distanceBoxKm('distance', ...)` hard-coded in the coach sheet's `_km` (red), the flag-OFF cardio bound of Train's card read as metres (red).
- **suggested-fix:** Add to edit_log_number_boxes_behavioral_test.dart: a `cardio` row per set (stored 5.0) and an old cardio row without sets, the distance box set to '5.5', expect `distance_km` 5.5 in both; a `distance` row beside it with '50' expecting 0.05.
- **status:** fixed: `edit_sheet_cardio_test.dart` edits a run's km with its sets and without; the break is caught.

## Finding 2 — P3 — writer_reader_drift
- **file:line:** lib/features/train/services/log_exercise_logic.dart:240 (`_plannedKm`) and :249 (`plannedRepsText`)
- **claim:** The km match has no boundary on its left, so a plan text with a number of 4 digits or with a comma is cut and said wrong by a factor of 100 to 1000 under a metres box: '1000 km' becomes '10 m', '1,5 km' becomes '1,5000 m', '1,000 km' becomes '1,0 m', '2 to 3 km' becomes '2 to 3000 m' (the first number keeps its km). The library has none of these; the coach's template text (free text from the model) and an own exercise's default reps can.
- **verification:** probe test in my tree (deleted again), output: `[1000 km] distance -> [10 m]`, `[1,5 km] distance -> [1,5000 m]`, `[1,000 km] distance -> [1,0 m]`, `[2 to 3 km] distance -> [2 to 3000 m]`. A text the new code does not understand is better given back as it was.
- **suggested-fix:** match with a leading group `(^|[^\d.,])` and keep it in the replacement, or skip the conversion when the char before the match is a digit, dot or comma. NOT a lookbehind: lib/ must not use one (Safari before iOS 16.4, OI-731). Leave 'to' ranges as they were. Pin the four texts above in log_exercise_logic_test.dart.
- **status:** fixed: a number starts at a boundary (a leading group, no lookbehind); "1000 km", "1,5 km", "1,000 km" stay whole, "2 to 3 km" is one range.

## Finding 3 — P3 — guard_without_its_mirror
- **file:line:** lib/features/train/services/log_exercise_logic.dart:241 (`(?!\s*(?:/|per\b))`)
- **claim:** The guard for a speed refuses every `/` and every `per`, so '2 km per side', '1 km/side' and '2 km per set' are given back in km, under a box that asks metres: the fault the change removes, left for this wording. Its mirror (too wide a guard) is not pinned: the four pinned texts are all speeds.
- **verification:** probe: `[2 km per side] distance -> [2 km per side]`, `[2 km/side] distance -> [2 km/side]`. The library's own 'each side' carry ('30 meters each side') shows the wording exists.
- **suggested-fix:** refuse only a speed: `/\s*(?:h|hr|hour)\b` and `per\s+(?:h|hr|hour)\b` after the unit; test '1 km per side' becomes '1000 m per side', and the four speeds stay.
- **status:** fixed: only per hour or per minute is a speed; "2 km per side" is said in metres.

## Finding 4 — P3 — writer_reader_drift
- **file:line:** lib/features/ai_coach/widgets/diff_preview/custom_template_diff.dart:53 and :251; lib/features/ai_coach/widgets/diff_preview/regenerate_plan_diff.dart:246, switch_goal_diff.dart:305, hotel_workout_diff.dart:148
- **claim:** Plan §3.5 and the record (round 2, P3-6) say a bare number of a carry gets its unit "on the coach's template card", and a km plan is said in metres "on every screen that shows the plan". (1) The template card resolves a row's type only when it has seconds or the text 'km' (line 53), so a carry with `reps: '12'` has type null and shows '3 × 12', where Train says '12 m'. The test adds only '2 km'. (2) The three other coach previews that list plan rows print the raw `ex.reps` ('2 km' for the walk), then Train says '2000 m'. Harm (c), small: the same plan row said two ways.
- **verification:** read of _typesOf (line 46-60), _buildExerciseRow (line 235-252), `regenerate_plan_planner.dart:354-356` (reps raw); the test coach_swap_card_target_name_test.dart:244 has `ex('Sled Drag', reps: '2 km')` only.
- **suggested-fix:** resolve the type for a row whose reps has no letter too (the lookup is cached per row), or write the limit into the plan ("the template card and Train's screens", not "every screen") and file the three previews.
- **status:** fixed: the template card asks the type of a bare number too, and the three plan cards take their text from the two planners, which use the rule; the plan names the places.

## Finding 5 — P3 — guard_without_its_mirror
- **file:line:** lib/features/train/widgets/expandable_day_card.dart:270; lib/features/ai_coach/widgets/diff_preview/custom_template_diff.dart:251
- **claim:** Two changed lines that no test holds. (1) expandable_day_card.dart:270 `plannedRepsText(exercise.loggingType, ...)`: `grep -rn ExpandableDayCard lib` finds no user of the widget outside its own file, no test renders it with a distance row; reverting the line stays green. (2) custom_template_diff.dart:251 `planned.type == 'distance' ? plannedRepsText(...) : planned.reps`: calling `plannedRepsText` for every type would put ' min' / ' sec' on a bare number of a run or a hold that has no seconds; the test rows all take the `isTime` branch or are rep types, so it stays green.
- **verification:** by reading and by grep; break (2) not run (the test file coach_swap_card_target_name_test.dart was not in my list).
- **suggested-fix:** either drop the dead widget's line or render it once in a test; add a template row 'cardio' with reps '10' and no seconds, expecting '3 × 10'.
- **status:** fixed for the template card (all types go through the rule now, tested). `ExpandableDayCard` is built nowhere in lib/ (rule file `prs-and-suggestions.md`); its line follows the rule and has no test.

## Finding 6 — P3 — blast_radius_mismatch
- **file:line:** docs/plans/carry-in-metres.md:§3 item 4; docs/plan-reviews/carry-in-metres.md:8; docs/diagnoses/2026-12-26-carry-asked-in-km-c76a0d.md:12
- **claim:** Three statements that are false or not yet true. (a) Plan §3.4 "A box nobody touched writes back what was stored, to the last digit": true per set (8.0467, 0.0004, 12 km all come back exactly); false for an OLD row without sets: the box is filled from `WorkoutReadService.aggregateDistanceKm`, which rounds to the metre, so 8.0467 is written back as 8.047, and 0.0004 is not written at all (the key is removed, the stored 0.0004 stays). Pre-existing, the same for a run; not a defect of this change, but the sentence is wider than the code. (b) The record has `verdict: pending` and no `bpass`; `check_plan_review_record_exists.dart:792` needs `converged` at the merge (and `bpass: accepted` + `bpass_review` when the tier it computes is platform or above). (c) The diagnose cites `_valuesOf` at line 856; it is at 859.
- **verification:** probe: per-set 8.0467 / 0.0004 / 12.0 / 299.9999 box [8047]/[1]/[12000]/[300000] written 8.0467/0.0004/12.0/299.9999 with the weight box edited; old row: 8.047 / null / 12.0 / 300.0. aggregateDistanceKm at workout_read_service.dart:342-346.
- **suggested-fix:** word §3.4 "per set to the last digit, an old row to the metre"; set `verdict: converged` after this review is accepted; cite 859.
- **status:** fixed: the three sentences.

## Seat notes
K1: Read every changed lib line. Type null, an own exercise (same type, same path), a run (km kept in all three forms: card, edit sheet, coach sheet; one break each, all but the edit sheet red: Finding 1), 0 ("Enter distance", refused), 300000 (accepted, 300 km), 300001 (refused, in metres), 999999 (refused), letters and decimal comma (the box refuses them; `distanceBoxKm` gives null, checked), every metre 1..300000 up and back (0 mismatches, run). Not found: a typed value stored in the wrong unit. Found: Findings 2 and 3 (plan text), a typed "0" restored as blank in LOG mode (was "0.0"; "0" is refused anyway, not a finding).
K2: asksMetres is keyed by the exercise's type in all three forms; card: restore (both branches), seed of an added set and mirror copy text only, type change rebuilds the card, a swap clears the slot's captured values (train_provider.dart:2298ff), the captured values are km and in memory only; edit sheet: one type per row, per-set and old-row prefill and write follow it; coach sheet: boxes and `_km` follow the row's type. Superset uses the same card. The one case I could not make wrong: Train's card reads the plan row's type, the log is stored by the exercise's type; both are km when stored, so a mixed case stays right.
K3: Ran. Per set: untouched box writes 8.0467, 0.0004, 12.0 back exactly. Old row: 8.047, key removed, 12.0 (pre-existing rounding, Finding 6a). "040" is 0.04, "1,5" is 0.0015 (the box cannot take a comma), "." refused, empty clears.
K4: Every caller of plannedRepsText (11 sites, listed by grep) prints it; none parses it. The stored text is untouched, so session_budget (`longEffortWorkSeconds`, `timedItemSeconds`) reads what it read. The coach's snapshot says '2000 m' for a carry; the one reader on the server side I did not read (supabase/functions was not part of the allowed reads beyond grep). 'm' alone matches neither the minutes nor the seconds pattern there.
K5: Round 1: F1 (edit sheet bound in metres) in code and tested; F2 snapshot asks the same function, tested; F4 pinned by log_set_bounds_parity_test; F11 true (`_shared/tools/workout/logSet.ts:29`). Round 2: P3-1 (type change rebuilds the boxes) in code and tested; P3-2 only partly (Finding 4); P3-3 guard in code, too wide (Finding 3); P3-4 true for a run's card only; P3-6 partly (Finding 4). New holes from the answers: the km match (Finding 2), the guard (Finding 3).
K6: Breaks run (red unless said): card flag-OFF cardio bound 'cardio' to 'distance' (red, 1); coach sheet `_km` hard-coded 'distance' (red); edit sheet `distanceBox` always /1000 (GREEN in both files: Finding 1). Reading only, no run: (1) file lib/features/train/widgets/expandable_day_card.dart, from `plannedRepsText(exercise.loggingType, exercise.reps)` to `exercise.reps`; (2) lib/features/ai_coach/widgets/diff_preview/custom_template_diff.dart:251, from `planned.type == 'distance' ? plannedRepsText(planned.type, planned.reps) : planned.reps` to `plannedRepsText(planned.type, planned.reps)`; The other breaks I could name are all held by an assertion that reads the exact text (the diagnose says 30 ran on GitHub).
K7: False or wider-than-true statements: Finding 6 (a, b, c) and Finding 4 (plan §3.5 "every screen", "the coach's template card" for a bare number). Rule rows (train CLAUDE.md, receipt-and-edit, set-logging, ai_coach workouts), open_issues.md / closed_issues.md (OI-760 moved whole, "Closed:" text true), sot_registry.yaml: all 20 changed cites checked against base and head text; I mapped every unchanged `line_range` of the changed lib files through the diff hunks: 0 left unshifted. `kmTooFar` is gone from every tracked file but history documents.

### Not done
- Did not run: test/features/train/finisher_sections_test.dart, template_builder_unique_names_test.dart, coach_swap_card_target_name_test.dart, cardio_duration_distance_writer_to_reader_test.dart, log_set_bounds_parity_test.dart, coach_snapshot_schedule_as_shown_behavioral_test.dart (not in my list); the breaks of Finding 5 were not run.
- Did not read supabase/functions beyond grep; the server's reading of a plan text or of a snapshot's 'reps' is unchecked (K4).
- Did not check the diagnose's claim of 30 breaks on GitHub, nor that GitHub's checks are green (taken from the brief).
- No device run: the keyboards, the select-all tap and the layout of the 'M' header were not seen.
- Findings count in this run: 25 allowed runs, 6 used.

## Founder triage notes

## Tuning entry
- **2026-12-26** - blast-radius account - 6 findings; 0 false_alarm; tuning: none yet; a change that moves a unit from a box asks for a test that edits the box of EACH other type that shares the code (the run beside the carry), and for the free-text path a probe with 4-digit, comma and 'to' texts.
