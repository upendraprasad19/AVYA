---
bug_id: 4e1a7c
date: 2026-12-03
batch: coach-parity-l4e-i-a
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538 / OI-548, the coach/app one-rule initiative), not reported by a user. Every server reader of a
  personal record read it as a weight. getPRTimeline listed each PR's weight_kg and cumulative reps and a weight-only
  "best_weight_kg" and trend note; getExerciseHistory gave a weight-only best, change and "stable at 0kg" note;
  pr-detection's push said "<lift> <weight>kg", else "<n> total reps" (the cumulative reps of every set);
  i-see-you-callout said the same; future-prediction fed every flagged row into a kg trend. The app values a PR by the
  exercise's logging type (exercisePrValueOfRow: best set weight, best set reps, best set time, km or seconds for
  cardio by whether the exercise has any km, distance in km) and prints it with ExercisePR.formattedValue. Today the
  app flags only by weight, so the gap shows for bodyweight, timed and cardio lifts; 4e-i-b will flag every type, and
  every one of these readers would then have stated a wrong number (a push-up PR as "0kg", a plank as "45 total reps").
concept: >
  A second derivation of what the app already decides (the initiative's class). The fix makes every server PR number
  come from the exercise logs the APP holds after restoring the same cloud rows (the restore's own collapse, day and
  per-set join, `_shared/plateau_scan.ts` restoredExerciseLogs, shared with 4d's plateau scan), valued by a port of the
  app's rule (`_shared/pr_value.ts`), pinned by one fixture that the Deno port and the app's own restore and code run.
  No reader values a row from its own summary or set read any more.
sot_registry_entry: >
  server_pr_value (new concept): writers the app's push of the summary and set rows (_syncExerciseLogs) and its restore
  (_restoreExerciseLogs); app side exercisePrValueOfRow / loadAllExercisePRs / ExercisePR.formattedValue; server side
  _shared/pr_value.ts loadExerciseValues; readers getPRTimeline, getExerciseHistory, pr-detection, i-see-you-callout;
  behavioral_test_path test/contracts/server_pr_value_parity_test.dart. The PR concept gains pr_value.ts as a reader;
  wle_live_summary_read_contract's fields_read for the two tools refreshed.
writers:
  - { file: lib/core/services/sync/sync_workout.dart, method: "_restoreExerciseLogs — the Hive row the app holds (the port's input shape)", line: 972 }
  - { file: lib/features/train/services/exercise_pr_series.dart, method: "exercisePrValueOfRow — the app's PR value rule", line: 55 }
  - { file: lib/features/train/repositories/workout_repository.dart, method: "ExercisePR.formattedValue / loadAllExercisePRs — the text and the all-time PR", line: 72 }
readers:
  - { file: supabase/functions/_shared/pr_value.ts, method: "prValueOfRow / formatPrValue / loadExerciseValues — the port and its read", line: 1 }
  - { file: supabase/functions/_shared/tools/progress/getPRTimeline.ts, method: "handler — each PR valued, the range best, the app's PR", line: 1 }
  - { file: supabase/functions/_shared/tools/progress/getExerciseHistory.ts, method: "handler — each session valued, the window best, the app's PR", line: 1 }
  - { file: supabase/functions/pr-detection/pr_values.ts, method: "valueCelebratable / planUserPushes — the push from valued rows only", line: 1 }
  - { file: supabase/functions/i-see-you-callout/pr_moment.ts, method: "prAfterBadSleep — the first PR after a bad night that can be stated", line: 1 }
  - { file: supabase/functions/future-prediction/index.ts, method: "isLiftTrendPr — only a weighted lift's PR is a kg point", line: 16 }
hive_key_prefix: none (server only; the port reproduces the exlog_ row the restore writes).
hive_key_formula: none.
sync_methods: none changed.
restore_methods: none changed (ported, not modified).
cloud_table: none changed; reads workout_log_exercises and workout_log_sets.
cloud_columns: none changed.
contract_test_path: test/contracts/server_pr_value_parity_test.dart
related_bugs: [7b3e9d, 4b2b9e, 4c7e1a, 85e99f]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule 2026-11-30), not
  a recurrence of a fixed bug. Nearest prior: 7b3e9d (4d-ii ported the app's restore to value plateau sessions; this
  piece reuses that one restore port and widens its row with the fields the PR rule reads). Known-good fix: port the
  app's rule once, pin it with one fixture both sides run, and read every value through it.
ist_handling: >
  The workout day is the restore's: the date whose UUID v5 is the row's workout_log_id (buildDayMap, IST), else the IST
  date of completed_at, else today (istDateStr(now)). getExerciseHistory's window is istDatesEnding(weeks * 7);
  getPRTimeline's to defaults to istDateStr(); pr-detection's recency is IST yesterday / today (8 IST days in a dry run
  with mode week).
cross_account_guard: >
  Every read is .eq("user_id", <the asking or pushed user>) on both tables; the set read is further bounded by that
  user's own workout_log_ids. No write.
provider_invalidations: none (server only).
telemetry_op_types: >
  None new. pr-detection's log line and response add valued and unvalued (by cause: failed, unavailable, no_log,
  no_value) and the label of a read that failed twice (never an error message or a user id in the line).
forbidden_patterns_checked: >
  A weight fallback for a row with no value (every reader returns null or skips); "total reps" or the row's weight_kg in
  a push or callout; an all-user set read (the set read is per user and exercise); `created_at` named in
  pr-detection/index.ts (audit 2026-06-07 pin). No user id or score in the repo (public).
proposed_fix: >
  (1) plateau_scan.ts: restoredLogOf extracted (byte-identical plateau output), RestoredLog widened. (2) pr_value.ts:
  the ports and loadExerciseValues. (3) getPRTimeline / getExerciseHistory over it, with the range / window best and
  the app's all-time PR. (4) pr-detection: valued rows, then the plan, BEFORE the preference and dedup gates; a retry
  of a failed load; a dry run. (5) i-see-you-callout: the first valued PR. (6) future-prediction: weighted types only.
  (7) Two tool-text parity pairs.
regression_test_planned: >
  supabase/functions/_shared/pr_value_test.ts (fixture + branches); supabase/functions/_shared/pr_value_load_test.ts;
  test/contracts/server_pr_value_parity_test.dart; getPRTimeline_test.ts; getExerciseHistory_test.ts;
  pr-detection/pr_values_test.ts, run_mode_test.ts and index_test.ts; i-see-you-callout/pr_moment_test.ts and index_test.ts;
  future-prediction/index_test.ts; parity_text_rules_test.ts; server_text_snapshot_paths_test.dart.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "No app code changes; the app's own restore, exercisePrValueOfRow, formattedValue and loadAllExercisePRs run over the shared fixture (server_pr_value_parity_test.dart, 12 of 12 green)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "The parity test reads the exlog_ rows the sync-domain restore writes into a fresh box per case." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "Every column read is in backups/live_schema_columns.json (workout_log_exercises logging_type / duration_seconds / distance_km / is_pr / exercise_name; workout_log_sets duration_secs / distance_km / completed_at); no schema change." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "Read-only measurement 2026-12-03: the largest (user, exercise) holds 18 summary and 64 set rows (372 / 907 rows in the tables), one page each." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "Deploys after the merge (the list from deno info); recorded in the Live record." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "pr-detection (proactive_pr_detection sends body {}, accepted by readCronRunBody), i-see-you-daily, future-prediction's caller unchanged; pr-detection gains a dry run." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "Service-role reads, no table touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "OneSignal pushes keep their sender, only the PR text changes; Gemini reads the two new tool descriptions." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The parity test restores the same cloud rows the server reads through the app's own sync-domain restore." }
impact_analysis: >
  Platform tier (EF + _shared). The coach's two PR tools, the hourly PR push and the bad-sleep callout state a PR as the
  app does (kg, reps, time or km, the app's own text), and give no number when it cannot be read; the tools also give
  the app's all-time PR (Home's card). The future-prediction lift trend keeps weighted lifts only. OFF
  (DISABLE_COACH_PARITY_TEXT_RULES) restores the two descriptions, not the output shapes (as 4b-ii-b). Rollback:
  redeploy the previous payloads.
---

# A personal record is valued by the app's rule on the server (OI-538 Landing 4e-i-a)

## What was wrong
See the symptom. In one line: the server read every PR as a weight, where the app values it by the exercise's type.

## The fix
- `_shared/pr_value.ts` ports the app's PR value rule (the best-per-set reads, `aggregateDistanceKm`,
  `cardioExercisesWithKm`, `exercisePrValueOfRow`, `exercisePrRowReplaces`, `loadAllExercisePRs` for one name,
  `formattedValue`, `formatSetDuration`, `formatDistance`). One fixture (`testdata/pr_value_fixture.json`, 11 cases,
  expectations written by hand in `gen_pr_value_fixture.py`) is run by the port and by the app's own restore and code.
- `loadExerciseValues` reads ONE exercise's summary rows over all history (`completed_at >= 2020-01-01`, the app's
  restore bound) and their set rows (by the DISTINCT `workout_log_id`s, chunks of 100, at most 4 in flight), restores
  them with the app's collapse (`restoredExerciseLogs`, whose per-row body is now `restoredLogOf`) and values every log.
  A cut or failed read gives no value, never a fallback.
- `getPRTimeline`: each PR `{date, value, unit, text, sets}`; the best of every PR in range; the app's all-time PR.
- `getExerciseHistory`: each session gains `value / unit / text`; the best of every session in the window; the app's PR;
  the weight fields only for a weighted lift.
- `pr-detection`: each celebratable PR valued (`pr_values.ts`), the push planned from valued rows only, before the
  preference and dedup gates (a user with nothing valued spends no slot); a failed load retried once; a dry run.
- `i-see-you-callout`: the first recent PR with a value; none, no moment.
- `future-prediction`: only a weighted lift's PR is a kg trend point.

## Design change during review
Round 1 (two seats, two P1) found that a read without `exercise_name` made every cardio exercise read as seconds, and
that valuing a flagged cardio row by its own distance gave seconds where the app gives null. Both came from readers
valuing rows from their own reads. Round 2 is a redesign: one loader restores the exercise's whole history the way
the app does and every reader takes its values from there. Round 2 converged on both seats; its P2 / P3 findings are
folded in the plan's "Round-2 folds" block.

## Stated
- The reads match the exercise by `ilike` on the escaped name, which is case-insensitive and exact. The app keys
  `trim().toLowerCase()` of `exercise_name`. A stored name with outer spaces or a `*` is therefore not found, and a
  legacy row whose `exercise_name` differs from its `exercise_id` is outside the read.
- The server values what the push stored. A row still held only on the device that logged it (the push clamps reps and
  set durations) can read differently there. A multi-set reps or timed row whose set rows were never pushed is null, as
  on a restored device.
- The tools now use the app's collapse instead of `liveSummaryRows`. The two pick the same row except between two live
  rows whose `exercise_id` differs only by case, where the app's choice is now used. A flagged log with an unreadable
  `completed_at` resolves to today, as in the app's restore.
- The app's all-time PR compares raw values across units, as the app does. Within one exercise the unit is the same,
  except when a cardio name is also logged as another type.
- `pr-detection`'s hourly windows are disjoint. A PR left unvalued at its tick (its load failed twice, or its set rows
  were not pushed yet) is never announced later. It is counted by cause in the response and the log line.
- `future-prediction` keeps the summary's `weight_kg`, which is the writer's max weight and equal to the app's
  `bestPerSetWeight`. It is a forecast input, never a number shown.
- `DISABLE_COACH_PARITY_TEXT_RULES=true` restores the two descriptions, not the output shapes.
- A load that RETURNS unavailable values (a failed or cut set read inside `loadExerciseValues`) is not retried by
  `pr-detection`; only a load that throws is (spec F-R2: a cut read repeats deterministically). It is counted
  `unavailable`.
- The callout now walks every recent PR for one after a night under 6 hours that can be valued. Before, the first
  valued PR decided alone, so a PR after a good night hid a later one after a bad night. A sleep row whose
  `duration_hrs` is null is no log (it used to read as "0.0h").
- The name key is `trim().toLowerCase()` in both languages. Dart's `trim` also strips U+0085 and a few letters lower
  differently; only exotic names are affected.

## Mutations
35 mutants were run, each confirmed applied and each red by an assertion:
- 34 by the harness over `pr_value_test`, `pr_value_load_test`, `plateau_scan_test`, the two tool tests,
  `pr-detection/`, `i-see-you-callout/` and `recent_prs_test`.
- `m_title_handler` is red only by the source-order pin, which is presence only.
- The future-prediction type filter is run separately, with `Deno.serve` / `Deno.listen` stubbed in a scratch runner,
  because this VPS holds port 8000. It is red with 2 failures.

The harness mutants:
- **The single-set gates:** reps and duration `<= 1` changed to `< 1`. Count `??` changed to `||`.
- **`intOrNull`:** returning 0 instead of null.
- **Distance:** the positive-only km sum; the 0.001 rounding.
- **`cardioHasKm`:** forced true; forced false.
- **Type branches:** `bodyweight_reps`, `timed`, and the default arm.
- **Weight:** the top-level weight fallback.
- **Text format:** `toFixed(1)` changed to `toFixed(0)`; the `secs >= 60` gate; the `< 1000` metre gate; the trailing
  `.0` strip.
- **Tie rules:** the tie reversed; the resolved-day tie.
- **The set read:** a cut set read ignored; a failed set read ignored; chunking by the summaries' primary keys;
  reading one chunk only; the `completed_at >= 2020` bound dropped.
- **The restore:** the restore's `written` rule.
- **The two tools:** `getPRTimeline`'s best over the 50 listed only; `getExerciseHistory`'s best over flagged only;
  the weight fields kept for any type.
- **`pr-detection`:** the retry; the `no_value` skip; the plan's one-PR title; the handler's title from the plan.
- **`i-see-you-callout`:** stopping at the first PR; rethrowing a failed load.
- **Recency:** `recentLivePrs`' default window widened to 3 days.

## B-pass (seats A and B, on 4e2f847c, CI green)
No P0 or P1. Every finding was folded in the fix commit:
- **A1, A2 (P2):** the set read's distinct ids and its `completed_at >= 2020` bound had no test. Two load tests now pin
  them; each mutant is red.
- **A3 (P2):** the restored row's `is_pr`, `created_at` and `set_number` were unpinned. The fixture now carries
  `expect.meta`, derived from each log's winning summary; case I names its winner by hand. Both the Deno test and the
  app's restore must match it. The `created_at: ""` mutant reddens 11 tests, `is_pr: false` reddens 1.
- **A5 (P3):** the asked name is trimmed before the `ilike` (test).
- **A6 (P3):** a set chunk that throws stops the other workers from starting more. The test fails chunk 0 and delays
  the rest; the mutant is red.
- **A4 (P3):** formatting.
- **A7 (P3):** stated above.
- **B1 (P2):** the week recency and the week-real-run refusal were unpinned. Both now live in
  `pr-detection/run_mode.ts` `runModeOf` (pure, `run_mode_test.ts`, which also covers a 6-day-old PR through
  `celebratablePrsInWindow`), and the handler's wiring is pinned. The five mutants are red.
- **B2, B3, B6 (P2, P2, P3):** the callout picked its sleep date and name from the valued row only through a pin, ran
  a full-history load before the cheap sleep check, and dropped a failed load silently. The whole decision moved into
  `pr_moment.ts` `prAfterBadSleep` (`sleepNightOf`, `prMomentMessage`): sleep first, then value, all from one row; a
  failed load logs its label. The four mutants are red.
- **B4 (P2):** a cut read said "No PR records found" / "No history". It now says the read limit was reached and not to
  tell the user there are none. "older" became "some", since pages are not in date order. Both mutants are red.
- **B5 (P2):** a run that valued nothing and had a load fail twice now ends its cron row `failed`, so it pages
  (`valuingFailed`); a dry run stays `success`. The mutants are red.
- **B7 (P3):** registry wording: the recency rule's week exception, and constraint 1's future-prediction exception.
- **B8 (P3):** at most 10 read labels per log line (`readLabelsLine`); the no-retry-on-unavailable choice is stated
  above.

### Fix round (seat C, on f2d449c2)
One P1 and three P2, all folded in the next commit, each with a red mutant:
- **C1 (P1):** the callout's night came from the IST date of `completed_at` (the write time), while its value came
  from the resolved workout day. A workout for yesterday logged today was judged by the wrong night. The code before
  this landing had the same derivation; the fold had claimed one row decides everything, and this made that true.
  `sleepNightOf(row, dayMap)` is now `resolveDay` minus one day. A test covers yesterday's workout logged today; a
  mutant back to `completed_at` reddens 2 tests.
- **C2 (P2):** the failed-row status was pinned only by text. `cronStatusOf` (pure, tested) now decides it, and the
  handler's `logCronEnd(logId, status, ...)` is pinned. Both mutants are red.
- **C3 (P2):** the sleep reader's null handling was untested. `sleepHoursOf` (pure) is tested over null, blank, text,
  NaN, a boolean and 0, and the handler's use of it is pinned. A redundant null clause was removed; it was an
  equivalent mutant.
- **C4 (P2):** a failed sleep read was silent. It now logs its code only.

- **C1 follow-on:** the copy said "last night" for any night. It now says "the night before" when the night is not last
  night (IST), which happens for yesterday's workout logged today (`prMomentMessage(..., lastNight)`). Tested; the
  mutant is red.

## Live record
Deployed 2026-12-03 03:05-03:07 IST from `main` (merge `e2028dbc`, PR #402). The list was derived with `deno info`: every function whose import graph reaches a changed file.

| Function | Version | verify_jwt (read live, unchanged) |
|---|---|---|
| ai-proxy | v126 -> v127 | false |
| ai-media-proxy | v42 -> v43 | true |
| pr-detection | v26 -> v27 | false |
| i-see-you-callout | v21 -> v22 | false |
| future-prediction | v27 -> v28 | true |
| weekly-report | v50 -> v51 | true |
| plateau-alert | v23 -> v24 | false |

Boot checks:
- Every function answered its own 401, not a 503.
- For the three `verify_jwt=true` functions this was an anon-key call, which passes the gateway, so the 401 came from the function itself.

pr-detection dry run (`{"dry_run": true, "mode": "week"}`, sent the cron's way through `private.cron_get_secret()`):
- HTTP 200; 5 PR rows, 5 valued, 0 unvalued, 1 user (a test account).
- Every value is in the app's text (kg for these weighted lifts) under the title "5 new PRs! 🏆".
- Its cron row reads `success`.

The first hourly real run on the new code (03:30 IST, the live cron body `{}`) ended its cron row `success`.

Rollback: redeploy the previous versions' payloads.
