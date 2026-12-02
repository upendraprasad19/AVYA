---
bug_id: 4c7e1a
date: 2026-12-01
batch: coach-parity-l4c
status: fixed
blast_radius: catastrophic
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. Seven server or app surfaces
  judged nutrition and workout completion with their own rules instead of the app's. (C1) weekly-report counted a
  day "compliant" within 90-110 % of the CURRENT daily_calories over every logged day, averaged every logged day,
  and took a target from daily_calories or a tdee fallback. (C2) The Reports card "Nutrition Compliance" was days
  logged this week / 7. (C3) morning-alert read yesterday's snapshot as today (workout name, streak), fell back to
  streakWeeks * 7 and a cached week line, and praised "nailed your calorie target" within 100 kcal. (C4)
  protein-gap-alert called a user on track at 60 % of the protein target (founder decision 4: 80 %). (C5) The coach
  tools getNutritionHistory and getProgressSummary averaged over every logged day, partial days included. (C6)
  weekly-recalc scored completion over every scheduled_workouts row of the last 28 days with no upper bound (future,
  moved, dropped and old-plan rows counted). (C7) re-engagement's cutoff was a UTC date (latent). Found at build:
  (C8) the coach tool converter dropped a ZodDefault field's own description, so the model never saw
  getNutritionHistory.aggregation's text.
concept: >
  A second derivation of what the app already decides (the initiative's class). The app judges a nutrition day in
  Nutrition History (`buildNutritionDays` + `dayStatusOf` against the target in force that day, `targetFor` over
  target_history) and scores workout completion with `completionRateOverWindow` over its schedule rows. The server
  had neither rule; each surface carried its own.
sot_registry_entry: >
  server_nutrition_on_target (new): `_shared/on_target.ts` ports the History rule; readers weekly-report
  (`nutrition_block.ts`), getNutritionHistory, getProgressSummary, morning-alert (`today_facts.ts`); the app's card
  reads the same rule (`weekOnTarget`). server_schedule_completion (new): `_shared/schedule_completion.ts` ports
  `completionRateOverWindow` over `schedule_day_rows` + `schedule_day_bounds` (migration 195); reader weekly-recalc.
  server_push_day_rules: the morning-alert `today_facts.ts` reader added.
writers:
  - { file: lib/core/services/sync/nutrition_slot_remote.dart, method: "put — the app's nutrition_logs slot rows (a cleared slot deletes the row, migration 181)", line: 347 }
  - { file: lib/core/services/sync/sync_profile.dart, method: "pushTargetHistory — user_profile.target_history via merge_target_history", line: 352 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_pushScheduleWeeks — user_schedule_weeks + the weeks manifest (read by 194/196 and the new 195)", line: 1493 }
  - { file: lib/features/train/services/workout_completion_bookkeeping.dart, method: "afterCompletion — current_streak_days / last_workout_date (morning streak line)", line: 244 }
readers:
  - { file: lib/features/nutrition/providers/nutrition_history_provider.dart, method: "dayTargetFor / weekOnTarget — the app's rule; the card reads it", line: 94 }
  - { file: lib/core/services/target_history_service.dart, method: "TargetEntry.tryParse / targetFor (ported)", line: 195 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "clampRestoredNutritionRow — the restore's clamp + rounding (ported as clampRestored)", line: 242 }
  - { file: lib/features/train/repositories/workout_repository.dart, method: "completionRateOverWindow (ported)", line: 644 }
  - { file: lib/features/profile/screens/reports_screen.dart, method: "NutritionOnTargetCard (replaces the days-logged / 7 card)", line: 943 }
  - { file: supabase/functions/_shared/on_target.ts, method: "nutritionWindow / dayStatusOf / targetFor — the port", line: 364 }
  - { file: supabase/functions/_shared/schedule_completion.ts, method: "completionRateOverWindow / loadCompletionRates / loadBounds", line: 84 }
  - { file: supabase/functions/weekly-report/nutrition_block.ts, method: "weeklyNutritionBlock — compliance, averages, target line", line: 74 }
  - { file: supabase/functions/morning-alert/today_facts.ts, method: "loadMorningFacts — today, streak, yesterday on target", line: 76 }
  - { file: supabase/functions/protein-gap-alert/message.ts, method: "proteinGapNeeded — the 80 % bar", line: 59 }
  - { file: supabase/functions/re-engagement/message.ts, method: "reengagementCutoffDate — an IST date", line: 14 }
  - { file: supabase/functions/weekly-recalc/index.ts, method: "handler — loadCompletionRates; failed users left out", line: 276 }
  - { file: supabase/functions/_shared/tools/nutrition/getNutritionHistory.ts, method: "complete-day averages, per_day status", line: 177 }
  - { file: supabase/functions/_shared/tools/progress/getProgressSummary.ts, method: "complete-day calorie average", line: 167 }
  - { file: supabase/functions/_shared/tools/zodToGemini.ts, method: "ZodDefault keeps its own description (C8)", line: 1 }
hive_key_prefix: nutrition_
hive_key_formula: "Unchanged. The server reads the cloud nutrition_logs rows the app's slot engine pushes and restores."
sync_methods: none changed.
restore_methods: none changed (the server ports the restore's clamp so its totals equal the app's).
cloud_table: nutrition_logs (read), user_profile.target_history (read), user_schedule_weeks + user_workout_plan (read through schedule_day_rows / schedule_day_bounds), user_progress (read), user_daily_snapshots (morning-alert write unchanged; skipped on a dry run).
cloud_columns: none changed.
contract_test_path: test/contracts/server_on_target_parity_test.dart
related_bugs: [85e99f, 5b8e3d, e3b9d7]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule 2026-11-30),
  not a recurrence of a fixed bug. Nearest priors: 85e99f (4a: the evening pushes moved onto the strip rule; this
  reuses its schedule reader, vetoes and streak guard for the morning push and its SQL hardening for 195), 5b8e3d
  (the coach snapshot moved onto the strip rule), e3b9d7 (a streak number quoted from a second cache). Known-good
  fix applied: port the app's rule into _shared with ONE fixture a Deno test and a Dart test (the app's own code)
  both run.
ist_handling: >
  Every day is an IST date key. weekly-report's window is the rolling 7 IST days ending today; the card's equal
  window; completion's 29 IST dates for 4 weeks (windowWeeks * 7 back through today); morning-alert's today and
  yesterday from the handler's IST clock; re-engagement's cutoff is now istDateStr(now - 3 days) (it was a UTC date).
cross_account_guard: >
  schedule_day_bounds (migration 195) is SECURITY DEFINER with search_path '' and EXECUTE for service_role only
  (REVOKE from PUBLIC, anon, authenticated; a self-check DO block aborts the migration otherwise); at most 100 user
  ids per call; every read is scoped to the ids passed. Every other read is per user id the cron or the authed tool
  already holds.
provider_invalidations: >
  weekOnTargetProvider reads NutritionRepository.loadHistoryInputs() and the target history like the History
  screen; the Reports screen rebuilds it on open.
telemetry_op_types: >
  None new on the client. Server: weekly-recalc response plan_users / schedule_read_failed and a summary line;
  morning-alert generate summary names progress / schedule / veto / nutrition read failures; would_write /
  would_send on a dry run.
forbidden_patterns_checked: >
  The bounds rpc carries a literal .limit(100) and a length check (check_unbounded_cron_reads.dart). No new Gemini
  call. No kill switch (founder rule for this plan: the payload archives in backups/edge_function_payloads are the
  rollback; the SQL function is additive). No user id or score in the repo (public repo).
proposed_fix: >
  `_shared/on_target.ts` (ports of countedRow, buildNutritionDays, dayStatusOf, isComplete, the constants,
  TargetEntry.tryParse, targetFor, the restore clamp); `weekly-report/nutrition_block.ts` (compliance = on-target
  days over complete judged days, null never 0; averages over complete days; the target line from targetFor(today)
  or "no target set"); the Reports card (`nutrition_on_target_card.dart`, "Nutrition on target", "N of M judged
  days"); morning-alert `today_facts.ts` (today from the strip with 4a's vetoes, the streak only when
  streakIsCurrent, yesterday on target only for onTarget, both fallbacks removed) with a handler seam, a strict body
  (`cron_run_body.ts` gains a `modes` option for its generate / deliver jobs) and dry runs in both modes;
  protein-gap at 0.8; the two tools on complete days; `_shared/schedule_completion.ts` + migration 195
  `schedule_day_bounds` (first / last listed row per user, the 196 hardening, a skipped_weeks / manifest_skipped
  report so a size-skipped week fails that user instead of shifting the bounds); weekly-recalc over it (users whose
  read failed are left out of the upsert, all failed = a failed run); re-engagement's IST cutoff; the converter keeps
  a ZodDefault description.
regression_test_planned: >
  test/contracts/server_on_target_parity_test.dart and test/contracts/server_completion_parity_test.dart (the app's
  own code over on_target_fixture.json / completion_fixture.json), the Deno suites _shared/on_target_test.ts,
  _shared/schedule_completion_test.ts, weekly-report/nutrition_block_test.ts, morning-alert/{today_facts,handler,
  index}_test.ts, protein-gap-alert/index_test.ts, re-engagement/message_test.ts, weekly-recalc/index_test.ts,
  _shared/cron_run_body_test.ts, _shared/tools/__tests__/{getNutritionHistory,getProgressSummary,zodToGemini}_test.ts,
  test/profile/nutrition_on_target_card_test.dart, test/contracts/schedule_day_bounds_migration_test.dart (presence),
  and the local SQL rehearsal test/sql/schedule_day_bounds_local.sh.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "Reports card replaced (nutrition_on_target_card.dart, weekOnTarget); getNutritionDaysLoggedThisWeek deleted. Widget test 14 pass; the Dart parity tests run the app's own code on both fixtures (TZ=Asia/Kolkata)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "Read only: the parity tests seed through the app's restore (Dev.pull -> slot engine) and schedule writers." }
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "New function public.schedule_day_bounds (migration 195). No table or column change; backups/live_schema_columns.json unchanged." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No row written by the new code beyond the existing weekly-recalc upsert (fewer users on a failed read) and the morning-alert snapshot upsert (skipped on a dry run)." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "Migration 195 is applied after the review rounds, with the ledger entry and the draft's deletion in the same commit (recorded in the retrospective)." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "weekly-report, morning-alert, protein-gap-alert, re-engagement, weekly-recalc and ai-proxy are redeployed from main after the merge; versions and dry runs are in the section "Deploy record" below (weekly-recalc v35, morning-alert v43, protein-gap-alert v25, re-engagement v24, weekly-report v48, ai-proxy v123)." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "morning-alert jobs 5 ({\"mode\":\"generate\"}), 16 and 17 ({\"mode\":\"deliver\"}) read 2026-12-01 (read-only cron.job); the strict body accepts them through the modes option. weekly-recalc, protein-gap-alert and re-engagement bodies unchanged." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "No policy touched; the new function is SECURITY DEFINER callable by service_role only (self-check)." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "OneSignal: morning and protein pushes change copy and gating; dry runs send nothing (handler tests assert no send, no mark, no write)." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "The app's nutrition rows, target history and week rows are judged by one rule on both sides of one fixture each." }
impact_analysis: >
  Catastrophic tier by migration 195 (SECURITY DEFINER). Six Edge Functions, _shared, one additive SQL function, one
  app card.
---

# 4c7e1a: one "on target" rule, one completion rule; the morning push reads today

## What was wrong

C1-C7 as in the symptom, with anchors in the plan (`docs/plans/2026-12-01-coach-parity-l4.md` 4c Defects). C8 was
found at build: the parity test of the tool texts failed because `zodToGemini` returned a `ZodDefault`'s inner schema
and dropped the default's own description.

## The fix

- **One nutrition rule.** `_shared/on_target.ts` ports Nutrition History: the admitted slot rows, the day totals, the
  restore's clamp and rounding (found at build: `clampRestoredNutritionRow` rounds each total and caps it at
  15000/2000/2000/2000/500; the plan's port list missed it), `dayStatusOf` (complete at 25 % of the target and 300
  kcal; on target within +-10 % calories and 90 % protein), `targetFor` over `target_history` (no target = complete
  days `logged`, never judged). One fixture in both cloud shapes; the Dart side runs the app's restore and History
  functions. Readers: weekly-report, the two coach tools, morning-alert's "yesterday", and the app's card.
- **Compliance** (decision 3) = on-target days over complete judged days; null (never 0) with no judged day or a
  failed read; "Not judged yet" in the cards.
- **One completion rule.** `_shared/schedule_completion.ts` ports `completionRateOverWindow` over the week rows;
  the box-global first / last row comes from migration 195 `schedule_day_bounds` (listed weeks only, the 196 size
  bounds, plus `skipped_weeks` / `manifest_skipped` so a size-skipped week fails that user rather than silently
  moving the bounds). weekly-recalc uses it; a user whose read failed is left out of the upsert (their stored level
  stays), and a run where every read failed ends `failed`.
- **Morning push.** `today_facts.ts`: today from the strip with 4a's vetoes ("<name>" for planned, "Rest day today"
  for rest, nothing otherwise or on a failed read); the streak only when `streakIsCurrent`; yesterday "on target"
  only for `onTarget`. The handler gained a seam, a strict body (`modes` option: `generate` / `deliver`) and dry runs
  in both modes (no snapshot upsert, no push, no mark, no Telegram).
- protein-gap at 0.8 (`proteinGapNeeded`); re-engagement's IST cutoff; the converter keeps a ZodDefault description
  (one named golden exception, `default_description_golden.ts`, so the pre-fix goldens stay byte-pinned).

## Stated divergences and residuals

- `disable_lapse_gap_policy` is a Hive-only switch; the port uses its default ON.
- Users with no listed week rows get today's no-schedule completion score.
- Cached AI weekly reports keep their old number until their next refresh.
- morning-alert's `pro_light` branch still keys off snapshot presence; `today_steps` and weight lines unchanged
  (yesterday's steps; latest weight); the PR line is 4e's.
- Logging user ids in a function's own logs is the codebase convention (10 functions); recorded, not changed.

## Mutations (rule 21)

Each mutant applied (marker confirmed), run, restored (cmp):

| Mutant | Red |
|---|---|
| converter: `return inner` (description dropped) / inner description wins | 7 / 1 |
| getProgressSummary: average over all logged days / failed target read ignored / today not in progress | 4 / 1 / 1 |
| caller: bounds skip ignored / or->and / bounds only with the lapse gap / skip report not required | 1 / 2 / 2 / 1 |
| 195 contract pin: week bound | 1 |
| weekly-recalc: rate ignored / lapse gap off / failed users written / all failed not a failure / plan users dropped | 3 / 1 / 2 / 1 / 1 |
| morning-alert: generate without facts / generate dry run ignored / deliver dry run ignored / body without modes / body refusal not failed | 1 / 1 / 1 / 3 / 1 |
| today_facts: streak without the walk / cloud completion ignored / status veto ignored / ghost ignored / veto-failed users not skipped / rest not said / schedule failure reads on / any complete day on target / failed nutrition still judged / chunk from the global min | 1 each |
| message: week-streak fallback back / snapshot workout back | 1 / 1 |
| cron_run_body modes: any string mode / no default mode / mode key always allowed | 2 / 1 / 1 |
| on_target.ts: over at exactly +10 % / protein `>` 90 % / today judged / no-target floor 0 / untargeted days counted / null share as 0 | 2 / 2 / 2 / 3 / 3 / 4 |
| schedule_completion.ts: rows after today counted / blank today a miss / pre_onboarding counted / skipped statuses counted | 1 / 1 / 1 / 1 (the first two SURVIVED first; killed by a new fixture case, a future row after a blank today, which the app's own code also passes) |
| protein-gap: `<=` 0.8 / bar 0.6 | 1 / 1 |
| re-engagement: the UTC date back | 1 |
| nutrition_block: judged against targets on a failed profile read | 1 (the targets-only variant is equivalent: `targetState` and `judged` both short-circuit on the failed read; stated) |
| getNutritionHistory: failed target read ignored / averages over zero complete days / per-day status dropped / on_target dropped / complete = logged | 1 / 1 / 3 / 2 / 2 (the zero-day averages SURVIVED first; killed by a new test, a partial-only window) |
| `weekOnTargetProvider` without its `<anon>` guard (review CI found the provider missing from `signed_out_provider_rebuild_behavioral_test.dart`; now a guarded + seeded case) | 3 (sign-out windows A, B, C) |
| Reports card M1-M6 (window, judged incl. no-target, hasTarget, null pct -> 0, zero target judges, lowProtein counted) | all red |
| SQL 195 (local docker, `test/sql/schedule_day_bounds_local.sh`): B1-B8, B10-B22 | 21 killed; B9 (days-object guard), plans ANY, GRANT stated equivalent |

## B-pass folds (three seats on `2b03e595`, all folded in this PR)

- **Seat A (bounds SQL + completion).** F1 P1: 195 read every listed week row with no count bound (`@>` over every
  owned row; one hostile manifest stalls a 100-user chunk) -> a manifest of more than 260 entries is
  `manifest_skipped`, and each listed week is found by a key lookup (a `MATERIALIZED` list of the manifest's date
  strings joined on the primary key). F2/F3: weekly-recalc's empty-run guard, its window (4) and today unpinned ->
  tests. F4: zero / negative window with a row on today -> tests. F5/F6: non-object day values of every JSON type,
  the 262144 / 524288 size boundary and `skipped_weeks` > 1 -> local cases u8, u12, u13. F7: `loadBounds` accepted a
  row for a user not asked or one user twice -> fails the chunk. F8: the app's restore keeps every key of a week row
  and the 260 bound -> stated in `_shared/schedule_completion.ts`'s header.
- **Seat B (nutrition rule).** F1: no entry-id dedupe -> `mealEntriesOfCloudRows` keeps one copy per entry id (in a
  row the last, across a date the newer `la`; a tie keeps the larger totals, stated) and fixture scenario D (the
  pre-fold port fails it). F2: carbs / fat / fiber and the averages unpinned -> both parity sides compare them. F3:
  weekly-report's failed reads -> `weeklyNutritionReadsOf`, tested. F4: unbounded range -> `MAX_JUDGED_DAYS` 3653,
  `judged_from`. F5: the Reports card said "Not judged yet" on a failed read and labelled a cached pre-4c summary "of
  judged days" -> "Not available" and "(earlier rule)". F6: protein-gap read `protein_grams` / the snapshot and a raw
  sum -> `target_history` today and the restore's entries.
- **Seat C (morning push).** F1 chunk window from the last user; F2 veto asks unpinned; F3 failed-read summary
  unpinned; F4 yesterday / `p_quarter` from the real clock (the test clock now 2031); F5 rest from the snapshot; F6
  the 56-day floor; F7 `loadDayVetoes` unwrapped -> `safely("vetoes", ...)`, a failed veto read silences every user.

### Fold mutations (rule 21; marker confirmed, restored by cmp, re-run 2026-12-02)

| Mutant | Red |
|---|---|
| Seat C: chunk from the last user / template ids null / no 56-day floor / vetoes unwrapped / summary 99 / nutrition summary / yesterday real clock / quarter real clock / rest from snapshot | 1 each (9/9) |
| Seat A code: zero-window guard / unasked user / duplicate user / window 3 / today shifted / empty-run guard | 1 each (6/6) |
| Seat A SQL (`test/sql/schedule_day_bounds_local.sh`, rewritten B3-B6, B11, new B23-B28) + seat A's `m_typeany` / `m_weekthr` / `m_skipone` | all 27 + 3 killed; the Dart pin with `2600` for `260` red |
| Seat B dedupe: first wins in a row / older wins across rows / no day pass / fiber ceiling 650 | 1 / 1 / 9 / 1 |
| weekly-report reads: failed read as empty / profile read error ignored / wiring passes `error: null` | 1 / 1 / 1 |
| getNutritionHistory: no clamp / clamp off by one | 1 / 1 |
| protein-gap: every day's rows / zero target pushes / select without entries / raw `protein_grams` target | 1 each (4/4) |
| Reports card: `readFailed` shows "Not judged yet" / `earlierRule` labelled judged | red (16 tests in the file) |

## Hermes folds (a delta seat and three hermes seats on `72000726`; record `docs/audit/2026-12-02-hermes-l4c-on-target.md`)

- **One entry id on two dates; `logged_at` fractions** (delta F1/F2, HB F1): fixture scenario E (both sides pass; an
  id reused on two dates counts on each; `.5` is newer than `.25`, no fraction is `.000`); `normLoggedAt` edge cases
  pinned (it is `nslotNormLoggedAt` line for line).
- **A target dated after today** (HB F4): the app's restore (`mergedHistories`) drops it and keeps the newest 400;
  `historyAsOf` does the same in `nutritionWindow`, weekly-report and protein-gap; fixture scenario F; the Dart parity
  test now builds the targets through `mergedHistories` (what a restore leaves on the phone).
- **protein-gap** (delta F3, HC F2): the per-user decision is one pure function, `proteinGapDecisionOf` (no target /
  on track / send with the gap; no row today = 0 g, so a user with a target who logged nothing is pushed); today is
  the shared `istDateStr()`; both pinned. Its read keeps only the four slot meal types (HA F3), as does
  morning-alert's.
- **weekly-report** (delta F4, HB F2): no profile row is "not set", never "unavailable"; 2 of 3 judged days is 67 %.
- **getNutritionHistory** (delta F5, HB F6): the log READ starts at the judged floor (an older start filled the
  10-page budget with rows never judged and cut the judged ones); the comment corrected.
- **Reports card** (HB F3): a zero target from mid-window keeps `hasTarget` true (earlier days judged).
- **morning-alert** (HC F3, delta F6): failed progress / veto reads are named in the cron row by handler tests; a
  WHOLE facts read that failed (every page, or the veto read for every user) ends the row `failed` so it pages, as
  4a's evening pushes do (a dry run stays `success`; the response is unchanged).
- **re-engagement** (HC F1): the handler's IST cutoff call and the rpc argument pinned.
- **The completion loader** (HA F1/F2): a chunk whose bounds call fails is retried one user at a time (one account
  cannot fail the other 99); at most 4 chunks in flight. (The 90 s read deadline added here was removed in round 2.)
- **Recorded, not changed:** HA F1's decompression cost was not measured (no local case stores a compressible value;
  the isolation bounds the damage to the account itself, and a stalled call holds one of the four workers until the
  deadline). HA F4: the loader's `data.length > chunk.length` check is redundant with the per-row checks (an equivalent
  mutant). HC F4 / HB F5: an app build from before this change reads a null `compliance_percent` as 0 % and prints
  "null" in the old nutrition line; every account is a testing account before the store launch, and the new build
  ships with this change.

### Hermes fold mutations (marker confirmed, restored by cmp)

| Mutant | Red |
|---|---|
| on_target: one dedupe map for every date / `padStart` | 1 / 1 |
| historyAsOf dropped in nutritionWindow / weekly-report / protein-gap | 1 / 1 / 1 |
| weekly-report: no profile row read as failed / percent `Math.floor` | 1 / 1 |
| getNutritionHistory: the read from `date_from` again | 1 |
| weekOnTarget `hasTarget` any -> every | 1 |
| morning-alert: progress count dropped / veto count 0 / always success / dry run pages / veto-all leg false | 1 / 1 / 2 / 1 / 1 |
| re-engagement: the rpc date from the UTC slice / the cutoff from the UTC slice | 1 / 1 |
| protein-gap: no row today read as the target / today from the UTC date / the meal_type filter dropped (also morning-alert's) | 1 / 1 / 1 (1) |
| completion loader: isolation fails the whole chunk / no isolation / 1 worker / unbounded workers / a failed user still scored | 1 / 2 / 1 / 1 / 2 |

## Round-2 folds (two delta seats on `2305bf3d`)

- **The read deadline is removed** (R2A F1, F2, F6, F7: four findings about one mechanism). A run the wall clock cuts
  leaves every user it did not write at the stored level (each written level is computed in full first) and its
  open cron row pages after an hour (migration 139), which is the deadline's purpose without its own failure modes.
  The worker's try / catch went with it (R2A F3): `loadScheduleDays` and `loadBounds` never throw and the rate is
  pure; a throw would reach weekly-recalc's own catch (the run fails, nothing written).
- **The per-user bounds retry stops after 3 failures in a row** (R2A F7): a failure that is not one user's (the
  function missing) costs 4 calls per chunk, not 101.
- **morning-alert's whole-read rule is per page** (R2A F4 / F5): `pageLostAWholeRead`; the run pages when every page
  lost a whole read (so a mixed run where each page lost a different read pages), and stays `success` for a partial
  failure or no users; two-page and zero-user handler tests.
- **historyAsOf** (R2B F1 / F2): filter before the cap (402 kept-able entries + 3 future: 400 kept, ending at the last
  entry on or before today), and `nutritionWindow` passes TODAY (a past window before the first target is judged
  against it, `assumed`).
- **protein-gap** (R2B F3 / F4): today's date filter and the two counters pinned (the handler has no seam); the
  gap's rounding test uses a value where `ceil` differs.
- **getNutritionHistory** (R2B F6): a log read cut by its page budget judges nothing (`logs_truncated`; statuses,
  complete days, averages and the share null; the totals stay a lower bound).
- **Recorded** (R2B F5): no dedupe by `from` in the port; every cloud writer stores one entry per `from` (read, not
  tested); stated in `parseTargetHistory`.

### Round-2 fold mutations (marker confirmed, restored by cmp)

| Mutant | Red |
|---|---|
| bounds retry: no cap / no reset after a success / cap `>` / the pool takes its chunk after the await (two workers, one chunk) | 1 / 1 / 1 / 1 |
| morning-alert: any lost page pages / no `batchNum > 0` guard / page size from all users / veto leg without its zero guard | 1 / 1 / 1 / 1 |
| historyAsOf: cap before the filter / nutritionWindow passes the window's end | 1 / 1 |
| protein-gap: the date filter to another day / the counters swapped / the gap `ceil` | 1 / 1 / 1 |
| getNutritionHistory: a cut read still judged / `targets_unavailable` from the window | 1 / 1 |

## Staged review of the round-2 commit (catastrophic tier; `docs/reviews/<hash>-review.md`)

Three P3, all folded in the same commit: `getProgressSummary` now judges nothing on a cut nutrition read, as
`getNutritionHistory` does (test; mutant red); `getNutritionHistory`'s answer carries a model-facing `note` when the
log read was cut (`LOGS_TRUNCATED_NOTE`, both aggregations; header and registry notes; two mutants red); the closure
ledger's duplicate old-builds id merged. Local full suite (`sh scripts/run_full_suite.sh`) on the staged tree before
these three folds: exit 0, 18600 tests, 6352 s.

## Deploy record (2026-12-02, from `main` `d22dedfa`, after PR #388 merged)
- Migration 195 applied 09:05:19 IST (cloud version 20261202033519); stored statement md5 = file md5.
- Deployed with `emit_payload.js --auto` + `deploy_via_api.js` (deno check first): weekly-recalc v35, morning-alert
  v43, protein-gap-alert v25, re-engagement v24, weekly-report v48 (anon boot check: not 503), ai-proxy v123.
  weekly-recalc's live bundle carries `loadCompletionRates(... 4, true)` and
  `BOUNDS_ISOLATION_MAX_CONSECUTIVE_FAILURES` (the old deadline is absent).
- Dry runs (cron auth, `dry_run: true`), 11:2x IST: morning-alert generate -> 200 `users_processed 3`, `would_write 3`,
  `errors 0`, `schedule_read_failed 0`, `nutrition_read_failed 0`; deliver -> 200 `would_send 0`.
- protein-gap-alert, re-engagement and weekly-recalc have no dry-run mode: their next real ticks are read in
  `cron_call_log` (recorded in diagnose 65d0a1, section "Live apply and deploy record", when 4d-i lands).
