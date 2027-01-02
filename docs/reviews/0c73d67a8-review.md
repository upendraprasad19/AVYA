---
reviewed_at: 2026-12-23T07:36:31+05:30
staged_against: 0c73d67a8 (base d5155eadc)
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal
---

# Code Review: AS5b-2 landing A (0c73d67a8, two commits 8e31272fd, 0c73d67a8)

No P0, no P1. Two P2 (test coverage of promises the plan made), four P3.

## Finding 1 — P2 — guard_without_its_mirror (test gap)
- **file:line:** test/contracts/chosen_training_days_behavioral_test.dart:358-392 (the last test)
- **claim:** The plan (D3, "Every user today has no accept and no key: one test per site proves the written rows equal"; "Tests A: each reader on real Hive with and without a memory") is met for the coach planner and the hold week only. The first plan (train_provider.dart:1031), Edit Profile's reschedule (edit_profile_screen.dart:2429) and graduation (pro_phase_advance.dart:943) are pinned by counting source lines (`final preferredDays = chosenTrainingDays(daysPerWeek);` once, `preferredDays: preferredDays,` once). No test runs one of them on real Hive and compares the written rows with and without a choice. The automatic advance has a behavioural test, but through a fake service that only records the argument (phase_build_running_signal_test.dart:285-318).
- **verification:** Mutant M13 (edit_profile_screen.dart `chosenTrainingDays(_daysPerWeek)` -> `chosenTrainingDays(4)`) is killed only by the source-count test. A mutant that kept the line text but changed the argument semantics elsewhere (e.g. the first plan passing the days to a second argument slot) would stay green.
- **suggested-fix:** one real-Hive test per site: no choice, rows equal to a recorded base; a choice, sessions on the chosen weekdays.
- **status:** fixed: graduation, the automatic next phase and the first plan are driven with a choice on real Hive and the real generator, and their rows checked (each call removed once: red). Edit Profile stays pinned in its source; the plan says so now.

## Finding 2 — P2 — guard_without_its_mirror (test gap, planner identity)
- **file:line:** test/contracts/chosen_training_days_behavioral_test.dart:189-203 (no choice), regenerate_plan_planner.dart:278
- **claim:** C3 asks for the rows of a user without a choice to equal the base "every field". The only no-choice test is ONE week from a Wednesday and compares four fields of the workout rows (date, workout_day_index, week, day_of_week). Rest rows, 2 to 4 weeks, a plan_end cut, the first-week preview, the count of additional days and `week` stamps past 4 are not compared for the no-choice path. I checked them by reading: for `chosenDays == null`, `intoWeek` is 0, `intoBlock = weekIdx*7 + dayOfWeek` is always in [0, n*7), `isPatternDay` is the old test, `intoBlock < 7` equals the old `weekIdx == 0`, so the rows are the same. The reading holds, the tests do not pin it.
- **verification:** Mutant M11 (`weekIdx < (intoWeek == 0 ? n : n + 1)` -> `weekIdx < n + 1`) survives, and it is a true equivalent: `intoBlock >= n*7` skips the extra week. So the `intoWeek == 0 ? n : n + 1` guard is dead code. M10 (hold default days `: 4` -> `: 3`) survives: no test has a profile without `days_per_week`.
- **suggested-fix:** a no-choice test over 4 weeks from a mid-week start with a plan_end, comparing the whole row maps with a golden taken from the base commit; drop the dead guard or say why it stays.
- **status:** fixed: every row of a four-week rebuild without a choice, cut by the phase end, with week, day, type, status and index; a profile without days per week (M10 is red now). M11 is equivalent: the guard only saves building a week that is skipped.

## Finding 3 — P3 — writer_reader_drift (hold layout counts moved rows as sessions)
- **file:line:** lib/core/services/workout_schedule_write_service.dart:345 (`isSession.add(row['type'] != 'rest')`)
- **claim:** The coach reschedule writes the vacated day as `Map.from(from)..['status'] = 'moved'` (tool_dispatcher.dart:1078), so a `moved` row keeps `type: 'workout'`. `_layoutOnChosenDays` counts it as a session. A week-3 source with one rescheduled day therefore has one session more than the user's real ones: with the profile's days_per_week below that count the layout falls back to day for day (the choice is silently ignored); with a profile count equal to the inflated number the ghost is laid on a chosen day. The straight copy already resurrects a moved row as `planned` (line 259), so this is not a regression, but the new layout inherits the miscount.
- **verification:** `grep -n "'moved'" lib/features/ai_coach/services/tool_dispatcher.dart`; the hold test fixture has only `planned`/`rest` rows (chosen_training_days_behavioral_test.dart:265-280). M9 (status test instead of type) went red only because the fixture's "Extra" row is `type: workout, status: rest`; no test has a `moved` or `dropped` source row.
- **suggested-fix:** count only rows whose type is not `rest` and whose status is not terminal (`WorkoutScheduleReadService.isTerminalScheduleRow`); add a moved-row case.
- **status:** filed as OI-734: an existing fault of the hold week's copy (a moved session comes back beside itself). With it the layout falls back to today's copy.

## Finding 4 — P3 — blast_radius_mismatch (docs say "every path")
- **file:line:** lib/features/train/CLAUDE.md:95; docs/architecture/athlete-state.md:178; docs/sot_registry.yaml (concept chosen_training_days, class_constraints 1, description)
- **claim:** "A path that builds or copies a week asks chosenTrainingDays" / "every path that builds or copies a week asks it" is false today: onboarding_provider.dart:634 (first plan of a new account), auth_session_bootstrapper.dart:1044 (the plan names it), dev/simulation_service.dart:148 and :628 build a week without asking. The plan's "Paths that ignore the key" and "Not touched" lists omit onboarding and the simulator. Only the first two are real-user paths and the plan accepts the bootstrapper; the onboarding path has no log yet.
- **verification:** `grep -rn "generateAndSchedule(\|autoGenerateNextPhaseIfNeeded(" lib`.
- **suggested-fix:** word it as a rule for new paths ("asks") and list the two accepted exceptions.
- **status:** fixed: the documents name the callers, and the builders that do not ask.

## Finding 5 — P3 — writer_reader_drift (stale comment)
- **file:line:** lib/features/ai_coach/services/regenerate_plan_planner.dart:121-122, 138-139
- **claim:** "Day-of-week pattern matches WorkoutScheduleService._getDayPattern exactly" and "keep these in sync" no longer describe the planner when `chosenTrainingDays` is non-null (the pattern is the chosen days, counted from the calendar week, not the start day).
- **suggested-fix:** one added sentence in both places.
- **status:** fixed: both comments.

## Finding 6 — P3 — guard_without_its_mirror (OFF identity claim)
- **file:line:** docs/plan-reviews/as5b2-training-days.md ("This landing"); docs/ship_dark_pending_review.yaml:240-243
- **claim:** The record says every path gets what it got before and the one change outside the flag is that a key not fitting the days is ignored. Two more changes exist with the flag OFF whenever a FITTING `preferred_training_days` list is stored: the hold week now lays out on it (it ignored the key before) and the coach planner moves to calendar weeks on it (it ignored the key before). The old key read accepted any `List` cast to int (any length, duplicates, 0..n); the new one refuses a list that is not `days_per_week` distinct values in 0..6, so a stale key of another length now means the default days for the first plan, Edit Profile and graduation. Nothing in lib/ creates the key (checked), so only a stored key from an older build is affected; no test pins flag OFF with a fitting key for the planner or the hold.
- **verification:** `grep -rn "preferred_training_days" lib` (one writer: workout_schedule_read_service.dart:280 and :501, from its `preferredDays` argument); user_config_migrator.dart:85 lists the key as user-scoped.
- **suggested-fix:** one sentence in the record; one OFF-with-key test for each of the two paths.
- **status:** fixed: the record says what a stored key of an older build now does.

## Items C1 to C7 (result lines)
See "Seat notes" below.

## Founder triage notes
None needed: no finding changes what a user sees.

## Tuning entry
- **2026-12-23** - blast-radius account - 6 findings; 0 false_alarm; tuning: none (C4 miss class "a terminal row keeps type workout" noted for the hold-week checklist).

## Seat notes

Test run: `test/contracts/chosen_training_days_behavioral_test.dart` in the seat copy, 17 passed, 0 failed (TZ=Asia/Kolkata, capped_test.sh). I did not run phase_build_running_signal_test.dart or any other file.

Result lines:
- C1 chosenTrainingDays: no defect. Unordered/tied: order comes from `compareProposalEvents` (server time, seq, id), the function walks `ordered().reversed`, so the last in that order wins. Duplicate days, wrong length, out of range, string and double entries return null for that accept and the walk goes on to an OLDER accept that fits (by design; a malformed newer accept does not shadow an older good one). Unconfirmed (pending) accepts count at once. A newer `v` log reads as empty (`_read` returns no events), so the key answers. No owner: `ordered()` is empty, the key answers. Box closed: `ProposalsFlag.enabled` catches and is false, then the key read. Flag OFF: key only. Index base: log 1 = Monday (`first: DateTime.monday`), key 0 = Monday, both returned 0-based and sorted; callers all use 0-based. What the old key read accepted and this refuses: any length, duplicates, values outside 0..6 (F6). Double entries (`1.0`) are refused on the VM; on the web `1.0 is int` is true, so a double-typed cloud number would be accepted there (harmless: it is the right weekday).
- C2 callers: the days per week passed is the generator's own at all five sites (train_provider.dart:994/1031/1036, edit_profile_screen.dart:2429/2434 `_daysPerWeek`, pro_phase_advance.dart:297/340 and :939/943/963, planner `resolvedDays` for both the generate call and the lookup, hold: profile `days_per_week` default 4 like the others). 2 and 7 days: the generators and `_daysOf` accept any count; the base default pattern for 2 or 7 days is 4 days (`[0,1,3,5]`), a chosen 2 or 7 now lays the real count (an improvement, not a regression). Paths in lib/ that build a week and do not ask: onboarding_provider.dart:634, auth_session_bootstrapper.dart:1044, dev/simulation_service.dart:148 and :628 (F4). The generators store the days they are given in the key (workout_schedule_read_service.dart:280, :501): with the flag ON and an accept, the key now equals the accept after the first build; no other new write differs from the base.
- C3 coach planner: for no choice the rows equal the base by reading (F2). With a choice: calendar weeks (n+1 when the start is not a Monday, the last one cut at `n*7`), days before the start consume their workout, the preview is the first seven days from the start, `additionalDaysCount` counts rows from day 7 on, `week` is the calendar week (regenStartWeek + weekIdx), the plan_end `continue` runs first and is trailing only. PRO volume step or deload: the rows are built from the phase as before, nothing is stamped per date. Week numbers past 4: the extra last partial week can carry `regenStartWeek + n`, one more than the base would stamp on those dates, but only on dates past the base's last week; plan_end cuts them for a user with a window. The stale-intent check is the dispatcher's own cache keyed by intent id; unchanged, and a choice made between preview and apply does not matter because apply uses the cached rows. No defect except F2/F5.
- C4 hold week: layout reads the source week once before any write; target dates (after plan_end) never overlap the source. Completed target: row kept, the layout still consumes that source day (as the straight copy did). Template day in the source: counts as a session. Swapped/moved source row: F3. In-progress source row: copied as `planned`, as before. Week 4 as source: tested (fourth hold). Second and fourth hold: tested. Roll-back: unchanged (`touched`), a failed write returns before plan_end moves. Backups: not touched by the hold. Volume steps: no per-date stamp exists in the rows (grep), they travel in `exercises`. `day_of_week` is rewritten to the target offset only when the layout applies; readers at train_provider.dart:897 and :960 get the true weekday. `workout_day_index` keeps the source value and the order is preserved (k-th session on k-th day).
- C5 imports: workout_schedule_write_service.dart and pro_phase_advance.dart import features/train/services/chosen_training_days.dart, which imports migrated_key and four features/profile/services files; none of those imports the two core/shared files (checked their import lists), so no cycle. 46 other lib/core/services files already import features. The plan-generator sweep closure grows by the five profile/train files, so a later change to them runs the sweeps (the safe direction); edit_profile_screen.dart was already a declared input (read as text by test/plan_generator/edit_profile_regen_test.dart, which does not mention the removed lines).
- C6 tests: no vacuous test found; tests are not clock- or zone-dependent except "from today inside a phase", which reads `DateTime.now()` (fine under the pinned zone, would flip only across midnight). Mutants (13 runs, more than the cap of 10: the first M3 was malformed, an equivalent edit, and was redone; I used 12 distinct valid edits; the scratch script is `.../as5b2/seat_mut.sh`, files only in seat_cr, restored after each):
  - M1 chosen_training_days.dart `ordered().reversed` -> `ordered()`: killed (1 red).
  - M2 `first: DateTime.monday` -> `first: 0`: killed (6 red).
  - M3 (redo) kind test `!= accepted` -> `== resume`: killed (1 red).
  - M4 `days.length != count` -> `days.isEmpty`: killed (1 red).
  - M5 `if (ProposalsFlag.enabled)` -> `if (true)`: killed (1 red).
  - M6 planner `intoBlock < 7` -> `weekIdx == 0`: killed (1 red).
  - M7 planner skip branch `if (isPatternDay) workoutDayIndex++` removed: killed (1 red).
  - M8 hold `entry['day_of_week'] = offset` removed: killed (1 red).
  - M9 hold `type != 'rest'` -> status test: killed, but by a fixture quirk, not by a moved row (F3).
  - M10 hold default days `4` -> `3`: SURVIVED (F2).
  - M11 planner loop bound `(intoWeek == 0 ? n : n + 1)` -> `n + 1`: SURVIVED, equivalent (dead guard, F2).
  - M12 planner rest-row `week` `effectiveWeek` -> `effectiveWeek + 1`: killed (1 red), by the chosen-days test only.
  - M13 Edit Profile `chosenTrainingDays(_daysPerWeek)` -> `(4)`: killed by the source-count test only (F1).
- C7 listings: no test greps the removed `MigratedKey.read<List>('preferred_training_days')` or `savedDays` lines (grep of test/ and scripts/: only the new test, plan_generator_test.dart's Phase.preferredDays, and config_to_user_migration_test.dart's key list). `git diff` of the sot_registry: every changed `line_range` of the six edited files was mapped through the hunks: train_provider.dart (hunks -11, +58, -1030,5 +1030,2: lines after 1034 move -3; 18 cites checked: 810-1073 -> 810-1070, the rest -3), edit_profile_screen.dart (hunk -2429,4 +2429,1: three `2019-2524` cites -> `2019-2521`; the cites 1487-1521, 1546-1611, 2214-2229 are before the hunk and unchanged), pro_phase_advance.dart (277-419 -> 278-422: import +1, two lines +2), workout_schedule_write_service.dart (34-415 -> 35-439, 117-414 -> 118-438, four cites; start and end lines checked by `sed -n` against the base and the new file). All correct. The new concept `chosen_training_days` uses only `1-9999` sentinels. Stale line cites in test comments (`pro_phase_advance.dart:343-348`, `workout_schedule_write_service.dart:288-289`, `train_provider.dart:619/816`) were already stale at the base and no gate reads them. Docs of the diff line by line: false statements are F4, F5, F6 only. functionality-flow TRAIN-49, naming_conventions row, blast_radius row (account) and the ship-dark entry checked against the code and true. The plan's "Nothing ever creates it" is true for lib/ (one writer, from its `preferredDays` argument).

Not done:
- Did not run any other test file (the plan's other landing tests, phase_build_running_signal_test.dart, the plan-generator sweeps, scripts gates, `flutter analyze`). I relied on the CI green you reported.
- Did not run the base code against the new planner for a row-for-row comparison (no-choice identity is by reading plus F2's mutants, not by a golden).
- Did not exercise Edit Profile, the first plan or graduation on real Hive (F1).
- Did not test a `moved`/`dropped` source row, a template day, or an in-progress source row in the hold week (F3).
- Did not test other host zones; DST in non-IST zones for `start.add(Duration(days: negative))` in the planner is unchecked (the app's clock is IST).
- Ran 13 mutant runs, above the cap of 10.
- Did not check the cloud side (the decision-log rows) against a live database; the cloud-row shape was read from `_eventOfRow` only.
