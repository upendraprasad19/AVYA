---
reviewed_at: 2026-12-24T23:18:27+05:30
staged_against: 29a72207f
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 7
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16), every finding terminal, all of GitHub's checks green on 29a72207f; the merge waits for them on the head commit
---

# Code Review: 29a72207f (launch-restore-tick, OI-728, diagnose b29c39)

Diff read: `git diff 38a539a01 29a72207f` (11 files, +323 -40). Code change: 19 lines in `sync_service.dart` (3 hunks), 12 in `sync_flags.dart`. No P0, no P1. Seven P3 findings; two touch behaviour (F1, F2), the rest tests and documents. The core claim holds: for a restored row LAST comes back through `lastPerformanceProvider` (checked from the stored row to the widget, C5). I ran the new test file (10 of 10 green, file order), analyzed the three changed Dart files (no issues), and ran eight mutants of my own in a copy (6 killed, 2 survived).

## Finding 1 — P3 — guard_without_its_mirror
- **file:line:** lib/features/train/screens/train/screen.dart:90-93; lib/features/train/providers/train_provider.dart:1344-1360 and 1386-1391
- **claim:** The tick makes every mounted Train tab call `invalidateOnRetry`, which invalidates `selectedWeekProvider` (`SelectedWeek.picked` goes back to false, week back to today's) and, because `PastWeekSelectionNotifier.build` watches `selectedWeekProvider`, also CLOSES a picked past-week view. Plan section 3 names "Train goes back to the current week" but not the past-week view. The full reload has the same effect today, but there the tabs are still fresh; a launch restore that the full reload does not cover (the cancelled new user, a late reload) can land seconds after the user opened Train and tapped a chip. Nothing is lost on disk; the cost is a reset choice.
- **verification:** `sed -n 1344,1391p lib/features/train/providers/train_provider.dart`; `sed -n 88,94p lib/features/train/screens/train/screen.dart`. Not run on a device.
- **suggested-fix:** name the past-week view next to the week in plan section 3 and the home row, or keep the picked week in `invalidateOnBackgroundRestore` for Train (the Nutrition override is the precedent).
- **status:** accepted, text: plan section 3 names the past week that closes (plan section 11)

## Finding 2 — P3 — guard_without_its_mirror
- **file:line:** lib/features/ai_coach/screens/ai_coach/screen.dart:205-208; lib/features/ai_coach/providers/ai_coach_provider.dart:408-434
- **claim:** The coach screen's tick listener calls `ref.invalidate(chatHistoryProvider)`. `ChatHistoryNotifier.refreshFromHive` exists because a send in flight keeps its loading bubble only in memory and its Hive row is `pending` (diagnose 3e7b41: a plain rebuild renders it as "didn't finish"). A plain invalidate drops the loading bubble and shows the error bubble until the reply's `replaceLastMessage` swaps the last message. If the tick lands while the user has just sent a message (the new-user start, whose reload is cancelled, lands them on the coach quickly), they see a transient error; if another message is added before the reply, the reply replaces the wrong bubble. Plan section 3 says only that the chat goes to its end. Found by reading, not run.
- **verification:** `sed -n 205,208p lib/features/ai_coach/screens/ai_coach/screen.dart`; `sed -n 408,434p lib/features/ai_coach/providers/ai_coach_provider.dart`; loading bubble added at ai_coach_provider.dart:~869-880.
- **suggested-fix:** call `ref.read(chatHistoryProvider.notifier).refreshFromHive()` in the listener (it keeps loading bubbles), plus a widget test with a bubble `isLoading` at the tick.
- **status:** fixed in 0dd8b1414 (diagnose 6f1d28): the listener calls refreshFromHive; new test and pin

## Finding 3 — P3 — asserted_fixture_value (order dependence)
- **file:line:** test/contracts/launch_restore_tells_screens_behavioral_test.dart:175-186 (leaks), :73-88 (suffers)
- **claim:** The last test flips `HiveUserSession.debugCurrentUidResolverForTests` inside a stub responder, in the middle of the restore. After its tearDown the log shows boxes opened for `7a1b2c3d` again (late work of that restore), and the next test that runs finds its restored row without LAST: with `--test-randomize-ordering-seed=11` the first test fails (`Expected <60>, Actual <null>`, line 85); with seed 4242 all pass. A copy of the file with that first test moved to the end and run together with the "another account by the end" test alone fails the same way (the other eight partners all pass), so that test is the polluter. Green in declared order, which CI uses (no randomize in `dart_test.yaml` or the workflow), so today nothing is red; a test added after it, or a filtered run, will be.
- **verification:** `TZ=Asia/Kolkata sh capped_test.sh --no-pub --test-randomize-ordering-seed=11 <file>` in the copy; the pair run is described above.
- **suggested-fix:** make the polluting test await the restore's tail and `HiveUserSession.closeAll()` before the tearDown, or give it its own `group` with the harness set up again; add a seed run to the mutation notes.
- **status:** fixed in 0dd8b1414: the cause was a stub answer that `clear()` keeps, not the late opening of the boxes; green in twelve orders

## Finding 4 — P3 — guard_without_its_mirror (test gap)
- **file:line:** lib/core/services/sync_service.dart:2247; lib/core/services/sync_flags.dart:805-815
- **claim:** Two of my eight mutants survive the whole file (10 of 10 green): (M6) `bumpRestoreCompleted()` replaced by `restoreCompletedTick.value++`; (M7) the flag getter's `catch` returning `false` instead of `true`. M7 is the choice of plan section 9 (not taken, "nothing else works in that state"), so only noted. M6 is a real guard: `checkAndSync` runs inside `RequestGate.background` (splash_screen.dart:361), and `bumpRestoreCompleted` wraps the bump in `RequestGate.foreground` (sync_service.dart:2493-2494) so what the listeners send (the referral check, the subscription read) is not queued as background work. No test sees the zone because `RequestGate.current` is null in tests.
- **verification:** mutants below; `grep -n "RequestGate" lib/core/services/sync_service.dart`.
- **suggested-fix:** one source pin or a zone probe: a listener on the tick that records `Zone.current[...]` through `RequestGate.waitsHere` after `RequestGate.background(() => restoreIfNeeded...)`.
- **status:** first half fixed in 0dd8b1414 (a test runs the restore in RequestGate.background and reads waitsHere at the bump); second half accepted, plan section 9

## Finding 5 — P3 — writer_reader_drift (document)
- **file:line:** docs/diagnoses/2026-12-24-launch-restore-never-told-the-screens-b29c39.md (readers, last entry); lib/features/train/screens/active_workout/exercise_card.dart:279
- **claim:** The diagnose lists `lastPerformanceProvider` as the reader of "LAST, TRY, the prefill". The prefill does not follow the tick: `_initControllers` does `ref.read(sessionLastPerformanceProvider(...))` once (initState, `didUpdateWidget` re-inits only on a chat-kept-back or an exercise swap, exercise_card.dart:463-477). A workout started before the restore prefills blank/plan values and keeps them; only the LAST and TRY lines (exercise_last_try_lines.dart:56), the arrow (overload_indicator.dart:25) and the day card (expandable_day_card.dart:219) move. The impact paragraph says "what is typed or prefilled stays", so the behaviour is stated; the readers line and the sentence at train/CLAUDE.md:78 ("the active-workout readers (LAST/TRY lines, the arrow, the prefill) read sessionLastPerformanceProvider") read as if the prefill refreshes. Pre-existing text, but this change claims the refresh.
- **verification:** `sed -n 276,282p lib/features/train/screens/active_workout/exercise_card.dart`.
- **suggested-fix:** say "LAST, TRY, the arrow; the prefill is read once".
- **status:** fixed in 0dd8b1414: the diagnose says LAST, TRY and the arrow follow, the prefill is read once

## Finding 6 — P3 — blast_radius_mismatch (scope)
- **file:line:** docs/audit/open_issues.md (the OI-281 block, diff hunk at ~4625)
- **claim:** The note at OI-281 ("the identity half of the web leg is measured": 4,000 meals, Chrome on the VPS, 0 differences, 439 code points for `toLowerCase()`) has nothing to do with the launch restore; the plan files it as section 10 "taken along". I cannot check its numbers (no Chrome run, and the brief bars me from anything that could leave the box), so every figure in it is unverified by this review. It is a tracked file of a public repo; the note names no address or secret.
- **verification:** `git diff 38a539a01 29a72207f -- docs/audit/open_issues.md`.
- **suggested-fix:** its own commit, or accept it knowingly in the plan record.
- **status:** accepted: the note stays, plan sections 10 and 11 say how it was measured and that nobody relies on it before the two-device check

## Finding 7 — P3 — writer_reader_drift (registry ranges, pre-existing)
- **file:line:** docs/sot_registry.yaml:5330 (range 2405-2411, `restoreFromCloud (legacy entry point)`)
- **claim:** All 15 moved `sync_service.dart` ranges were shifted by exactly the right amount (13, and 14 for the one between the second and third hunk; for each, the first and last line text is identical before and after). That one range, 2405-2411, starts on the blank line above the method's doc comment and ends on the signature `Future<void> restoreFromCloud(` at 2411, so it never covered the body; it was already so at 2391-2397. The shift preserved the drift. The other 14 start at the method, its doc comment, or the right statement.
- **verification:** python script in the review's seat notes; `sed -n 2405,2412p lib/core/services/sync_service.dart`.
- **suggested-fix:** re-point to 2406-2464 or so (the method) in a registry batch; not this change's fault.
- **status:** fixed in 0dd8b1414: the range is the method, 2406-2475

## What I checked and found clean (no finding)
- C1 order of events: see the seat notes; no way found to tell the wrong account, or too early.
- C3: with `disable_launch_restore_tells_screens` set the restore code is byte-identical to the old path; the only addition is a call that returns at its first condition.
- Registry ranges: 14 of 15 start at their method; text pins in `legacy_goal_heal_behavioral_test.dart` match the new tail.
- The OI-294, OI-376, closed OI-728, home and train CLAUDE.md sentences are true as written; the diagnose's "22 watches, 2 listens" counts right (22 `ref.watch(restoreCompletedTickProvider` lines, 2 `ref.listen`).

## Founder triage notes
Triaged by the author under the founder's delegation. No P0, P1 or P2. The change after the review is the fix the review asked for in finding 2 (one statement), one test and the documents.

## Tuning entry
- **2026-12-24** - blast-radius platform - 7 findings; 0 false_alarm; tuning: none (lens 6 and lens 8 each found something; order-randomized run is worth adding to lens 8 for a new behavioural test file).

## Seat notes
Mutants of my own, in a copy, file `test/contracts/launch_restore_tells_screens_behavioral_test.dart` (10 tests; baseline 10 green):
- M1: `launchRestoreTellsScreensEnabled && streakReckonUserGateEnabled` first `&&` to `||`: 5 red (streak gate, off switch, closed boxes, other boxes open, other account).
- M2: `if (!covered) _tell...` to `_tell...` (no `!covered`): 1 red (covered by the full reload).
- M3: bump before `LegacyGoalHealer.run`: 1 red (told after the goal was healed).
- M5: extra bump after `restoreFromCloud` in the no-history branch (double bump): 3 red.
- M6: `bumpRestoreCompleted()` to `restoreCompletedTick.value++`: 0 red (survives, F4).
- M7: flag getter `catch` returns `false`: 0 red (survives, F4; accepted by plan section 9).
- M8: drop `!ownerChangedSince(userId)`: 1 red (another account by the end).
- M9: `if (!covered && !hasLocalData)` (light restore silent): 1 red (a phone with history).

C4 per test, if the restore never ran at all: tests 1, 2, 3 red (rows missing, or told 0); test 4 (covered), 5 (old gate), 6 (off switch: its second assertion needs rows, so red) , 7 (heal order: goals list would hold nothing), 8, 9 (they `await hold.arrived`, so they hang and time out) and 10 (told would be 1) all differ from green. Test 5 alone would stay green on a restore that never ran (told 0 either way); it is paired with test 2 for the positive side. No date is bound: the stub rows say 2026-09-01 and the restore has no window (`since` is 2020-01-01; the key day comes from `workout_log_id` or `completed_at`); `learnedTry` is off by default, so the 22-day rule is not reached.

C5 chain: cloud row `workout_log_exercises` + `workout_log_sets` -> `_restoreExerciseLogs` (sync_workout.dart:1082) -> key `WorkoutWriteService.exlogKey(dateForKey, name)` (:1196), fields `exercise_name`, `date` (IST day of `workout_log_id`'s date or `completed_at`), `logging_type`, `set_number`, `sets` (:1273, only when the per-set rows join on `workout_log_id|exercise_id`) -> `WorkoutReadService.logsForExercise(exactNameOnly: true)` (workout_read_service.dart:480) -> `_getLastPerformance` (train_provider.dart:113: `sets.first.weight_kg/reps`, `set_number`, `logging_type`) -> `lastPerformanceProvider` (:235, watches the tick) -> `sessionLastPerformanceProvider` (:247) -> `ExerciseLastTryLines` (exercise_last_try_lines.dart:56). A restored row without per-set rows has no `sets`, so `lastWeight` is null and no LAST weight shows: that is the old restore's behaviour, not new. Readers that keep the answer: exercise_card.dart:279 (prefill, F5). `exerciseHistoryProvider` (train_provider.dart:257) also never watches the tick but has no reader outside its own file's docs; not a finding.

Result lines:
- C1: no wrong-account or too-early bump found; 5 checks all present at the sink (`!covered`, switch, per-account gate, `currentOwnerFullId == userId`, `!ownerChangedSince`); the restores and the healer swallow their errors, so "a restore that throws" cannot skip the bump; "never although it should" remains for a full reload that ends `partial` or `failed` (covered, no bump; the plan names it, OI-294) and for a hanging restore (named).
- C2: two behaviours the plan does not state: F1 (past-week view closes) and F2 (chat send in flight); the rest of the 22 watchers, the 2 listeners, Home's freeze notice and referral check, Profile's units guard and Nutrition's `aiBreakdown` exclusion behave as plan section 3 says; the active workout notifier watches nothing but the auth token, so a workout under way keeps its state; an open Log Food sheet stays.
- C3: name, default (on unless the key is `true`) and catch (true) match `disable_single_launch_restore`; the old path is complete with the key set; no inventory or removal OI exists for the neighbours either.
- C4: F3, F4; 8 mutants, 6 killed, 2 survived.
- C5: LAST comes back; F5.
- C6: F5, F6, F7; OI-294 / OI-376 / closed OI-728 / home and train rows true; naming_conventions row true; no rule file under `lib/core/services/.claude/rules` is wrong (`schedule.md:47` "must NOT bump" is about the title healer and stays true), but none says that `_restoreIfNeeded` now bumps the tick (a one-line add to `sync-restore.md` or `streak-rank-phase.md`, optional).
- C7: lens 1 sot ranges, moved prose, the history readers of the exlog key; lens 2 no `functions.invoke` in the diff; lens 3 `sync_service.dart` is platform in the plan, record present; lens 4 diff scanned for credential shapes, none; lens 5 one `unawaited` nearby (`_refreshDaySwapAllowance`, unchanged) and none added; lens 6 F1, F2, F4 (mirror: the uncovered start vs the covered one); lens 7 the readers of the tick, the stub rows, the harness teardown; lens 8 test literals, the date window, random order (F3).

Not done:
- no device run, no web run, no Chrome run (so OI-281's numbers stay unverified, F6);
- no widget test of F1 and F2 (found by reading);
- the 46 neighbour test files of the plan were not run (brief: at most four files);
- the other files of `test/sync` that name `_restoreIfNeeded` were not run;
- `legacy_goal_heal_behavioral_test.dart` was not run (its pin was read and matches the new tail);
- the rule files were read by grep, not each in full;
- the diagnose's "thirteen of thirteen breaks red" is not re-run (I ran eight different ones).
