---
reviewed_at: 2026-12-24T19:55:22+05:30
staged_against: 2cb6c664e
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, tuning_history]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); 5 fixed, 1 accepted
---

# Code Review — flip-learned-try (73f987895 + 2cb6c664e, base 4beee3781)

Result: 0 P0, 0 P1, 0 P2, 6 P3. I could not make the code do a wrong thing on any stored row I tried; the six findings are false or stale sentences, one dead widget and one accessibility gap. 12 mutants of my own (all red), two revert experiments, 43 + 51 registry cites checked by script.

## Finding 1 — P3 — blast_radius_mismatch (the way back)
- **file:line:** docs/plans/flip-learned-try.md:7 ("so that either can be taken back alone"); section 6 last bullet says only "a revert of the second commit … or of both".
- **claim:** Commit 1 alone is complete (see R3) and reverting commit 2 alone is clean. Reverting only commit 1 is NOT possible alone: commit 2's own tests need T6.
- **verification:** in my copy I put `_isLowerBody(exerciseName) ? 5.0 : 2.5` back (the old `increment` line, commit 1 undone in code). Four tests go red: `next_load_rule_test.dart` ("the step: 10% up to a half kilo…", "a light lower-body lift steps 2.5 kg, from 50 kg on 5"), `next_load_resolver_parity_test.dart` (every flag x every profile), `learned_try_behavioral_test.dart` (the plan's table: the Dumbbell Lunge row, 12.5). The docs and registry ranges of commit 2 sit on top of commit 1's too (same CLAUDE.md line, same registry lines).
- **suggested-fix:** change the sentence on line 7 of the plan to match section 6 (second alone, or both). No code change.
- **status:** fixed: plan line 7 now says "the switch-on alone, or both", as section 6 does.

## Finding 2 — P3 — writer_reader_drift (a reader that does not exist)
- **file:line:** lib/features/train/CLAUDE.md (row `active_workout_weight_prefill`: "the week view's `Last:` too"); docs/sot_registry.yaml (concept `workout_surface_invalidation`, "which the LAST line and the week view's `Last:` name"); lib/features/train/widgets/expandable_day_card.dart:246-249.
- **claim:** Both documents name `ExpandableDayCard`'s `Last:` as a live reader of `topWeight`/`topReps`. The plan's own F3 says nothing builds that widget, and `grep -rn "ExpandableDayCard" lib` finds only its definition. The widget also still prints `× 0` for a heaviest set stored without reps (`lastPerf.topReps ?? 0`), where plan T4 says the LAST line reads `× ?`; no test covers it (mutating it reddens nothing, it has no test).
- **verification:** `grep -rn "ExpandableDayCard\|expandable_day_card" lib test`: definition, plus string paths in two source-grep tests.
- **suggested-fix:** say "(not built anywhere today)" in both documents, and `?? '?'` in the widget so the day it is built it matches.
- **status:** fixed: both documents say that nothing builds `ExpandableDayCard`; the widget prints `× ?` like the LAST line.

## Finding 3 — P3 — writer_reader_drift (prose against code)
- **file:line:** lib/shared/repositories/plan_engine/CLAUDE.md:60 ("In both callers a beginner (120 days) adds weight only from the bottom of the rep range … and a lower-body lift steps 5 kg only from 50 kg").
- **claim:** Not true in either caller when `disable_graded_progression` is set: `graded` false gives `beginnerLinear: false` (`train_provider.dart:198`, `progression_resolver.dart:121`) and `_fixedSuggestion` keeps 5 kg for every leg lift (`next_load.dart:389-392`, plan T6 says so). The next sentence names the kill-switch only for another rule.
- **verification:** `sed -n 186,197p lib/shared/repositories/plan_engine/next_load.dart`; test "the resolver's kill switch reaches the TRY line too" (learned_try_behavioral_test.dart:338) shows the TRY line follows it.
- **suggested-fix:** "(with the graded rule on, the default)" after "In both callers".
- **status:** fixed: the sentence names `disable_graded_progression`.

## Finding 4 — P3 — missing_input (accessibility, now for everyone)
- **file:line:** lib/features/train/screens/active_workout/exercise_last_try_lines.dart:93-106 (the arrow `Icon`), :64 (history icon).
- **claim:** The TRY line's direction (up, level, down, and on an assisted lift the reverse) is carried by an `Icon` with no `semanticLabel`. A screen reader says "TRY: 62.5KG × 10" with nothing about whether that is a rise, a hold or a back-off. This existed behind the switch; since the flip every user has it. No Semantics, no test of semantics for these lines.
- **verification:** `grep -n "Semantics\|semanticLabel" lib/features/train/screens/active_workout/exercise_last_try_lines.dart` finds nothing.
- **suggested-fix:** a `semanticLabel` per arrow ("up", "hold", "down", "less help"), or fold it into the Text's semantics. Not needed for the flip.
- **status:** fixed: the arrow says "Weight up", "Same weight" or "Weight down" to a screen reader; checked in every arrow test, two of which redden without the label. The history icon says nothing: the word LAST stands beside it.

## Finding 5 — P3 — guard_without_its_mirror (rep count beyond the range)
- **file:line:** lib/features/train/services/log_exercise_logic.dart:501-510 (`tryRepsOf`), next_load.dart `_nextHelp`.
- **claim:** The comment says a hold never asks past the range's top "at the top the rule progresses, it does not hold". On an assisted machine at its last help step (help under 5 kg) `_nextHelp` turns a progress into a hold, so after 12 reps in an 8 to 12 range TRY reads `× 13`. Minor, and arguably right (more reps is the only way on), but the comment and the test claim say otherwise; the test pins only the step (`assisted_lift_behavioral_test.dart`, "Assisted Chin Up … hold").
- **verification:** `_nextHelp(3.0, progress, afterBreak:false)` returns `(3.0, hold)`; `tryRepsOf` then returns `topReps + 1`.
- **suggested-fix:** word the comment "except an assisted machine at its last step", or cap at the top.
- **status:** fixed: the comment names the assisted machine at its last help step. More reps stay the answer there.

## Finding 6 — P3 — tuning_history (ledger bookkeeping)
- **file:line:** docs/ship_dark_pending_review.yaml (resolved entry `enable_learned_next_load`: `flip_commit: null`).
- **claim:** Per the header of the file `flip_commit` is filled when `flip_reviewed` becomes true; this entry sets `flip_reviewed: true` with `flip_commit: null` (16 other entries do the same, so no gate trips). Needs the sha after the merge. Also the plan-review record says `verdict: converged` before this review is accepted: expected order, listed so the B-pass acceptance is not forgotten (`bpass: accepted` needed at platform).
- **suggested-fix:** fill the sha after the merge (or leave, as the other 16).
- **status:** accepted by the author under the founder's delegation: the sha exists only after the merge, and the file's sixteen other entries stand the same way.

## Items the brief asked about and found right (one line each, details in Seat notes)
- No stored-row shape I could build gives a throw, a wrong LAST or a TRY without LAST that the old code did not already give (R1).
- `showsTry` is read at every place TRY is drawn; `weekMode` is set on every WorkoutDayData that can start a session (R2).
- `next_load.dart` changes only what the plan names; commit 1 alone is green (R3).

## Triage
Every finding is terminal: five fixed in the commit that adds this file, one accepted. The founder's word on decision 10 is quoted in the plan-review record before the merge.

## Tuning entry
- **2026-12-24** - blast-radius platform - 6 findings (0 P0, 0 P1, 0 P2, 6 P3); 0 false_alarm yet; tuning: none; method note: for a switch-on by deletion, run the commit before the deletion alone on the pre-commit tree and the revert of the FIRST commit on the final tree: the plan's "either can be taken back alone" was checked by neither.

## Seat notes
### Result lines
R1 train_provider LAST/TRY: no wrong LAST, no TRY without LAST and no new throw found. Rows tried by reading `topSetOf` (next_load.dart:81-125) against `_getLastPerformance` (:118-163) and `_learnedTry` (:171-213): restored from the cloud (sets carry `weight_kg`, `reps`; top-level `reps_completed` is the sum), coach/chat rows (same writer), aggregate row without `sets` (top null, first set null: no LAST, no TRY, as before), set without reps (`× ?`), assisted (least help above 0; a row with no set above 0 gives null), weighted bodyweight (same code as weight_reps), custom exercise (`_libraryRepRange` null, 10/5 bars), string numbers (`topSetOf` copes; the older first-set read `(first['weight_kg'] as num?)`, line 139, throws a TypeError on a String outside any try: unchanged from before, so not a finding). `topSetOf` is called only when `latestDate != null`, `sets` is a non-empty List; its one possible throw is `log['logging_type'] as String?` on a non-String, the same cast the deleted code made. Odd row: sets without any positive weight but a top-level `weight_kg` > 0 gives LAST `× ?` and a TRY from the sum of reps; the writer cannot produce it (`weight_kg` is the max of the sets). Coach's Log workout sheet and every other reader: the only readers of `LastPerformanceData` are the card's prefill (first set), the overload arrow (first set), the lines widget and the dead day card; the coach sheet does not read it, so it shows nothing different. Finding 2 for the dead card.
R2 showsTry callers: three (card tile layout, card thumb layout, media viewer), all through `showsTry`; the only other reader of `learnedTry` is the lines widget. `WorkoutDayData.weekMode` is set at the two constructors a session can come from (`workoutDayForDate`, `workoutDayDataFromScheduleRow`, :920 and :985) via `weekModeForRow`, which reads the row's `week_character` first, so: a template day with no plan row cannot start (Home returns when `workoutDayForDate` is null), a session started from Home's calendar goes through the same `workoutDayForDate`, a day trained a week late keeps its own row's word, a hold week row carries the copied word (a restored hold row without a stamp falls to null = TRY shows, the code says so in `weekModeForRow`'s comment; I did not find a way to make that real). A session does not survive a restart (`ActiveWorkoutPersistence` feeds only the coach snapshot), so there is no resumed `workoutDay`. Cut, deload and day 22 hide TRY, tested by mutants 1, 6, 7, 8, 9.
R3 next_load.dart: only the named things changed (`kFullLegStepFromKg`, `beginnerNeedsReps` gone, `step` into `_fixedSuggestion`, comments). Commit 1 alone: I restored the 26 lib/test files commit 2 changed to their 73f987895 versions in my copy: next_load_rule_test, parity, graded (44 tests) and learned_try_behavioral, learned_try_line, assisted_lift, athlete_state_registry, last_performance_refresh (94 tests) all pass; registry range and CLAUDE.md text of commit 1 are its own. Reverting only commit 2 gives exactly that tree. Reverting only commit 1: red (Finding 1).
R4 screens: LAST can be one digit wider than before (heaviest set; `toStringAsFixed(1)`), `× ?` shorter; header column keeps `lastMaxLines: 2`, TRY `maxLines: 1` with ellipsis, the viewer wraps (`Wrap`, `Flexible`): no overflow path found; the existing 126 dp at 2.0x test passes and I ran it. An absent TRY removes a row from the column only; both layouts already handled that (TRY was absent for bodyweight types). Screen reader: texts read as written; the arrows and the history icon say nothing (Finding 4).
R5 one source: the card (`exercise_card.dart:279`, `ref.read(sessionLastPerformanceProvider(name))`), the lines widget (:51) and the overload indicator (:25) read `sessionLastPerformanceProvider`, so after FINISH all show the kept pre-save copy, after an edit-sheet save the provider is invalidated for all; the viewer takes the gate from `data.exercises[exerciseIndex]` and the name from `widget.exerciseName`, equal unless a swap or a removal, and both pop the viewer (tests "a swap pops the viewer", "removing the exercise pops the viewer"). I found no divergence.
R6 tests: 12 mutants (below) all red; no test bound to a date (each uses `setTestClockTo(DateTime(2026,7,13,12))`, or only asserts weights); the parity test's `_one` expectation uses the production parser for the range's bottom, so it cannot disagree with `parseRepRange` but is right for each of the 11 range strings I traced ('8-12', '5-8', '3-5', '15-20', '5-5', ' 8 - 12', '12-8', '5', 'AMRAP', '30s', null: bottom or 5; the 42.5 kg start is under 50 so the step is 2.5 for all four families; the cap `42.5*(1+reps/30)` binds only if the bottom were 1 or 0, and the test takes the min). It is weaker than the version it replaces only by design: whole-map equality now holds for the kill-switch half, and for the graded half only light leg lifts by exactly 2.5 and the beginner's own number; `_one` lifts never reach a leg lift of 50 kg or more, which `next_load_rule_test` covers (mutant 5). The lines widget has one test that reddens when LAST reads the first set (mutant 12); the data-level tests do not catch it.
R7 documents: every changed line of docs/architecture (athlete-state.md, functionality-flow.md TRAIN-48), docs/naming_conventions.md, the design spec line, OI-188/OI-707 text, the two CLAUDE.md files, the ledger read against the code: Findings 2, 3, 6. Registry: a script maps every changed `line_range` of the diff (43 pairs) through the old and new file: start and end line text equal for all but the one that was meant to move (141-149 to 150-152, re-cited by hand, text right), and one range whose end moved with the file (36-178 to 36-175, same two end lines); a second script checked all 51 cites of every changed file (ranges and bare numbers): 1 suspect, the same re-cite. Ledger entry: schema right, `flip_review_record` exists (docs/plan-reviews/flip-learned-try.md). OI-707: header still reads as the old state ("adds a flat 2.5 kg") but the body says gone since the plan; OK. The switch's name `enable_learned_next_load` appears as current only in plans of earlier batches (docs/plans/*, history) and as "retired" in naming_conventions, the spec, the ledger and OI-188; no live code, test or script spells it.
R8 lenses: 1 writer_reader_drift: every reader of `LastPerformanceData` and `learnedTry` listed, registry cites scripted, moved-prose checked (F2, F3); 2 function_exception_swallow: no `.functions.invoke(` in the diff; 3 blast_radius_mismatch: next_load.dart, plan_engine_flags, progression_resolver, train_provider are platform, both commits carry `Blast-radius: platform`, the way back checked (F1); 4 secrets_in_tree: grep of the diff for sk-, rzp_, AKIA, BEGIN, eyJ: none; 5 unawaited_no_error_sink: the diff adds no `unawaited(`; the one in `_learnedTry` is old and has `recordNonFatal`; 6 guard_without_its_mirror: `showsTry` (mirror: LAST stays, cut vs deload both mutated), `topSetOf` guard in the provider (mirror: no `sets`: null both), the `base >= 50` bar (mirror: 49.5/50 tested, mutant 5), assisted hold (F5); 7 missing_input: the library rep range, `schedule_<date>` for askedReps, the plan blob for the week word all exist or the code takes null; semantics (F4); 8 tuning_history: the entry above, date equals `reviewed_at`.
### Mutants (on my copy, files 6 at a time; each restored and diffed against the worktree afterwards)
1. train_provider.dart `showsTry`: `!(workoutDay?.isDeloadWeek ?? false)` replaced by `true`: RED (4 tests).
2. `topReps: (top?.reps ?? 0) > 0 ? top!.reps : null` replaced by `topReps: lastReps`: RED (2).
3. constructor `topReps = topWeight == null ? lastReps : topReps` replaced by `topReps = lastReps`: RED (3).
4. `(top?.reps ?? 0) > 0` replaced by `>= 0` (the `× 0` case): RED (2).
5. next_load.dart `base >= kFullLegStepFromKg` replaced by `>`: RED (3, in next_load_rule, parity, graded).
6. `showsTry` `&&` replaced by `||`: RED (4).
7. exercise_media_viewer.dart `showTry: data.showsTry(exercise)` back to `data.effectiveLoadFactor(exercise) >= 1.0`: RED (1).
8. exercise_card.dart tile layout call back to the factor alone: RED (2).
9. exercise_card.dart thumb layout call back to the factor alone: RED (2).
10. constructor `topWeight = topWeight ?? lastWeight` replaced by `topWeight = topWeight` (no first-set fallback): RED (5).
11. `_learnedTry` `beginnerLinear: graded && …beginnerLinearNow()` replaced by `false`: RED (2).
12. exercise_last_try_lines.dart `final topWeight = lastPerf.topWeight;` replaced by `lastPerf.lastWeight`: RED (1, only the widget test).
Not counted as mutants: the revert of commit 1's `increment` line (4 red, Finding 1) and the commit-1-state run (all green).
### Not done
- No `flutter analyze` and no whole test folders (not allowed); the 6-file sets I ran were: learned_try_behavioral, learned_try_line, exercise_header_tile, exercise_media_viewer, readiness_checkin_behavioral, assisted_lift_behavioral (141 to 144 tests per run) and next_load_rule, parity, progression_resolver_graded (39 to 44).
- I did not run any mutant in the pre-existing `test/features/train/log_exercise/` files beyond the two named, nor the plan generator sweeps (GitHub's job); not the 23 mutants of the plan's own list.
- No device or web look at the screens at 2.0x on a small phone; the overflow answer is from reading the layout and from the existing 126 dp / 2.0x test.
- No check of the coach's prompt prose for a stated step size ("add 2.5 / 5 kg"): I only grepped `supabase/functions` for the rule; nothing there copies `nextLoad`, and `coach-one-rule.md` has no row for it.
- No read of the full plan-review record or of `check_*` gates; CI is green per the brief.
- The cloud-restored hold row without a week stamp (R2) was read, not run.
