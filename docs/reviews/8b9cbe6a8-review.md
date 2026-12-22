---
reviewed_at: 2026-12-22T10:00:13+05:30
staged_against: 8b9cbe6a8 (base 37e84ea70)
blast_radius: feature
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding terminal; the second pass (docs/reviews/8f9f70a57-review.md) reviewed the fix.
---

# Code Review — 8b9cbe6a8 (AS5a-0, the LAST line refresh)

## Finding 1 — P2 — writer_reader_drift (unclaimed visible change; false doc claim)
- **file:line:** lib/features/train/providers/train_provider.dart:2624 (invalidate) read by lib/features/train/screens/active_workout/exercise_card.dart:1179, :1622, :1854; completion_sheet.dart:49
- **claim:** The plan and the diagnose say "the complete screen shows no exercise card, so the refresh is never seen on the receipt". The complete screen has a REVIEW WORKOUT link (`completion_sheet.dart:49` → `reopenWorkout()`, `train_provider.dart:1965`), which sets `isComplete` false with `isSaved` true; the cards remount (`exercise_card.dart:1306` `reviewMode = data.isSaved`) and read the provider. After this change the provider holds the session just saved, so in review every `_OverloadIndicator` compares each set with its own saved value (weight == LAST gives the amber right-arrow, never the green up-arrow for a set that beat the last session), LAST shows the typed weight, and TRY shows typed + 2.5. Before, review showed the previous session. The same happens on the failed-mark path (cards stay open). This is an unclaimed change in what a shown screen says; no test covers REVIEW WORKOUT.
- **verification:** `grep -n "reopenWorkout" lib/features/train/screens/active_workout/completion_sheet.dart`; `sed -n 1300,1310p exercise_card.dart`; read `overload_indicator.dart:24-60`. Not run on a device or in a widget test.
- **suggested-fix:** Decide it: either keep the pre-session LAST for a saved session (for example the cards read the value captured at session start while `isSaved`), or accept "LAST in review = this session" and say so in the plan, diagnose and train CLAUDE.md, with a widget test of REVIEW WORKOUT after a finish. Correct the "no exercise card" sentence in the plan, the diagnose `proposed_fix` and the plan's review log either way.
- **status:** fixed (verified: `completion_sheet.dart` REVIEW WORKOUT calls `reopenWorkout`, `isSaved` stays true). `ActiveWorkoutData.lastBeforeSave` kept once by `_persistCompletion`; the three active-workout readers read `sessionLastPerformanceProvider`; tests T6, T7, T8; mutants N1 to N4 red.

## Finding 2 — P2 — doc_false_statement (OI-728 premise)
- **file:line:** docs/audit/open_issues.md OI-728 (Verified and Symptom lines); diagnose "Limit" paragraph; plan fix item 1
- **claim:** OI-728 says "The launch restore (`_restoreIfNeeded` ... which calls `restoreFromCloud`) and `restoreLightweightAlways` write rows and never bump it" and that a workout logged on another device is "pulled in by the launch restore". `_restoreIfNeeded` (`sync_service.dart:1918-1937`) calls `restoreFromCloud` ONLY when `_hasLocalWorkoutHistory()` is false; otherwise `restoreLightweightAlways` (`:1963`), which restores profile, progress, custom exercises and foods, templates and preferences and NO exercise logs (its ops, `:1963-1975`; `lib/core/services/CLAUDE.md:89` says "restores no logs"). So on a device that has history the launch restore pulls no workout at all, and on an empty device the provider has no cached non-empty value to go stale. The symptom as written does not happen through that door; the two bulk-restore callers at `:2433` and `:2649` are the sync-domain and background paths. The fix line ("bump at the end of a launch restore that wrote rows") would be a no-op for the cases named.
- **verification:** `sed -n 1918,1937p lib/core/services/sync_service.dart`; `sed -n 1963,1975p`; `grep -n "_restoreExerciseLogs" lib/core/services/sync_service.dart` (2100, 2433, 2649).
- **suggested-fix:** Rewrite OI-728 (and the diagnose Limit and plan item 1) to state which door actually writes exercise rows without bumping the tick (read each of the three callers), or close it as not a defect if none does.
- **status:** fixed (verified: `_restoreIfNeeded` calls `restoreFromCloud` only without local workout history; `restoreLightweightAlways` writes no exercise rows; domain restores run only from tests). OI-728 rewritten to the one case; diagnose and plan corrected.

## Finding 3 — P3 — blast_radius_mismatch (unclaimed rebuild)
- **file:line:** lib/features/train/providers/train_provider.dart:149
- **claim:** `restoreCompletedTickProvider` is also bumped by the day rollover (`day_rollover_service.dart:202`), the streak settle (`streak_settle.dart:680`) and the phase advance (`pro_phase_advance.dart:840`, `:853`), all of which can fire while a workout is open. Each bump re-reads the box for every lift on screen. Output only changes when a row changed under it (a coach log already refreshed it), so the effect is a box scan, and the card prefill is `ref.read` at mount (`exercise_card.dart:279`) and does not move. The plan says "rare, accepted" for the scan but the diagnose `impact_analysis` and the plan do not say that LAST, TRY and the arrows can move mid-session on a tick. No loop: `restoreCompletedTickProvider` invalidates itself only from the notifier listener (`home_provider.dart:232-245`).
- **verification:** `grep -rn "bumpRestoreCompleted" lib`; read `home_provider.dart:232-247`.
- **suggested-fix:** one sentence in the diagnose `impact_analysis`.
- **status:** fixed (one sentence in the diagnose impact analysis).

## Finding 4 — P3 — doc_false_statement (plan vs diff)
- **file:line:** docs/plans/athlete-state-as5a0-last-line-refresh.md, Tests paragraph ("Plus `signed_out_provider_rebuild_behavioral_test.dart` and `user_scoped_provider_rebuilds_on_auth_change_test.dart`, which list the token-watching providers: the new watch site is added there")
- **claim:** The diff adds the site only to `signed_out_provider_rebuild_behavioral_test.dart`; `user_scoped_provider_rebuilds_on_auth_change_test.dart` has no `train_provider` or `lastPerformance` entry (grep: none) and is untouched. The behaviour is covered by T3 and the signed-out case, so nothing is missing in the code; the sentence is wrong about what was done.
- **verification:** `grep -n "train_provider\|lastPerformance" test/contracts/user_scoped_provider_rebuilds_on_auth_change_test.dart` (no output); `git diff --stat 37e84ea70 8b9cbe6a8 -- test`.
- **suggested-fix:** edit the plan sentence to name only the file that changed.
- **status:** fixed (plan sentence corrected; the test is not changed, it lists no train_provider site).

## Finding 5 — P3 — doc_stale_cite (not new, in an edited row)
- **file:line:** lib/features/train/CLAUDE.md:78 (`train_provider.dart:464`)
- **claim:** the row this diff edited still cites `weight: '0kg'` at `train_provider.dart:464`; the line is 505 now (498 on base), so the cite was already stale and the +7 shift moved it further. Not introduced here, but the row was rewritten by this commit.
- **verification:** `grep -n "weight: '0kg'" lib/features/train/providers/train_provider.dart`.
- **suggested-fix:** cite by symbol (`ActiveWorkout` rows are built with `weight: '0kg'`).
- **status:** fixed (re-cited to `train_provider.dart:516`).

## Founder triage notes
<filled in by founder during triage>

## Tuning entry
- **2026-12-22** - blast-radius feature - 5 findings; 0 false_alarm; tuning: none (a reviewer reading a "never seen on this screen" claim should find the route that remounts the screen, here REVIEW WORKOUT; a restore-limit claim should read the caller's own branch condition).

## Seat notes

### Result lines
- C1 lastPerformanceProvider: no stale or other-account LAST found. The token watch (`:148`) is the same provider the six other sites use; its value changes only on a uid or owner change (a Supabase token refresh re-emits `authStateProvider` but the `Provider<String>` result is equal, so no rebuild); `'<anon>'` returns before any box read (`:150`). `restoreCompletedTickProvider` is defined at `home_provider.dart:232`, bumped by `SyncService.bumpRestoreCompleted()` (day rollover :202, streak settle :680, phase advance :840/:853); it invalidates itself only from the ValueNotifier listener, so no rebuild loop. A tick mid-workout re-reads the box; output changes only when a row changed (Finding 3); the prefill does not move (`ref.read`, `exercise_card.dart:279`). The first read at mount while the token is `'<anon>'` stays empty for that card's prefill (read once), same as before.
- C2 `_persistCompletion` finally: runs after `state.copyWith(isComplete..)` (`:2851`) and after every `logExercise` was awaited, so the rows are in the box; its own try; a disposed notifier's throw is caught and cannot replace the original exception. The receipt, completion sheet and FINISH banner read none of the four readers (grep of `lastPerformanceProvider` in lib: 4 readers). BUT the REVIEW WORKOUT route shows the readers after a finish: Finding 1.
- C3 edit sheet: the invalidate sits after the `try/finally` of the loop, so it runs on a partial failure and (through the captured `container`) on a dismissed sheet; an unchanged row only costs a re-read. No finding.
- C4 writers of `exlog_` rows: logExercise callers in lib: `train_provider.dart:2737` (covered), `conversational_log_handler.dart:562` (covered by `:493` early stop and `:706`), `tool_dispatcher.dart:492` (covered by `_invalidateWorkoutProviders` `:228/:235/:264`), `simulation_service.dart:523` (debug), `workout_repository.dart:1280` and `:1301` (deprecated shims, no caller in lib). editLog: the edit sheet (covered). `moveExerciseLogs`: only `tool_dispatcher.dart:1107` (the plan's claim that its path invalidates holds by the surrounding reschedule success path, not re-read line by line). `deleteLog` has no workout caller (the `nutrition_screen.dart:781` hit is `NutritionWriteService`). `clearAllData` callers (`main.dart:78`, `:175`, `restoring_screen.dart:373`) change the token or run in the restoring flow. The plan's exceptions list is true except the restore-limit premise (Finding 2).
- C5 readers: `expandable_day_card.dart:219` (watch), `exercise_last_try_lines.dart:54` and `overload_indicator.dart:24` (watch), `exercise_card.dart:279` (read at mount and on `_chatKeptBack` / swap re-init), `exercise_media_viewer.dart:320` (via the lines widget). New rebuilds change what they show only in the review / failed-mark route (Finding 1) and on a tick with changed rows (Finding 3). A day card for the just-finished day, if drawn, also now shows "Last:" with the saved session (consistent with the stated meaning).
- C6 tests: T1 to T5, T2 and the signed-out case are not green for a wrong reason: every one of my mutants turned its test red. Mutants (seat copy only, each confirmed applied by grep or sed -n, source restored from a saved copy):
  - M1: line 148 `ref.watch(authUserIdTokenProvider)` → `ref.read(...)`: T3 and T4 red (`last_performance_refresh_behavioral_test.dart`, 2 failures).
  - M2: the `if (token == '<anon>') return const LastPerformanceData();` line replaced by a comment (grep -c 0 for the original): T4 red (1 failure).
  - M3: line 149 (the tick watch) replaced by a comment: T5 red (1 failure).
  - M4: the `ref.invalidate(lastPerformanceProvider);` line (2624) replaced by a comment: T1 and T1b red (2 failures).
  - M5: edit sheet line 159 replaced by a comment: T2 red (1 failure of 2; the base run is 2 green).
  - M6: M2 run against `signed_out_provider_rebuild_behavioral_test.dart`: the three `lastPerformanceProvider('Deadlift')` sign-out windows A, B, C red (3 failures of 242; the base run is all 242 green).
  Gaps (not mutated): no test of REVIEW WORKOUT or of a card's arrow after a finish (Finding 1); T1b fails the mark by a gate error before `markCompleted` is called, not by a failing mark (same code path for the finally); no test of a tick bump while a workout is open.
- Last item (docs): `sot_registry.yaml` concept `workout_surface_invalidation` entries read OK (new rows use `1-9999` ranges). Every shifted `train_provider.dart` line_range in the diff is consistent: +7 after line 146, +15 after `_persistCompletion` (checked each of the 30 entries: start line now sits on the cited symbol or its doc comment; `_persistCompletion` 2604-2631 and the FINISH banner 2645-2851 match; no entry that needed a shift was left unshifted; whole-file `1-9999` ones untouched); edit-sheet cites +1 correct. OI-376 line: ok (cites symbols). OI-728: Finding 2 (also its cites `:1918`, `:1963`, `:2077`, `:2160`, `day_rollover_service.dart:202`, `streak_settle.dart:680`, `pro_phase_advance.dart:840/:853` all check). train CLAUDE.md: Finding 5; the "(empty on `'<anon>'`, no box read)" and "OI-728" sentences otherwise match the code. Diagnose doc: Finding 1 (the "complete screen shows no exercise card" clause in `proposed_fix`), Finding 2 (Limit, `restore_methods`, tier 12 evidence "restore paths write exlog rows and bump no tick except through the restoring screen's heal"), `writers` line 2611 and 159 cite the pre-change lines on purpose. Plan: Findings 1, 2, 4; its cite `train_provider.dart:142-145` and `:2604-2615`, `:2841-2846`, `:2722` are base-commit lines (labelled as the bug state). Plan-review record: states what the seats reported; no false statement found beyond those carried from the plan. bug-classes 2.10 line: the symbol and test paths are right; no false statement.

### Not done
- No device or browser run; no widget test of REVIEW WORKOUT written or run.
- Ran only: the new contract test, the edit-sheet test, `signed_out_provider_rebuild_behavioral_test.dart`, each in the seat copy. Did not re-run the plan's named existing readers, `user_scoped_provider_rebuilds_on_auth_change_test.dart`, or `flutter analyze`.
- Did not read `moveExerciseLogs`'s surrounding invalidation line by line, nor the three `restoreExerciseLogs` callers' runtime conditions beyond `_restoreIfNeeded`.
- Did not check the CI log, `scripts/` gates, or the plan-review record's gate (`check_plan_review_record_exists.dart`).
- Did not check pre-existing stale `train_provider.dart:NNN` cites in other docs (84 cites found by grep; only the row the diff edited was read).
