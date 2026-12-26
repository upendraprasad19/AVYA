# AS5a-0: the LAST line follows new logs, a restore and an account change

Split out of the AS5a plan (`docs/plans/athlete-state-as5a1b-learned-try.md`, D3) by plan-review round 1 (both seats: the fix is a bug fix with no switch, so it cannot ride in a ship-dark landing whose switch-OFF output must be byte-identical). Founder go for AS5a: 2026-12-22. Related: OI-376 (open: hand-written copies of the workout invalidation batch; "decide what LAST means mid-session"), diagnose `e2a418` (the coach chat log left Train stale; the fix added `lastPerformanceProvider` to the coach paths' helper). Recurrence class: a provider a writer forgets to refresh (OI-370, `e2a418`). Execution mode: inline, worktree `as5a-next-weight`.

## The bug (read from the code; confirmed by a probe test in round 1, seat A)

`lastPerformanceProvider` (`lib/features/train/providers/train_provider.dart:142-145`) is a plain `Provider.family` keyed by the exercise name. It watches nothing and is never auto-disposed, so a value read once is kept until something invalidates the family. Only the coach paths do (`invalidateWorkoutSurfaces`, `lib/features/train/providers/workout_surface_invalidation.dart:17-24`, called from `tool_dispatcher.dart:2107`, `conversational_log_handler.dart:493`, `:706`, `ai_coach/screens/ai_coach/screen.dart:301`, `train/screens/train/planned_expansion.dart:164`).

The writers of `exlog_*` rows that do NOT invalidate it:

| Writer | file:line | Invalidates today |
|---|---|---|
| Finishing a workout in the app | `train_provider.dart:2722` (`completeWorkout`), invalidations `:2841-2846` | plan, calendar week, streak, today's workout, insight; PRs in `_persistCompletion` |
| Editing a logged workout | `lib/features/train/widgets/edit_workout_log_sheet.dart` (writes, then `:154-158`) | plan, calendar week, streak, today's workout, PRs |
| The cloud restore | `_restoreExerciseLogs` (`lib/core/services/sync/sync_workout.dart:1077`), called from `sync_service.dart:2100`, `:2433`, `:2649` and `sync_workout.dart:3076` | nothing on this family (the Home chips follow `restoreCompletedTickProvider`, `home_provider.dart:232`) |
| A delete through the service | `WorkoutWriteService.deleteLog`: no caller in `lib/` outside the service (checked in round 2) | not applicable |
| A move of logs to another day | `moveExerciseLogs`, called only by the coach's `reschedule_week` (`tool_dispatcher.dart:1107`) | its success path calls `invalidateWorkoutSurfaces` already |
| The dev simulation | `lib/features/dev/simulation_service.dart:523` | debug only; covered by the restore tick it already bumps, or not at all (stated) |

The readers that show the stale value: the LAST and TRY lines (`exercise_last_try_lines.dart:54`), the overload arrow (`overload_indicator.dart:24`), the Train preview's `Last:` (`expandable_day_card.dart:219`), the set prefill (`exercise_card.dart:279`, `ref.read` at the card's mount).

What a user sees: finish Monday's bench at 60 kg; on Thursday, in the same app run (a browser tab, a phone that kept the app), the Train preview and the workout still say `LAST: 55.0KG`, the prefill starts at 55, TRY says 57.5. After signing out and into another account on the same device, the new account sees the previous account's LAST lines for every lift both have read. After a sign-in on a new phone, a lift read before the restore finished shows no LAST at all until the app restarts.

## The fix

1. `lastPerformanceProvider` watches `authUserIdTokenProvider` (the c4055a pattern, `lib/features/auth/providers/auth_invalidation_provider.dart:48`) and returns the empty `LastPerformanceData` on `'<anon>'` WITHOUT reading the box (signed out, `workoutBox` throws). It also watches `restoreCompletedTickProvider` (a finished restore rewrites rows; the Home chips' precedent). The tick is bumped by the restoring screen's heal (`heal_after_restore.dart`), the day rollover (`day_rollover_service.dart:202`), the streak settle (`streak_settle.dart:680`) and the phase advance (`pro_phase_advance.dart:840`, `:853`); each bump rebuilds the LAST lines already read: a box scan per lift on the screen, rare, accepted. **Limit:** the launch restore (`_restoreIfNeeded` → `restoreFromCloud`, `sync_service.dart:1925`, `:2100`) and `restoreLightweightAlways` do not bump the tick, so a workout logged on ANOTHER device shows in LAST only after the next in-app finish, a tick or a restart. Closing it needs a bump in `sync_service.dart`, a file of the other session's Phase 1, 2 and 4: filed as its own OI at build time (mint_oi.sh), not changed here.
2. `_persistCompletion`'s `finally` (`train_provider.dart:2604-2615`) invalidates `lastPerformanceProvider` next to `allExercisePRsProvider`, in its own try (round 2, P2: a throw after the rows were written, e.g. a failed `markCompleted`, would otherwise skip the end-of-success batch at `:2841-2846` and leave LAST stale; the `finally` exists for that case already); on that path the open cards keep their pre-save LAST (corrected by the code review: `lastBeforeSave`); the edit sheet adds `container.invalidate(lastPerformanceProvider)` to its batch (`edit_workout_log_sheet.dart:154-158`). Explicit invalidations, not a watch of `calendarWeekProvider`: that provider is also invalidated by swaps mid-session (`swap_sheets.dart:124`, `:241`, `:283`), template edits and the rollover, which would rebuild every LAST line for no new data (round 1, seat A).
3. Not routed through `invalidateWorkoutSurfaces`: that helper differs from both batches (it has no `aiInsightProvider`; the edit sheet has no `currentPlanProvider` difference to settle here). Unifying the copies is OI-376's own work; this fix adds one line to each copy and records it on OI-376.

**What LAST means mid-session (OI-376's question), decided here.** In the app no exercise row is written before FINISH (`completeWorkout` writes them all at `:2722`; the session keeps its sets in `ActiveWorkoutData`), so nothing in-app refreshes LAST during a session. `completeWorkout` sets `isComplete` before its invalidations (`:2836`), and the complete screen (`active_workout/completion_sheet.dart`) shows no exercise card. **Corrected by the code review:** its REVIEW WORKOUT link (`reopenWorkout`) puts the cards back with `isSaved` true, so the refresh WAS seen there (the arrow compared each set with itself); the session now keeps its pre-save LAST for that (see "Code review" below). A coach log during a session already refreshes LAST to include it (today's behaviour, unchanged); the prefill of a card already drawn does not move (`ref.read` at mount). LAST therefore means "the latest saved session, today's included once saved".

## Tests (each red on the current code, green after)

`test/contracts/last_performance_refresh_behavioral_test.dart` (real Hive, `setUpHiveForTests`):

- T1b a finish whose mark fails after the rows were written (`debugBeforeMarkGate` with a failing mark): `lastWeight` follows the saved row.
- T1 after a finish (harness of `active_workout_logged_in_chat_behavioral_test.dart` / `cardio_complete_workout_behavioral_test.dart`): read `lastPerformanceProvider('Bench Press')`; then drive `ActiveWorkoutNotifier.completeWorkout` for a day with Bench Press at 60 kg (the real completion path, not a direct `logExercise`, so the test proves the invalidation the path fires); read again: `lastWeight` 60.
- T2 after an edit, through the edit sheet's save (harness of `edit_sheet_dismissed_mid_save_test.dart`): `lastWeight` follows the edit.
- T3 account change: read as account A, then switch the Hive owner and the box content to B and the token through `authUserIdTokenProvider.overrideWithValue` (the pattern at `user_scoped_provider_rebuilds_on_auth_change_test.dart:66`, `:91`): B's value, never A's.
- T4 signed out: the user boxes closed (as `signed_out_provider_rebuild_behavioral_test.dart` does) and the token `'<anon>'`: the empty data, no throw.
- T5 restore: read, then a newer row is written and `SyncService.instance.bumpRestoreCompleted()` is called: the new value.
- Mutants (rule 21): drop the token watch (T3 red), drop the `'<anon>'` return (T4 red), drop the restore-tick watch (T5 red), drop the `finally` invalidation (T1 and T1b red), drop the edit sheet's invalidation (T2 red).

Existing tests that read the provider with a bare `ProviderContainer` are run before and after the change, by name: `test/contracts/last_performance_per_set_contract_test.dart`, `test/contracts/prefill_exact_name_and_reps_ceiling_test.dart`, `test/ai_coach/workout_log_confirm_card_saved_signal_test.dart`, `test/contracts/workout_surface_invalidation_test.dart`, and the widget tests that override the provider (`card_harness.dart` users). A test that relied on reading without an owner gets an owner set up, never a looser provider. Plus `signed_out_provider_rebuild_behavioral_test.dart`, which counts the token-watching sites and carries a case per box reader: the new site is added there (`user_scoped_provider_rebuilds_on_auth_change_test.dart` lists no `train_provider` site and is not changed; corrected by the code review).

## Docs

A diagnose doc (full template: recurrence class; it names the launch-restore limit and `exerciseHistoryProvider`), the SoT registry (extend the existing concept `workout_surface_invalidation`, `docs/sot_registry.yaml` near line 23025, with the two in-app invalidations and the provider's watches; no new concept), `lib/features/train/CLAUDE.md` (the provider's refresh rule), OI-376 (a dated line naming symbols, not its stale line numbers: `lastPerformanceProvider` is now invalidated by `_persistCompletion` and the edit sheet and follows the token and the restore tick; the entry stays OPEN for the rest). Not changed, and said so: `docs/architecture/functionality-flow.md` (no LAST entry), `docs/architecture/sync.md` and `scripts/check_mutation_invalidation_set.dart` (they do not list this provider); `workout_surface_invalidation.dart` is not touched (account tier; the diff stays in feature-tier `lib/features/train/**`, tier M).

## Not in this landing

The next-weight rule (AS5a-1). Unifying the invalidation copies and the dead `onInvalidate` hook (OI-376). `exerciseHistoryProvider` (`train_provider.dart:150`) has the same shape but no reader in `lib/`; it is left as it is and named in the diagnose doc.

## Review log

- Round 1 (two seats, on the AS5a plan v1, where this was D3): both found the bug real (seat A by a probe test), both asked to split it out with no switch, seat A rejected a watch of `calendarWeekProvider`, seat B asked for the real completion path in the test, the named existing tests, the signed-out case and the mid-session meaning. All folded above; the receipt concern was checked against the code (`completion_sheet.dart` shows no exercise card).
- Round 2 (a fresh seat, C, on v1 of this plan): needs-changes small, 0 P0/P1, 1 P2 (invalidate in `_persistCompletion`'s `finally`, not only the success batch), 6 P3 (a cite, two writers missing from the table, the restore claim too strong, the tick's other bumpers, how to drive T1 to T5, which docs). All folded in v2. The seat applied the token watch, the `'<anon>'` return and the tick watch in its copy and ran five existing readers of the provider: all green unchanged.
- Confirming pass (seat C, on v2): converged; all 7 round-2 findings folded; one new P3 (the mutants line still named the old success-batch invalidation), fixed.

## Code review (2026-12-22, on `8b9cbe6a8`)

One seat: 0 P0, 0 P1, 2 P2, 3 P3, all checked against the code before folding.
- P2: REVIEW WORKOUT (`completion_sheet.dart`, `reopenWorkout`) remounts the cards with `isSaved` true; with the new invalidation they compared each set with the session just saved (the arrow amber instead of green, LAST = what was typed, TRY = that + 2.5). Fixed: `_persistCompletion` keeps each exercise's LAST from before its first save attempt in `ActiveWorkoutData.lastBeforeSave` (once; a retry keeps it; a throw there is reported as `persist_completion_last_snapshot` and never blocks the save), and the three active-workout readers (LAST/TRY lines, the arrow, the prefill) read `sessionLastPerformanceProvider`, which returns that copy when present, else `lastPerformanceProvider`. The Train screen's day card keeps the plain provider. Tests T6 to T8; four mutants red.
- P2: the restore limit was stated too wide. `_restoreIfNeeded` calls `restoreFromCloud` (which writes exercise rows) only when the device has no local workout history; otherwise `restoreLightweightAlways`, which writes none. The restoring screen's restore bumps the tick; the sync-domain restores run only in tests (flags default off). OI-728 rewritten to that one case.
- P3: the tick's other bumpers can fire during a workout: each re-reads the box for every lift on screen; nothing moves unless a row changed, and the prefill is read at mount. Said in the diagnose.
- P3: the plan's sentence about `user_scoped_provider_rebuilds_on_auth_change_test.dart`: corrected above.
- P3: `lib/features/train/CLAUDE.md` cited `train_provider.dart:464` for `weight: '0kg'` (stale before this diff): re-cited.

## Code review, second pass (2026-12-22, on `8f9f70a57`)

One seat on the fix: 0 P0, 0 P1, 5 P3, all verified and fixed. (1) A lift added or swapped in after a failed save had no kept copy: the copy now fills only the names it lacks and never replaces one (T7b). (2) Nothing pinned that the next session starts empty (T9). (3) T6 read LAST before FINISH, so the order of copy and writes was unpinned (T6b reads nothing first). (4) The diagnose claimed a review session can be restored after a restart; `ActiveWorkoutData` is never persisted (`ActiveWorkoutPersistence` keeps only the coach's mid-set map): sentence deleted. (5) The narrowed OI-728 wording was applied in some places only, and the heal's bump goes through `reckonAndNotifyAfterRestore` (one bumper, not two): OI-728 title and Verified, the OI-376 line, train CLAUDE.md and the diagnose aligned. Line cites in the sections above are against the base `37e84ea70`, not the branch.
