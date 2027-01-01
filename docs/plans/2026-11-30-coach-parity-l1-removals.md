# Plan — Coach/app parity, Landing 1: remove pause, Travel Mode and the uncalled copy-week code

**Version:** v4 (2026-11-30): CONVERGED after plan-review rounds 1 (3 P1, 7 P2, 3 P3), 2 (3 mechanical P1, 11 P2, 2 P3) and a narrow round 3 on the round-2 text (no P0/P1/P2, 11 P3); dispositions in section 10. No code yet.
**Umbrella:** OI-538 (`docs/audit/open_issues.md`), founder rulings 2026-11-30 (a), (b), (d). Board: https://claude.ai/artifact/LHnXT2bocT3XvEj4kcRJKM.
**Branch / worktree:** `coach-partial-success`. **Mode:** inline, one coordinator (decided at batch start, §4.12.7).
**Tier:** L (Edge Function code, root `CLAUDE.md`, sync-adjacent services). **Blast radius:** `platform` (`dart run scripts/blast_radius_from_diff.dart` over the write service, the tool registry, the dispatcher, `CLAUDE.md`, the repository: `platform`).
**Landings 2 to 4** (protected days and honest results; coach matches the app; server jobs match the app) are separate plans. Nothing here is postponed to them except where section 9 names the landing that owns it.

---

## 0. What the founder ruled (2026-11-30)

1. **Remove pause.** Streaks and streak freezes are the only protection for a missed day. This reverses the 2026-09-18 spec "Paused days x streak" (`docs/architecture/business-rules.md`, `HOME-04A`).
2. **Remove Travel Mode** together with it.
3. **Delete the uncalled `copyWeek` code** and correct the free feature list: what a free user has after week 4 is the hold week.

Why pause goes (the founder's challenge, confirmed in code): `pausePlan` took 1 to 30 days, any number of times, starting as early as yesterday (`workout_schedule_write_service.dart` `pauseRange`), and a paused day never broke the streak or spent a freeze. A PRO user could keep any streak forever. Nothing on Train or Home showed a day as paused, and no route un-paused one.

## 1. Measured facts (read-only, 2026-11-30, HEAD `13bf45fe`)

- **Live data holds no such rows.** `select status, count(*) from scheduled_workouts group by status` returns only `completed` 58, `planned` 961, `rest` 531 (41 users). A text search of every `user_schedule_weeks` row for `"status": "paused"`, `"travel"`, `"moved"`, `"dropped"` (both JSON spacings) returns 0 rows. So no data change is needed, locally or in the cloud; a device that still holds such a row is covered by decision D2.
- **Callers.** `pauseRange` has one caller chain: `ToolDispatcher._executePausePlan` -> `WorkoutScheduleService.pauseRange` -> `WorkoutScheduleWriteService.pauseRange`. `activateTravelMode` / `isTravelDay` have no caller outside their own pass-throughs (`workout_schedule_service.dart`, `workout_repository.dart`). `copyWeek` has no caller outside `CurrentPlanNotifier.copyWeek` (`train_provider.dart`), which itself has none.
- **Hold week does not use `copyWeek`** (`WorkoutScheduleWriteService.holdWeek` has its own loop); it is untouched.
- The app is not in a store (root `CLAUDE.md` section 1); every account is a testing account.

## 2. Bug history (§4.1.5)

Not a defect fix, but the code removed here was hardened by two earlier batches, and their tests are the ones this plan deletes or rewrites:
- `docs/diagnoses/2026-09-18-paused-overwrite-guards-d6b9c7.md` (commit `9be64579`): paused-day guards on hotel, regenerate and template scheduling.
- `docs/diagnoses/2026-09-18-reschedule-terminal-rows-e8f4a3.md`: terminal `moved` / `dropped` rows and the split between "invisible to the streak" (`paused`, `moved`, `dropped`) and "terminal" (`moved`, `dropped`). **`moved` and `dropped` stay.** Only `paused` leaves the first set, which makes the two sets equal.
- Recurrence class: none claimed. The value-semantics sweep (§4.1.5.3) for the stored value `status: 'paused' | 'travel'` covers `lib/`, `test/`, `integration_test/`, `supabase/functions/`, `scripts/` and `docs/` (section 5).

## 3. Decisions

- **D1. The two statuses stop existing.** No writer produces `paused` or `travel`; no reader names them.
- **D2. A leftover row is a row with an unknown status.** A row that still carries `status: 'paused'` or `'travel'` (possible only on a test device; none in the cloud) gets what every reader already does with a status it does not know, and no reader names the two words:
  - streak walk and rank completion rate: a past workout row that is not `completed` is a missed day (a freeze is spent, or the chain ends);
  - Train list and the Home Today card (`getScheduleForDate`): shown, pending, startable and completable (`markCompleted` does not look at the old status);
  - Home week strip (`weekly_calendar.dart`, `home_provider.dart`): these require `status == 'planned'` for the planned mark, so a current or future cell renders as it already did for `paused` before this change (no dot); a PAST leftover row shows as missed in the strip widget (`isMissed` is past + not completed + a training day, as it already was for `paused`), and the provider's weekly counter does not count it (corrected at the B-pass, seat A3 finding 3);
  - day swap: `DaySwapRules.lockOf` returns `DaySwapRefusal.noRow` (`movableStatuses` is `{planned, rest}`), so the day cannot be swapped;
  - coach "log workout" and "swap exercise" sheets: refused (they accept `planned` only). This is the one place a leftover `paused` row behaves worse than before; accepted because the measured count is 0;
  - day-of-week stats and adherence (`classifyScheduleDay`, once `_excludedStatuses` loses the two words): a pending day; `lapseFacts` (`workout_schedule_read_service.dart:2397-2411`): a missed day; the server's 9 pm `workout-window-closing` push: a due day.
  Status is a plain string everywhere (no enum parse, no `firstWhere`), so no reader throws on an unknown value.
  No heal migrator: the measured count is 0 and a migrator would keep the two words in the code.
- **D3. Two names, one content.** `WorkoutScheduleReadService.invisibleScheduleStatuses` becomes the literal `{'moved', 'dropped'}`, the same content as `terminalScheduleStatuses`. Both stay as LITERAL sets (the Deno parity test `workout_statuses_test.ts` parses the `invisibleScheduleStatuses = {...}` literal out of the Dart source, and other source pins read the terminal literal), and the new Dart test asserts the two sets are equal, so they cannot drift apart unseen. Callers of `isInvisibleToStreak`: the streak walk (`workout_repository.dart` `_calculateStreak`), `completionRateOverWindow` (`:686`) and `workout_schedule_read_service.dart:2408`. Callers of `isTerminalScheduleRow` (display, tool guards, planners) see no change, so the phase-unlock maths the "C1 regression" comment protects is untouched (`phase_adherence_rate_test.dart` keeps its "counts to total, not done" case, reworded for an unknown status).
- **D4. No kill switch.** §4.6 asks for a gate on AI-prompt and sync changes so the old path stays reachable; here the old path is the feature being removed, so a gate would keep it alive against the ruling. Rollback is a revert of the merge plus a redeploy of the previous Edge Function payloads (kept under `backups/edge_function_payloads/`).
- **D5. The "never say ... paused" word lists stay.** `_shared/write_claim_prompt.ts` (`WRITE_CLAIM_RULE`, `MEDIA_WRITE_CLAIM_RULE`) and `_shared/write_claim_detector.ts` list "paused" among words the coach must not claim. That is still right once the tool is gone (the coach can pause nothing), and both texts are byte-pinned by golden tests. Untouched.
- **D6. Hotel workout stays.** `generateHotelWorkout` ("Travel workout" in the compass sheet) is a workout builder, not Travel Mode. Its paused-day guard goes (section 4.1); its overwrite of `moved` rows is Landing 2.
- **D7. An unknown `pause_plan` intent** can only come from the minutes between the merge and the server deploy on the web build (pending cards live in memory, not on disk). The card's `default:` arms already render it (title from the type, a generic confirm line); confirming reaches the dispatcher's `default:` arm, whose text today is the developer string `Unknown tool intent type: <type>`, shown to the user in a snackbar. That arm's text becomes "That action is not available any more.", and because the arm has no telemetry today, it gains `ErrorTelemetry.logEvent('tool_dispatch_unknown_type', ...)` carrying the type, so an unknown type stays visible to us; no test pins the old string (`grep -rn "Unknown tool intent type" lib test`: one hit, the source).

## 4. Changes, by unit

Line numbers are for orientation at `13bf45fe`; symbols are the anchor.

### 4.1 Unit A: pause, app side

| File | Change |
|---|---|
| `lib/core/services/workout_schedule_write_service.dart` | Delete `PausePlanException`, `pauseRange` and the header-comment line naming it. |
| `lib/core/services/workout_schedule_service.dart` | Delete the `PausePlanException` re-export and the `pauseRange` pass-through; header comment. |
| `lib/core/services/service_providers.dart` | Doc comment: drop `pauseRange` and `copyWeek`. |
| `lib/core/services/workout_schedule_read_service.dart` | D3; rewrite the doc comments around `invisibleScheduleStatuses` / `terminalScheduleStatuses` / `getScheduleForDate` / `getScheduleRowForDate` and the `:2373` list. |
| `lib/features/train/repositories/workout_repository.dart` | Doc comments at the two static delegates; the streak walk comment "paused/moved/dropped". |
| `lib/core/utils/schedule_day_eligibility.dart` | `_excludedStatuses` becomes `{'rest', 'moved', 'dropped'}`; doc table. |
| `lib/core/services/day_swap/day_swap_result.dart`, `day_swap_rules.dart`, `day_swap_copy.dart` | Remove `DaySwapRefusal.paused` and its label, token, sentence; `lockOf` / `rescueLockOf` lose the `paused` arm; the footer copy `DONE, STARTED, PAUSED AND PAST DAYS STAY PUT` loses `PAUSED` (two strings). |
| `lib/core/services/template_service.dart` | Remove the paused-day rejection in `assignTemplateToDate` and `AssignTemplateRejectionReason.alreadyPaused`. |
| `lib/core/services/l2_custom_append_repair_migrator.dart` | `_strippableStatuses` becomes `{'planned'}`; header comment. |
| `lib/features/ai_coach/services/tool_dispatcher.dart` | D7 default-arm text. Delete the `pause_plan` case, `_executePausePlan`, `_pausePlanErrorMessage`, the `pause_plan_planner` import; the reschedule destination guard keeps `completed` only (`:894`); hotel (`:1091`) and regenerate (`:1228`) concurrent-edit nets keep `completed` only; the template-rejection mapping for `alreadyPaused` (`:1755-1761`) and, if that mapping was its only reader, the `assignResult` binding at `:1752` (a bare `await`; otherwise `unused_local_variable`); comments at `:333`. |
| `lib/features/ai_coach/services/pause_plan_planner.dart`, `widgets/diff_preview/pause_plan_diff.dart` | Delete both files. |
| `lib/features/ai_coach/screens/ai_coach/destructive_intent.dart`, `screen.dart` | Remove the `pause_plan` case and the import. |
| `lib/features/ai_coach/widgets/tool_confirm_card.dart` | Remove the three `pause_plan` cases (label, icon, executed message). |
| `lib/features/ai_coach/widgets/compass_tools_sheet.dart` | Remove the `/PAUSE` command row. |
| `lib/features/ai_coach/widgets/swap_exercise_coach_sheet.dart`, `log_workout_sheet.dart` | The guard `status != 'planned' && status != 'paused'` becomes `status != 'planned'`; comments. |
| `lib/features/ai_coach/services/reschedule_week_planner.dart` | The keep arm and the second-pass skip keep `completed` (and terminal rows) only; doc comments. |
| `lib/features/ai_coach/services/injury_swap_planner.dart`, `lib/features/train/services/coach_day_completion.dart`, `lib/features/ai_coach/models/tool_intent.dart` | Comments only. |

### 4.2 Unit B: pause, server side

| File | Change |
|---|---|
| `supabase/functions/_shared/tools/plan/pausePlan.ts`, `tools/__tests__/pausePlan_test.ts` | Delete. |
| `_shared/tools/plan/index.ts`, `_shared/tools/registry.ts` | Remove the export, the import and the registration. `ALL_TOOLS` 22 -> 21; PRO 12 -> 11; the legacy set a client without capabilities sees 20 -> 19. |
| `_shared/tools/workout/rescheduleWeek.ts`, `swapExercise.ts`, `logSet.ts` | `selectionHints` lose the `pausePlan` mention (`logSet.ts:30` says "pause" in prose; reworded). |
| `_shared/captain_manual.ts` | `:88` "asks about giving up, switching goals, or pausing" keeps its meaning without the tool (reworded "or taking a break"); the multi-intent example at `:448-451` ("Mark today as rest" -> `pausePlan`) is replaced by: there is no tool for this; say the day stays on the plan, that a Streak Freeze in reserve is used automatically for a missed scheduled day (never promise one: read `streak_freezes_available` from the snapshot), and offer `swapWorkoutDays` to move it. Hold-week and food-type passages untouched. |
| `_shared/rank_engine.ts` | `completionRateOverWindow` skip set becomes `rest`, `moved`, `dropped`; comments. |
| `_shared/workout_statuses.ts`, `_shared/workout_statuses_test.ts` | `NON_WORKOUT_STATUSES` loses `"paused"`; parity comment. The Deno parity test's `assert(client.size >= 3)` becomes `>= 2` (its parser of the Dart literal keeps working, D3). |
| `workout-window-closing/index.ts` | The `not in` filter becomes `(completed,skipped,rest)`; comment. (Adding `moved` / `dropped` there is Landing 4.) |
| `_shared/tools/progress/getProgressSummary.ts` | Comment at `:59`. |

Deploy set = every function whose bundle changes (by import, `grep -rln "rank_engine\|workout_statuses\|captain_manual" supabase/functions`): `ai-proxy` (registry, manual, tools, `getPromotionStatus`, `getProgressSummary`), `weekly-report` (manual), `evaluate-rank-promotions`, `future-prediction`, `proactive-coach-promotion` (`rank_engine.ts`), `workout-window-closing` (its own filter). Six functions. With no `paused` row live, five of them behave identically before and after; only `ai-proxy` changes what a user can see.

### 4.3 Unit C: Travel Mode

| File | Change |
|---|---|
| `lib/core/services/swap_service.dart` | Delete `activateTravelMode`, `isTravelDay`, the section header and the file-header line, plus what only they used: the consts `_travelStartKey` / `_travelEndKey` (`:172-173`) and `import 'migrated_key.dart'` (`:29`) if nothing else in the file uses it (else `unused_field` / `unused_import`). The stored keys `travel_start` / `travel_end` keep their line in `user_config_migrator.dart:89` and its test (`test/safety/config_to_user_migration_test.dart:140-141`): that list is a one-time record of which old config keys move to the user box, the keys have no reader after this change, and editing a shipped migrator buys nothing. |
| `lib/core/services/workout_schedule_service.dart`, `lib/features/train/repositories/workout_repository.dart` | Delete the two pass-throughs each; `workout_repository.dart` streak walk loses `if (status == 'travel') continue;`. |
| `lib/core/services/workout_schedule_read_service.dart` | `:2407` `status == 'travel' || status == 'completed'` keeps `completed`. |
| `lib/core/services/day_swap/*` | Remove `DaySwapRefusal.travel` with its label, token, sentence and the `lockOf` arm. |
| `lib/features/home/providers/home_provider.dart`, `widgets/weekly_calendar.dart` | Remove `CalendarDayStatus.travel` (`home_provider.dart:39-53`), its mapping (`:114`) and the calendar's travel rendering branch with its now-unused `isTravel` parameter. |
| `lib/features/ai_coach/services/ai_snapshot_builder.dart` | `_getThisWeekWorkouts` no longer excludes `travel` rows (`:800-804`). |
| `lib/core/utils/schedule_day_eligibility.dart` | Covered in 4.1. |

### 4.4 Unit D: copy week

Delete `WorkoutScheduleWriteService.copyWeek` (and its private helpers if any become unused), the `WorkoutScheduleService.copyWeek` pass-through, `CurrentPlanNotifier.copyWeek`; header comments in the two services, `service_providers.dart` and `scripts/check_workout_schedule_split.dart`.

### 4.5 Unit E: rules, registry, records

- `docs/architecture/business-rules.md`: line 14 becomes "Workout template builder; after week 4, one more week of Phase 1 at a time (hold week)". The "Paused days x streak" section is replaced by a short dated note: removed 2026-11-30 by founder ruling, what replaced it (freezes), and that `moved` / `dropped` stay invisible to the streak.
- `docs/architecture/functionality-flow.md`: `HOME-04A` rewritten for `moved` / `dropped` only; `TRAIN-18` loses copy week, `activateTravelMode`.
- Root `CLAUDE.md` section 3 Train row: "templates, copy week" -> "templates, hold week". `docs/architecture/hooks.md:622` (the kept pre-shortening copy of that table) gets the same word change.
- `docs/architecture/ai.md` (`:26`, `:28`, `:40` the legacy/capability counts, `:54` the Plan-family table), `docs/architecture/ai-coach-detail.md:118-123`, `lib/features/ai_coach/CLAUDE.md` (the count sentence, the tool-dispatch allowlist at `:63`, the test line at `:102`): tool counts 22 -> 21 (FREE 10 / PRO 11; 19 legacy) and no `pausePlan`. `docs/naming_conventions.md:366` is read and corrected if it names a removed symbol. `docs/adr/0012` and `docs/audit/open_issues.md` history lines are records and stay.
- `lib/features/ai_coach/CLAUDE.md:63` also says "the 5 plan-edit tools": 4, and the list loses `pausePlan`.
- **Registry line ranges.** `scripts/check_sot_registry_parity.dart` fails a symbol outside its cited `line_range`, and this plan shrinks files that dozens of ranged entries cite (`tool_dispatcher.dart`, `workout_schedule_write_service.dart`, `swap_service.dart`, `workout_repository.dart`, `home_provider.dart`, `day_swap/*`, `template_service.dart`). After the LAST code edit every ranged entry for a touched file is recomputed from its anchor symbol (not by a hand offset) and the parity gate is run.
- `docs/architecture/sync.md:612`, `docs/sot_registry.yaml` (every entry naming `pauseRange`, `pause_plan_planner.dart`, `pause_plan_diff.dart`, `activateTravelMode`, `isTravelDay`, `copyWeek`, the `paused` / `travel` semantics; forbidden-pattern regexes lose the removed names).
- New `docs/adr/0023-pause-and-travel-mode-removed.md` (supersedes the 2026-09-18 spec; records the abuse path and the measured zero rows).
- `docs/audit/open_issues.md`: OI-538 notes Landing 1; OI-536 untouched.

## 5. Value-semantics sweep (§4.1.5.3)

Before coding, and again after the last edit, these must return only the allowlisted lines:
Scope of both: PRODUCT files only, that is `lib/**/*.dart`, `scripts/*.dart`, and `supabase/functions/**/*.ts` minus test files (`*_test.ts`, `*.test.ts`, `__tests__/`, `testdata/`). Tests are checked by the compiler and CI, and several of them must name the removed words to assert their absence.
- `['"]paused['"]|['"]travel['"]` -> allowlist, exactly two files: `lib/features/nutrition/widgets/diet_strategy_section.dart` (a comment about a paused DIET strategy) and `supabase/functions/_shared/write_claim_detector.ts` (the never-say word list, D5). (`write_claim_prompt.ts` holds the word inside a longer string and the RevenueCat files do not match the quoted-word pattern, so neither needs an entry.)
- `pausePlan|pause_plan|pauseRange|PausePlan|activateTravelMode|isTravelDay|copyWeek|alreadyPaused|DaySwapRefusal\.(paused|travel)|CalendarDayStatus\.travel` -> no hit at all.

## 6. Tests

**Deleted** (they pin the removed feature): `test/contracts/pause_range_routes_through_write_service_test.dart`, `supabase/functions/_shared/tools/__tests__/pausePlan_test.ts`.

**Replaced:** `test/contracts/streak_paused_day_not_missed_test.dart` -> `test/contracts/streak_terminal_rows_invisible_test.dart`. The old file also pins rules that stay true, and they move over unchanged in meaning: a `moved` and a `dropped` row are invisible to the walk; a genuinely missed day with no freeze breaks the chain; the consuming variant spends a freeze. Its paused cases are replaced by new test 1 below. `HOME-04A`'s "Verify:" line and `business-rules.md` point at the new file.

**Edited** (each keeps its other assertions; only the pause / travel / copy-week cases change): `test/ai_coach/dispatch_reschedule_pause_test.dart` (the reschedule half stays; renamed if it ends pause-free), `coach_memory_injury_append_mutex_test.dart` (the `PausePlanException` source pin goes), `test/services/day_swap/day_swap_rules_test.dart`, `test/services/day_swap/day_swap_copy_test.dart` (`:92-93` pins the footer string with `PAUSED`), `tool_dispatcher_telemetry_gaps_test.dart`, `day_of_week_completion_writer_to_reader_test.dart`, `workout_schedule_split_invariant_test.dart`, `workout_schedule_service_uses_write_service_test.dart`, `oi189_plan_end_bound_behavioral_test.dart`, `l2_custom_append_repair_migrator_test.dart`, `test/workout_write_service/mark_completed_test.dart`, `test/widgets/compass_redesign_test.dart`, `terminal_row_display_read_path_test.dart`, `template_scheduling_behavioral_test.dart`, `coach_regen_phase_stamp_behavioral_test.dart`, `ai_snapshot_week_lookahead_day_swap_writer_to_reader_test.dart`, `ai_snapshot_builder_only_test.dart`, `phase_adherence_rate_test.dart`, `derive_only_tool_surface_test.dart` (21 tools; `pausePlan` joins the removed-and-absent list), `coach_day_completion_behavioral_test.dart`, `coach_completion_counts_behavioral_test.dart`, `test/ai_coach/multi_intent_dispatch_test.dart`, `test/contracts/get_progress_summary_math_test.dart` (its loop over the literals of `workout_statuses.ts` loses `"paused"`), `reschedule_week_terminal_row_test.dart` if it names the removed symbols; Deno `_shared/rank_engine_terminal_status_test.ts`, `tools/__tests__/registry_completion_tile_test.ts` (the `PRO_TODAY` list at `:34`, the title "20 PRO / 9 free" at `:55`, and the counts at `:63`, `:70`, `:79`: each PRO or total figure drops by one, free figures stay), `workout_statuses_test.ts` (4.2), any registry-count test. `workout_schedule_split_invariant_test.dart:45-47` keeps only the `holdWeek` containment, and its `:58` `contains('activateTravelMode')` goes. `write_claim_detector_test.ts` is expected to need no change (D5).
Before any edit: `grep -rn "<old literal>" test/` for every string moved or deleted (§4.9 source-grep pitfall), docs included.

**New cases** (1 and 2 live in `streak_terminal_rows_invisible_test.dart` with that file's existing harness, `seedAnchor(20)` and the `progress` seeds, where `freezeStamp` is null so no cutoff or horizon applies; 3 to 5 in the new `test/contracts/pause_travel_copy_week_removed_test.dart`, file-level `library;`, no subprocess):
1. *Behavioural, streak.* Seed: today's row absent, YESTERDAY a workout row with `status: 'paused'`, the day before `completed`, 0 freezes. `currentStreak()` is 0 (before this change: 1, the paused day was skipped and the completed day counted). Same seed with `status: 'travel'`: 0. With 1 freeze and `consumeMissedDayIfFreezeAvailable()`: the streak is 1, `streak_freezes_available` goes 1 -> 0 and yesterday's date is in `streak_freeze_used_dates`.
2. *Behavioural, rank rate.* In the harness of `test/workout_repository/completion_rate_over_window_test.dart`: one past `paused` workout row plus one `completed` row gives 0.5 (before: 1.0).
3. *Behavioural, dispatcher.* `ToolDispatcher.instance.execute` (the `_refProvider` pattern of `coach_regen_phase_stamp_behavioral_test.dart`) with a `pause_plan` intent carrying a VALID payload (`start_date` today, `days` 1) over a seeded planned row: the result is a failure with the D7 text, and the row is byte-identical. The default arm returns before any `ref` use.
4. *Behavioural, day swap.* `DaySwapRules.lockOf` on a future workout row with `status: 'paused'` (and one with `'travel'`) returns `DaySwapRefusal.noRow` (D2: an unknown status is not movable), never a pause or travel refusal (those values no longer exist).
4b. *Set equality.* `invisibleScheduleStatuses` equals `terminalScheduleStatuses` equals `{moved, dropped}` (D3).
5. *Source bans (presence only, stated as such).* The two greps of section 5 with their allowlists, run from Dart over the tree.
Test 1 seeds YESTERDAY (the walk skips `i == 0`, today). Test 3 is green both before and after a bare case deletion only if the case is restored it goes red, which is its job as a mutation target; it is not counted as proof of anything else.
**New Deno:** in `rank_engine_terminal_status_test.ts`, a `paused` row counts as due and not done; a registry test asserts 21 tools and no `pausePlan` name.

Test 4 adds little on its own (`day_swap_rules_test.dart:155-160` already pins that an unknown status gives `noRow`); it is kept as the named record of D2 and is not counted as independent proof.

**Mutation plan (rule 21), each run and counted:** (m6) restore a `case 'pause_plan':` arm that returns success -> test 3 red; (m1) put `'paused'` back into `invisibleScheduleStatuses` -> test 1 and 2 red; (m2) restore `if (status == 'travel') continue;` in the streak walk -> test 1 red; (m3) restore the `paused` arm of `lockOf` with a stand-in value -> test 4 red or a compile error (a compile error is not counted as proof; then the mutant is re-shaped to compile); (m4) put `row.status === 'paused'` back into `rank_engine.ts` -> the Deno case red; (m5) re-register a stub tool named `pausePlan` -> the registry test red. Each mutation is confirmed applied with `grep -c` first.

## 7. Gates and order of work

0. The commit type is `refactor` (a founder-ruled removal, not a defect fix), so rule 22's diagnose-doc does not apply; the record of why is ADR-0023 and OI-538. `docs/plan-reviews/coach-partial-success.md` is written before the first commit (`review_rounds`, `ground_truth_verified: true`, `verdict: converged`) and gains `bpass: accepted` with its review path once the B-pass is accepted.
1. Sweep (section 5, "before"), then units A, B, C, D, E in that order, tests alongside.
2. `flutter analyze --no-fatal-infos` (whole project), targeted tests under `TZ=Asia/Kolkata`, `deno check --node-modules-dir=none` on every touched function, `deno test --no-check --allow-all --node-modules-dir=none supabase/functions/`, the pre-commit gate loop (`check_ai_tool_dispatcher_coverage.dart`, `check_workout_schedule_split.dart`, SoT gates, nested-CLAUDE.md content gate, context-artifact budget).
3. Commit via `scripts/safe_commit.sh`. A second commit adds `docs/audit/coach-parity-l1-removals.closure.yaml` (units A to E, each `closed_in_commit` with the first commit's hash; §4.2, five units). The six deploys and the live check are entries of the initiative's closing ledger (board task "Every audit finding accounted for"), because they are not terminal when this PR is committed. Historical records that cite the deleted test paths (`docs/diagnoses/2026-07-03-pauserange-sync-bypass-f3b2e8.md`, `2026-09-18-streak-paused-day-invisible-c1a9d4.md`, `docs/audit/audit-fixwave-2026-07-02.closure.yaml`) are not rewritten; the gate loop decides whether any validator resolves those paths, and if one does, the record gets a dated "test deleted with the feature, see ADR-0023" line, never a fake path.
4. Open the PR, `sh scripts/land_pr.sh <pr> --ci-only`; on `ci-green` the B-pass (`/code-review`), folds, then `sh scripts/land_pr.sh <pr>`.
5. After the merge, from an up-to-date `main`: deploy the six functions of 4.2 (`emit_payload.js` + `deploy_via_api.js`, previous payloads kept), boot-verify each, and check live that the coach's tool list no longer offers `pausePlan` (one real chat turn on a test account: "pause my plan for 3 days" yields no pause card).

**Order between the app and the server.** Old app + new server: the tool is never offered, nothing changes. New app + old server (the minutes between merge and deploy on the web build): the model may still emit `pause_plan`; D7 turns it into a failed card. So the deploy follows the merge directly.

## 8. Risks

- **A source-grep contract in a file not listed here** breaks on a moved literal: mitigated by the grep in section 6 and the full CI run.
- **Tool-count pins** (Dart, Deno, docs, the dispatcher-coverage gate) disagree after the change: all found by `grep -rn "22" ` scoped to tool-count sentences and by the gates.
- **Day-swap copy change** (`PAUSED` leaves the footer): a widget or golden test may pin the string; found by the grep.
- **Docs pinned by tests** (`functionality-flow.md`, nested `CLAUDE.md` content gate): edits keep the rule ids (`HOME-04A`, `TRAIN-18`).

## 9. Owned by later landings (tracked on the board, not dropped)

- Rebuilds and template scheduling overwriting `moved` rows; previews and result messages; OI-536: **Landing 2**.
- The coach's instructions, snapshot and lookup tools: **Landing 3**.
- `workout-window-closing` treating `moved` / `dropped` rows as due; `streak-guardian` on rest days: **Landing 4**.

## 10. Review dispositions

**Round 1 (context-blind Sonnet reviewer, 2026-11-30): NOT CONVERGED, 3 P1, 7 P2, 3 P3. Each claim re-read by the coordinator before folding.**
- R1-1 (P1) D3 as an alias breaks the Deno parser of the Dart literal (`workout_statuses_test.ts:18`, `client.size >= 3`): **folded**, D3 keeps two literals plus an equality test; 4.2 names the `>= 2` edit.
- R1-2 (P1) `get_progress_summary_math_test.dart:53` pins `"paused"` in `workout_statuses.ts`: **folded**, section 6.
- R1-3 (P1) D2 "ordinary day" was false at the week strip, day swap and the two coach sheets: **folded**, D2 rewritten reader by reader; test 4 now expects `noRow`.
- R1-4 (P2) second `isInvisibleToStreak` caller unnamed: **folded**, D3.
- R1-5 (P2) the old card's failure text is a developer string: **folded**, D7 changes the default arm's text.
- R1-6 (P2) count pins and doc lines missing (`ai.md:40,54`, `ai_coach/CLAUDE.md:63`, `registry_completion_tile_test.ts:34`): **folded**, 4.5 and section 6.
- R1-7 (P2) other manual and tool-text mentions: checked, no further change (`:363` travel coaching text and `generateHotelWorkout` stay, D6; the golden `testdata` holds only the D5 word list).
- R1-8 (P2) deploy set not named: **folded**, 4.2 (six functions).
- R1-9 (P2) deleted tests cited by historical records; `workout_schedule_split_invariant_test.dart:45-47`: **folded**, section 6 and step 3 of section 7.
- R1-10 (P2) `naming_conventions.md:366` unread: **folded**, 4.5.
- R1-11 (P3) mutation notes (m3 compile error, test 1 not today, test 3's limit): **folded**, section 6.
- R1-12 (P3) closure ledger: **folded**, section 7 step 3.
- R1-13, R1-14 (P3) D4 justified; the L2 migrator note harmless: no change.

**Round 2 (a fresh context-blind Sonnet reviewer on v2, 2026-11-30): NOT CONVERGED on three mechanical P1s (two analyzer warnings and one unlisted test pin, each of which the gate loop would also have stopped), 11 P2, 2 P3. It confirmed R1-1 to R1-4, R1-7, R1-8, R1-10 to R1-12 as correctly applied and found R1-5, R1-6, R1-9 partly applied.**
- R2-1 (P1) `swap_service.dart` orphans (`_travelStartKey`, `_travelEndKey`, the `migrated_key.dart` import) and the stored keys: **folded**, 4.3 (consts and import go; the migrator's key list stays, with the reason).
- R2-2 (P1) `assignResult` becomes unused: **folded**, 4.1.
- R2-3 (P1) `day_swap_copy_test.dart:92-93`: **folded**, section 6.
- R2-4 (P2) deleting the streak test lost live coverage: **folded**, the file is replaced, not deleted; `HOME-04A` repointed.
- R2-5 (P2) seeds for tests 1 and 2: **folded**, section 6.
- R2-6 (P2) test 4 is not independent proof: **folded**, stated.
- R2-7 (P2) test 3 needs a valid payload and its own mutant: **folded** (m6).
- R2-8 (P2) the sweep allowlists were wrong: **folded**, section 5 rewritten (product files only; two allowlisted files).
- R2-9 (P2) more count sites in `registry_completion_tile_test.ts`: **folded**.
- R2-10 (P2) `workout_schedule_split_invariant_test.dart:58`: **folded**.
- R2-11 (P2) registry line ranges: **folded**, 4.5.
- R2-12 (P2) plan-review record and commit type: **folded**, section 7 step 0.
- R2-13 (P2) the D7 fold claimed telemetry that does not exist: **folded**, D7 adds the event.
- R2-14 (P2) more D2 readers: **folded**.
- R2-15 (P3) the enum is `CalendarDayStatus`: **folded**. R2-16 (P3) `logSet.ts` prose, the manual's freeze wording, "5 plan-edit tools": **folded**.

**Round 3 (narrow, a third context-blind Sonnet reviewer on the text round 2 changed, 2026-11-30): CONVERGED. R2-1 to R2-16 each confirmed against the code; no P0, P1 or material P2; eleven P3 notes, all applied at build time:**
- the C3 comment above the removed template mapping goes with it; the quoted `'paused'` comments at `tool_dispatcher.dart:1084` and `:1229` go with their guards;
- the old streak test has no non-paused "consuming variant" case, so that behaviour is new test 1 alone (section 6's "move over unchanged" covers the moved / dropped and missed-day cases only); test 2's two rows sit on adjacent days;
- test 3 sets `ErrorTelemetry.debugOnLogEventForTests` so the new event stays off the network path;
- the server half of the ban also searches the bare word `paused` in `workout-window-closing/index.ts` (it is unquoted there);
- `registry_completion_tile_test.ts`: the assertion is at `:78` (titles at `:61`, `:68`, `:77` carry the figures too); `derive_only_tool_surface_test.dart` moves `pausePlanTool` from its kept list (`:51`) to its removed list and changes the count at `:91` and the title at `:79`;
- the registry recompute also covers inline `line:` entries and the entries for the two deleted files;
- the plan-review record carries `branch: coach-partial-success`, `review_rounds: 3`, `ground_truth_verified: true`, `verdict: converged`, `bpass: accepted` and `bpass_review:` pointing at a review file with a line-anchored `verdict: accepted`.
