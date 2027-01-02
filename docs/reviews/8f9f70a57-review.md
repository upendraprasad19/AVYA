---
reviewed_at: 2026-12-22T10:36:18+05:30
staged_against: 8f9f70a57 (delta on 8b9cbe6a8, base 37e84ea70)
blast_radius: feature
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, unawaited_no_error_sink, blast_radius_mismatch, moved_prose]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding terminal; the fix is CI-checked before the merge.
---

# Code Review, second pass — 8f9f70a57 (AS5a-0 delta)

No P0, no P1. The mechanism holds; findings are one narrow code edge, two test gaps and two doc falsehoods.

## Finding 1 — P3 — guard_without_its_mirror (once-guard skips lifts added after a failed save)
- **file:line:** lib/features/train/providers/train_provider.dart:2637 (`if (state.lastBeforeSave.isEmpty)`)
- **claim:** After a failed save the cards stay open (`completeWorkout` resets `_completing` and rethrows, :2618-2623) and the user can swap or add an exercise (`swapExercise` / `addExercise` write `state.exercises`). The retry sees a non-empty map and takes no snapshot, so the new lift has no entry: `sessionLastPerformanceProvider` falls to the plain provider, and after the retry saves its rows REVIEW WORKOUT compares that lift with itself (the bug this delta fixes). Its rows were not in the box at the first attempt, so a snapshot of the MISSING names only would still be pre-save for it.
- **verification:** by code reading (not run): `sed -n 2618,2650p`; `grep -n "Future<void> addExercise\|Future<void> swapExercise" lib/features/train/providers/train_provider.dart`.
- **suggested-fix:** build the map as `{...state.lastBeforeSave, for (ex in exercises where !contains) ...}`; keep "never overwrite a present key".
- **status:** fixed (verified). The copy fills only the names it lacks and never replaces one; test T7b (a lift added after a failed save: 80 kept, the retry wrote 90, Bench keeps 55); mutants P1 (old once-guard) and P2 (overwrite all) red.

## Finding 2 — P3 — test_gap (next-session reset unpinned)
- **file:line:** lib/features/train/providers/train_provider.dart:1874 (`startWorkout` literal)
- **claim:** Nothing pins that a new session starts with an empty `lastBeforeSave`. Mutant M1 (add `lastBeforeSave: state.lastBeforeSave` to the `startWorkout` literal) left all 8 tests green. In production the literal resets it, so no bug today; a later refactor to `copyWith` in `startWorkout` would carry the old session's LAST into the next one silently.
- **verification:** seat2 mutant, see Seat notes D5.
- **suggested-fix:** one test: finish and reopen, then `startWorkout` again (or `cancelWorkout`), `state.lastBeforeSave` is empty and `_sessionLast` equals the plain value.
- **status:** fixed. Test T9 (startWorkout after a reviewed session: copy empty, LAST = today); mutant P3 (carry in startWorkout) red.

## Finding 3 — P3 — test_gap (T6 pre-caches the provider)
- **file:line:** test/contracts/last_performance_refresh_behavioral_test.dart (T6, first `expect(_sessionLast(c), 55)`)
- **claim:** T6 reads `sessionLastPerformanceProvider` before FINISH, so `lastPerformanceProvider(bench)` is cached at 55. A mutant that moves the snapshot AFTER `_persistCompletionWrites` (cache still 55 until the `finally` invalidates it) leaves T6 green; only T7 reddens it, and only because the snapshot is skipped on a throw, not because of the order. In the app a lift off-screen in the list has no cached value, so the post-write order would show it its own session. Order "before any write" is therefore not pinned on the success path.
- **verification:** seat2 mutant M4, see Seat notes D5.
- **suggested-fix:** a second T6 variant that does not read the provider before FINISH (cold cache), asserting 55 afterwards.
- **status:** fixed. Test T6b (nothing read before FINISH); mutant P4 (copy after the writes) red on T6b, T7, T7b.

## Finding 4 — P3 — doc_false_statement (restart sentence)
- **file:line:** docs/diagnoses/2026-12-22-last-line-never-refreshed-in-app-9c4e7a.md, impact_analysis ("a review-mode session restored after an app restart has no lastBeforeSave and shows the saved session, as before this fix")
- **claim:** No such session exists. `ActiveWorkoutData` is Riverpod state only; `ActiveWorkoutPersistence` (`lib/features/train/services/active_workout_persistence.dart:6-45`) stores one coach-snapshot map (exercise, set, weight), and nothing rebuilds an `ActiveWorkoutData` from it (the only literals are `train_provider.dart:1801`, `:1874`, `:2930`). After a restart the session is gone.
- **suggested-fix:** delete the sentence; keep "session-only".
- **status:** fixed (verified: `ActiveWorkoutPersistence` stores only the coach's mid-set map). Sentence deleted.

## Finding 5 — P3 — doc_false_statement (OI-728 correction applied to one place of five)
- **file:line:** lib/features/train/CLAUDE.md:78 ("the launch restore does not bump the tick (OI-728)"); docs/audit/open_issues.md:7996 (OI-728 TITLE "...misses another device's workout until a refresh") and :5501 (OI-376 dated line); diagnose line 66 ("The launch restore does not bump that tick yet")
- **claim:** The delta narrowed OI-728 to "a device with NO local workout history" (verified: `sync_service.dart:1918-1937`, `restoreLightweightAlways` at :1963 writes no exercise rows), and the SoT note and diagnose `impact_analysis` say so, but these four still state the wide claim the first review called false. Also OI-728's Verified line lists `heal_after_restore.dart` as a caller of the bump; that file has no call (only a comment at :82); the heal's bump is `day_rollover_service.dart:202`, already listed, so the list names one bumper twice.
- **verification:** `grep -rn "bumpRestoreCompleted" lib` (heal_after_restore.dart appears once, line 82, a comment).
- **suggested-fix:** same wording in all four; title "A launch restore of a device with no workout history does not bump the restore tick".
- **status:** fixed (verified: the heal bumps through `DayRolloverObserver.reckonAndNotifyAfterRestore`, `day_rollover_service.dart:202`). OI-728 title and Verified, the OI-376 line, train CLAUDE.md and the diagnose body aligned; plan notes its line cites are against the base.

## Checked and clean (no finding)
- Every constructor / copyWith path carries or resets `lastBeforeSave` correctly (D1). Delta SoT line-range shifts: all 30 changed ranges re-mapped from `8b9cbe6a8` to `8f9f70a57` by endpoint text, all match; no unshifted train_provider cite left in the registry.

## Founder triage notes
<filled in by founder during triage>

## Tuning entry
- **2026-12-22** - blast-radius feature - 5 findings (0 P0, 0 P1, 5 P3); 0 false_alarm; tuning: a once-guard on a map ("is empty") must be read against later additions to the keyed set; a mutant test file that pre-reads the cached value hides snapshot-order mutants.

## Seat notes
Result lines:
- D1: clean. `lastBeforeSave` is a field, a constructor default, and carried by `copyWith` (`:1561`). `startWorkout` (`:1874`) builds a fresh literal (resets it); `cancelWorkout` (`:2930`) and `build()` (`:1801`) reset it. The 1x/sec timer, set/unset, swap, add, move, reopen and complete all use `copyWith` (grep of `state = ` shows no other literal). No restore builds an `ActiveWorkoutData` (persistence is a coach-snapshot map). No carry into the next session in production (Finding 2: not pinned by a test).
- D2: one narrow gap (Finding 1). Snapshot runs before any write, once per session, first statement of `_persistCompletion` (the condition is outside the try but sync at call time, so a disposed notifier cannot reach it). Key: `ex.name`, and all three readers pass `widget.exercise.name` (`exercise_card.dart:1180`, `:1623`, `:1855`; media viewer passes `widget.exerciseName` = same card name), so no `exerciseNameKey` mismatch; mutant M2 (key lowercased) reddened T6 and T7. Added or swapped lift after a failed save: not covered (F1).
- D3: clean. `select` over a map lookup returns the stored object, so identity is stable between the timer ticks and `LastPerformanceData` equality does not matter; no rebuild per second. With no session the map is empty, so it returns the plain provider; account change rebuilds `activeWorkoutProvider` (token watch) to the const empty state; signed out the plain provider gives the empty data. All three active-workout readers use it (grep). Other LAST readers: `expandable_day_card.dart:219` (Train day card, plain, correct), `exercise_media_viewer.dart:320` uses `ExerciseLastTryLines` (covered). No other screen shows LAST for the session.
- D4: clean by reading: complete -> reopen leaves `lastBeforeSave` in state (copyWith), cards remount and read 55-side; completing again takes the `isSaved` path (`:2610-2613`, no write, copyWith keeps it); the Train day card reads the plain provider = saved session. Prefill in review is as it was before AS5a-0 (the cached old LAST).
- D5: T6-T8 are green for the right reason on the paths they name. Mutants (all in seat2, `capped_test.sh`, restored and `cmp`-verified byte-identical after each):
  1. M1 `lastBeforeSave: state.lastBeforeSave` added to the `startWorkout` literal (grep -c 1): 8 of 8 green, SURVIVED (Finding 2).
  2. M2 snapshot key `ex.name.toLowerCase()` (grep -c 1): T6 and T7 red, killed.
  3. M3 copyWith `lastBeforeSave ?? const {}` (grep -c 1): T6 and T7 red, killed.
  4. M4 snapshot block moved after `await _persistCompletionWrites()` inside the try (applied; grep shows the block follows line 2638): only T7 red; T6 green, PARTIAL (Finding 3).
  5. M5 once-guard `if (true)` (grep -c 1): T7 red, killed (confirms the diagnose's N2).
- Last item: docs (Findings 4, 5). Also: the diagnose's "6 new tests green" in tier 1 evidence and the plan's `:2604-2615` / `:2722` cites are stale after the delta (the plan's own lines are history, the diagnose count is not); `docs/sot_registry.yaml:7768` says `calendarWeekKey (722)` while the function is not in train_provider.dart (pre-existing). Cites checked and right: OI-728 `sync_service.dart` :1918, :1963, :2077, :2100, :2160; `day_rollover_service.dart:202`; `streak_settle.dart:680`; `pro_phase_advance.dart:840,:853`; train CLAUDE.md `weight: '0kg'` at `train_provider.dart:516`; naming row text matches the code.

Not done: no widget test or device run of REVIEW WORKOUT (the arrow and prefill are read from code); the add/swap-after-failed-save edge (F1) is by reading, not a probe test; mutants ran only against `last_performance_refresh_behavioral_test.dart`, not the 338 existing reader tests; did not run `flutter analyze`; did not check the plan-review record or gates.
