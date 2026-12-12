---
bug_id: 4e2b7d
date: 2026-12-04
batch: coach-parity-l4e-ii-b
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative, defect E5 first half), not reported by a user. The coach
  tool getProgressSummary stated adherence from its own rule: planned = distinct `scheduled_workouts` rows in the period
  whose status was not skipped / rest / moved / dropped (null status dropped; type, reason and the strip's demotion not
  read; today counted planned before it was done), completed = distinct days with a live logged exercise (planned or
  not), `adherence_pct = round(completed / planned * 100)`, 0 when nothing was planned. So it could exceed 100 %,
  counted rest-type and pre-onboarding rows, read a push-only copy instead of the week rows the app restores, and said
  "0 %" for "nothing planned". The app's one rule is WorkoutRepository.getWorkoutAdherence.
concept: >
  A second derivation of what the app already decides (the initiative's class). The tool now ports the app's rule
  (`_shared/adherence.ts`: classifyScheduleDay, the anchor, today only once completed, floor, no rate at planned 0)
  over the week rows (`loadCompletionInputs`), with the cloud's newer day statuses laid over the days the week rows
  read due and today (`loadDayVetoes(..., { withCompletedAt: true })`; the week rows lag a day edit until the next
  plan push), the anchor from `user_profile.onboarding_completed_at` and the earliest `workout_logs.date`. The old
  count of logged days stays, under its own name `workout_days_logged`. `_shared/workout_statuses.ts` is deleted.
sot_registry_entry: >
  server_adherence_rule (new: reader getProgressSummary and the port; behavioral test the parity test);
  server_nutrition_on_target (its getProgressSummary.ts range recomputed); exlog_push_pr_flag (its range recomputed);
  wle_live_summary_read_contract (notes: the logged days are workout_days_logged).
writers:
  - { file: lib/core/services/workout_write_service.dart, method: "upsertScheduled — schedule_<date>, pushed per IST week by _pushScheduleWeeks", line: 744 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_syncScheduledWorkouts — scheduled_workouts status + completed_at fan-out", line: 2394 }
  - { file: lib/features/train/repositories/workout_repository.dart, method: "getWorkoutAdherence (the app's rule, the reference)", line: 1088 }
readers:
  - { file: supabase/functions/_shared/tools/progress/getProgressSummary.ts, method: "readAdherenceInputs + the handler's adherence fold", line: 200 }
  - { file: supabase/functions/_shared/adherence.ts, method: "workoutAdherence / overlayVetoes / daysToAsk / anchorKeyOf / classifyScheduleDay", line: 1 }
  - { file: supabase/functions/_shared/schedule_vetoes.ts, method: "loadDayVetoes withCompletedAt option", line: 90 }
hive_key_prefix: schedule_, wlog_, profile (read by the app reference only; no key or value change).
hive_key_formula: unchanged.
sync_methods: none changed (_pushScheduleWeeks, _syncScheduledWorkouts, the wlog and profile pushes are read as they are).
restore_methods: none changed.
cloud_table: user_schedule_weeks + user_workout_plan (via schedule_day_rows / schedule_day_bounds), scheduled_workouts, workout_logs, user_profile (all read only).
cloud_columns: scheduled_workouts.completed_at (now selected by the adherence read only); workout_logs.date; user_profile.onboarding_completed_at.
contract_test_path: test/contracts/server_adherence_parity_test.dart
related_bugs: [4c7e1a, 85e99f, 4b1e7d, a2e9b7, b8def0]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule (c) 2026-11-30),
  not a recurrence of a fixed bug. Known-good fix (4c7e1a server_schedule_completion, 85e99f server_push_day_rules):
  port the app's rule, read the week rows through schedule_day_rows, lay the fan-out's newer statuses over them, one
  fixture both languages run. b8def0 introduced workout_statuses.ts (deleted here); its history files are not rewritten.
ist_handling: >
  The window is istDatesEnding(periodDays, ctx.now) (IST keys, today last) = the app's getWorkoutAdherence(days:
  periodDays - 1). The onboarding stamp's IST day comes from dartTryParseIstDate (a port of Dart DateTime.tryParse,
  never slice(0, 10)); the log date is a `date` column taken verbatim. A cloud completed_at demotes by its IST day
  (rowAsShown). Fixture cases: 17:00Z / 19:00Z across the IST boundary, +00:00 with microseconds, +05:30, a year end, a
  leap day; the Dart test runs at 10:00 IST under TZ=Asia/Kolkata.
cross_account_guard: >
  Every read is `.eq("user_id", userId)` or the RPCs' `p_user_ids: [userId]` with the service-role client the tool
  already holds; no write.
provider_invalidations: none (server only).
telemetry_op_types: >
  None new. A failed read logs one line with a label or an error name, never a message or a row
  ("[getProgressSummary] adherence read failed: ..."); the loader and the veto read keep their own lines.
forbidden_patterns_checked: >
  A count of scheduled_workouts rows for adherence (the tool has no `from("scheduled_workouts")`; pin); a rate when
  nothing was planned (key absent); a number from a failed read (adherence_unavailable, the three fields null); a cloud
  completion that un-demotes a day completed early (the overlay keeps the demoting stamp; round 3's P1); a timer or read
  outliving the handler (the promise is awaited on both paths; no read starts after the deadline); a stale word-list
  entry. No user id or score in the repo (public).
proposed_fix: >
  (A) `_shared/adherence.ts` (pure). (B) getProgressSummary: the scheduled_workouts read removed; `readAdherenceInputs`
  started before the main Promise.all and awaited on both paths, inside `withDeadline` (4500 ms; moved to
  `_shared/with_deadline.ts`); the profile select gains onboarding_completed_at; output workouts_planned /
  workouts_completed / adherence_pct (absent at planned 0) / adherence_unavailable / workout_days_logged. (C)
  `loadDayVetoes` option `withCompletedAt` (default off: the select string and every other caller byte-identical) and
  `cloudRowsOf`. (D) ToolContext seams `softDeadlineMs.adherence`, `readRetryDelayMs`. (E) the description through a
  parity pair, the ON golden, the word list. (F) the fixture, both tests. (G) workout_statuses.ts deleted, the Dart math
  pin repointed. (H) registry, naming, CLAUDE.md, this doc.
regression_test_planned: >
  test/contracts/server_adherence_parity_test.dart (30: the APP's getWorkoutAdherence over the 28 fixture cases);
  supabase/functions/_shared/adherence_test.ts (35: the port over the same cases, the file = generator, pure overlay /
  classify / anchor / daysToAsk cases); supabase/functions/_shared/tools/__tests__/getProgressSummary_adherence_test.ts
  (23: the handler end to end through fake_sb with span-honouring RPCs, every failure direction, the deadline, no read
  after it, 365 days asked in requests of at most 100 dates); getProgressSummary_test.ts (the ten old-meaning assertions renamed, the
  table list, the profile failure); get_progress_summary_math_test.dart (repointed); parity_text_rules_test.ts (count
  22, the recaptured golden); server_text_snapshot_paths_test.dart (the word list).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "No lib/ change; the app's getWorkoutAdherence is the reference the parity test runs." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "The parity test seeds schedule_<date> through upsertScheduled, wlog_ and the profile as stored, and reads the app's answer." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "workout_logs.date NOT NULL date, user_profile.onboarding_completed_at timestamptz, scheduled_workouts.completed_at present (backups/live_schema_columns.json; live information_schema read 2026-12-04); scheduled_workouts UNIQUE (user_id, scheduled_date), migration 013." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "Read only; pre-launch every account is a test account." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration (schedule_day_rows / schedule_day_bounds are 194-196, live)." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "Bundles that change (deno info): ai-proxy (behaviour), ai-media-proxy and weekly-report (parity_text_legacy.ts bytes), morning-alert, streak-guardian, workout-window-closing, evaluate-rank-promotions (schedule_vetoes.ts bytes, default path unchanged). Redeployed from the merged tree (Live section)." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "The four cron bundles that import schedule_vetoes.ts call loadDayVetoes without the option: select string and behaviour unchanged (schedule_vetoes_test.ts:95 pin)." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "Service-role reads." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "Gemini reads the tool output and description: the app's planned / completed / rate, no rate at 0 planned, unavailable named." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "One fixture, the app's own code on the Dart side and the port on the Deno side, overlay cases giving the server the stale week row + the cloud rows and the app the local row." }
impact_analysis: >
  Platform tier (a shared EF helper and a coach tool). The coach quotes the adherence the app shows for the same days.
  Rollback: revert the merge and redeploy the previous payloads (backups/edge_function_payloads/<fn>/).
---

# The coach states adherence by the app's rule (OI-538 Landing 4e-ii-b)

## What was wrong
See the symptom. In one line: the coach's adherence was a count of a push-only table with its own exclusions and
round-half-up, while the app's is the week rows by `classifyScheduleDay`, the anchor, today once completed, floor.

## The fix
See proposed_fix. Plan: `docs/plans/2026-12-01-coach-parity-l4.md` "4e-ii-b normative spec, v1" and folds v1.1-v1.4
(four review rounds, record `docs/plan-reviews/l4e2b-adherence.md`).

## Stated divergences
- Inherited from `schedule_completion.ts`: rows of weeks the manifest no longer lists still on a phone count there,
  not here; an impossible date key; a manifest over 260 entries is unreadable here (= unavailable).
- The week rows are pushed with a plan push (plan ops, swaps, the full sync's `_syncWorkoutPlan`), not by a
  completion. The overlay asks the cloud for the days the week row reads due and today, so a completion, a move, a
  drop or a rest made since then is read. Not read: a PAST day with no week row (an ad-hoc `logged` day, a day added
  since the push) counts in the app and not here until the next plan push; a TYPE change since the push
  (`scheduled_workouts` carries no type; a swap pushes the plan).
- A `wlog_` row not yet pushed, or one with an empty `workout_name` / `date` (not pushed, `sync_workout.dart:116-139`),
  counts in the app's anchor and not here. No writer deletes a `wlog_` row; an account reset clears the local box.
- A day completed early on the device that completed it: the live completion writer stamps `completed_at_ms` only
  (`workout_write_service.dart` `markCompleted`), the app demotes only on an ISO `completed_at`, so that device reads
  it completed; the cloud row carries the ISO stamp (`_syncScheduledWorkouts`), and the server, like a device that
  restored, reads it due. Quieter than the completing device, never louder.
- Ghost templates: the server applies no ghost check. It mirrors the device that deleted the template (past ghost days
  stay in its box, `cleanSyncTemplateSchedule` only touches today on, never completed or moved rows). A device that
  restored after the delete drops every row of the template (`sync_sched_weeks.dart` restore filter, status ignored),
  so its count can differ in either direction.
- A day with no week row and a cloud `completed` row reads as a training day (the cloud row has no type); a completed
  `rest` / `off` local row of that shape would be excluded by the app. Not reachable today (a workout on a rest day is
  a `logged` row).
- A week row moved or dropped away from a day is kept even when the cloud reads completed (the quieter reading).
- `scheduled_workouts` holds one row per user and day (migration 013 UNIQUE) and keeps a completed row completed
  (migration 149); the app has no un-complete path. So a cloud completion never reads louder than the app's row; the
  several-rows cases are pure-function tests only.
- A `skipped` status (writer `markSkipped`, reached only through the repository wrapper `markWorkoutSkipped`, which
  nothing in production calls; a test calls it) is due by the app's rule; the old server excluded it: a deliberate
  change.
- The loader always reads `schedule_day_bounds`, which adherence does not use; a bounds failure makes adherence
  unavailable (quieter), accepted.
- OFF (`DISABLE_COACH_PARITY_TEXT_RULES=true`) restores the description text only: the fields' meaning is new in both
  modes.
- The snapshot's `workout_adherence` (`getWorkoutAdherence(days: 90)`) is a different window and is not compared.
- History files naming the deleted `workout_statuses_test.ts` (b8def0, the coach-history-correctness closure and
  mutants files) are not rewritten.

## Mutations
31 mutants (scratchpad runner `l4e2b_mut.py`: each an exact single-occurrence replace, the file restored from a copy
and compared byte for byte; a load or compile failure is not counted as red). Port (`adherence_test.ts`): floor ->
round RED (5); a rate at planned 0 RED (4); today kept while due RED (1); the anchor ignored RED (5); the anchor `<=`
RED (4); `rowAsShown` bypassed RED (3); `off` not excluded RED (1); `pre_onboarding` not excluded RED (2); a due
`logged` row counted RED (2); the reason check after the completed check RED (1); the anchor as `slice(0, 10)` RED
(4); the overlay forcing a null stamp RED (2); the week-row-completed exception removed RED (1); the cloud completion
ignored RED (4); rest / moved not applied RED (1); the first non-demoting stamp taken RED (1); today not asked RED (2).
Handler (`getProgressSummary_adherence_test.ts` unless named): the moved / dropped guard removed RED (1); weeks =
floor RED (1); the window one day short RED (4); failedUsers ignored RED (3); the log failure ignored RED (1); the veto
failure ignored RED (1); the profile failure ignored RED (1, getProgressSummary_test.ts); `withCompletedAt` off RED
(1); `completed_at` not read in `loadDayVetoes` RED (1); the overlay not passed RED (4); `adherence_pct` 0 at planned 0
RED (4); the default veto select changed RED (1, schedule_vetoes_test.ts); no deadline: the hung-rpc test never ends
(the file was stopped after 12 minutes; CI's timeout would fail it).
The cancelled check removed SURVIVED the first run: the deadline test delayed EVERY rows call, so the loader had not
finished inside its 500 ms wait and the veto read could not have started either way (a test green for the wrong
reason). The test now delays only the first rows call and asserts the loader reached `schedule_day_bounds` before it
checks that no `scheduled_workouts` read started: RED (1).

## B-pass fold (3 seats; review `docs/reviews/l4e2b-adherence-bpass.md`, ledger `docs/audit/coach-parity-l4e2b-bpass.closure.yaml`)
- C-F1 / A-F1 (P1, records): the new registry concept had been inserted inside `server_schedule_completion` (after its
  `regression_test:` line), taking that concept's hive / cloud / constraints block; moved back, and the new concept has
  its own.
- A-F2: the overlay reads `EXCLUDED_STATUSES` (one set); a fixture day dropped since the plan push.
- A-F4: the "week row already completed early" case's cloud stamp is null (only the exception decides it); a pure test
  runs a rest / off-type row through the overlay.
- A-F5: OI-399 (this defect) closed; the math pin matches any quote.
- B-F1: two logs, the earliest is the anchor. B-F2: a failing main read still waits for the adherence read. B-F3: the
  option's default and ON paths pinned in `schedule_vetoes_test.ts`. B-F4: at most 100 asked dates per request
  (`VETO_DATES_PER_REQUEST`). B-F5: a comment on the 300 ms retry.
- C-F2 / C-F3 / A-F3: cites of `schedule_vetoes.ts`, `getPromotionStatus.ts` and `getProgressSummary.ts` recomputed
  from the final files. C-F4: ai.md. C-F5: the completion row's wording. C-F6: ADR-0023 note. C-F7: the parallel
  source pin (plan 64-F2).

Fold mutants (same runner, exact single replace, restored and compared): the earliest log by latest (1 red); the catch
not awaiting (1 red; the source pin 1 red); one request for every date (1 red); `completedAts` kept without the option
(1 red); `adherenceP` started after the main reads (the pin, 1 red); a cloud `dropped` not excluding (1 red); the
week-row-completed exception removed (2 red: the fixture case and the pure test); a single-quoted `scheduled_workouts`
read added (the math pin, 1 red).

## Live
- **Merged** PR #425 as `970b0eb8f` (2026-12-04; head `bd2dd861`, CI green, the plan-review record gate PASS on the
  merge commit).
- **Deployed** from the merged tree (`git diff --name-only HEAD origin/main -- supabase/functions` empty; `deno check`
  first; `emit_payload.js --auto` + `deploy_via_api.js`, `--yes`), all HTTP 201 with smoke 401: `ai-proxy` v131 (was
  v130), `ai-media-proxy` v44 (was v43), `weekly-report` v54 (was v53), `morning-alert` v47 (was v46),
  `streak-guardian` v39 (was v38), `workout-window-closing` v29 (was v28), `evaluate-rank-promotions` v33 (was v32).
- **Boot checks:** `ai-media-proxy` and `weekly-report` with an anon-key Bearer: HTTP 401 `{"error":"Invalid or
  expired token"}` (each module's own `getUser` refusal, so the bundles boot; a 503 would mean they do not); the five
  `verify_jwt=false` functions with no auth: the modules' own 401 (`Missing authorization header` / `Unauthorized`).
- **Rollback:** `node .claude/deploy_via_api.js --rollback <fn> <previous sha>` per function (payloads archived under
  `backups/edge_function_payloads/<fn>/`).
