---
bug_id: 4b1e7d
date: 2026-12-02
batch: coach-parity-l4b1
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. The app and the nightly rank
  cron (evaluate-rank-promotions) promoted by different rules, and a rank promotion is permanent and announced (the
  congrats push, a ceremony row). (R1) The MCPO gap: the app read progress.longest_gap_days, which nothing writes, so
  the gate never blocked in the app; the cron floored a UTC instant difference to days since last_workout_date.
  (R2) Weeks of service: the app's promotion counted from auth createdAt, its rank display from
  profile.phase_started_at, SERVICE DAYS from createdAt; the cron from users.created_at. Founder decision 2: from
  onboarding_completed_at. (R3) Completion: the cron scored scheduled_workouts (a push-only copy) over a raw-UTC
  window with no upper bound; the app scores its week rows over IST days. future-prediction had the same read and a
  separate "has schedule history" probe. (R6) ceremony_text.ts had no Lt row: a SubLt -> Lt ceremony read
  "Promotion: Lt. Address change: Sailor" and an Lt -> LtCdr one opened "Sailor, ...". (R8) The cron gated the
  streak rungs on the cached current_streak_days: an idle user whose app walk had broken the chain kept a high cached
  value and could be PROMOTED (permanently, with a ceremony) where the app would not. Found at build: the gate text
  "no >14-day gap" is false under ruling (e).
concept: >
  A second derivation of what the app already decides (the initiative's class; founder standing rule 2026-11-30).
  The cron is the louder writer (it promotes every account every night), so "never louder than the app" is the bar.
sot_registry_entry: >
  server_rank_rules (new): the gap and weeks functions in `_shared/rank_engine.ts` are the ports of
  `lib/core/services/rank_rules.dart`; one fixture each
  (`rank_gap_fixture.json`, `rank_weeks_fixture.json`) run by `_shared/rank_rules_test.ts` and
  `test/contracts/server_rank_rules_parity_test.dart`. server_schedule_completion: readers evaluate-rank-promotions
  and future-prediction added (`loadCompletionInputs`). server_push_day_rules: reader evaluate-rank-promotions added
  (`streakIsCurrent` + `lastDayIsStaleCopy` + `loadDayVetoes`). lapse_gap_policy: the server reader moved to
  `schedule_completion.ts`.
writers:
  - { file: lib/features/onboarding/providers/onboarding_provider.dart, method: "completeOnboarding — profile.onboarding_completed_at (Hive + user_profile)", line: 581 }
  - { file: lib/features/train/services/workout_completion_bookkeeping.dart, method: "afterCompletion — progress.last_workout_date / current_streak_days", line: 234 }
  - { file: lib/core/services/sync/sync_workout.dart, method: "_pushScheduleWeeks — the week rows the completion and freshness reads use", line: 1493 }
  - { file: supabase/functions/evaluate-rank-promotions/index.ts, method: "handler — rank_promotions upsert, ceremony row, user_profile.current_rank_code (the cron writer)", line: 216 }
  - { file: lib/core/services/rank_service.dart, method: "evaluateAndPromote — the app writer, now behind the skip guard", line: 74 }
readers:
  - { file: lib/core/services/rank_rules.dart, method: "daysSinceLastWorkoutIst / rankStampOf / rankServiceDaysOf / shouldSkipRankWrite (new, pure)", line: 16 }
  - { file: lib/core/services/rank_service.dart, method: "rankEvaluationInputs — weeks, gap, skipReason from Hive", line: 438 }
  - { file: lib/core/services/rank_service.dart, method: "_qualifies — the gap gate reads daysSinceLastWorkout", line: 533 }
  - { file: lib/features/profile/screens/rank_ladder_screen.dart, method: "_serviceDays — rankServiceDaysOf", line: 359 }
  - { file: lib/features/profile/widgets/service_record_section.dart, method: "_readLifetimeStats — SERVICE DAYS through rankServiceDaysOf", line: 198 }
  - { file: supabase/functions/_shared/rank_engine.ts, method: "daysSinceLastWorkoutIst / parseStampMs / rankServiceDaysOf (ports); qualifies refuses a non-finite weeks value", line: 151 }
  - { file: supabase/functions/evaluate-rank-promotions/index.ts, method: "freshStreaks — the streak counts only while streakIsCurrent", line: 157 }
  - { file: supabase/functions/_shared/schedule_completion.ts, method: "loadCompletionInputs (new export; loadCompletionRates calls it)", line: 132 }
  - { file: supabase/functions/future-prediction/adherence.ts, method: "adherenceOverFourWeeks — the app's rule, history = a non-rest row", line: 20 }
  - { file: supabase/functions/_shared/ceremony_text.ts, method: "formatPromotionCeremony — Lt rows; SubLt -> Lt leaves out the Address change line", line: 99 }
hive_key_prefix: profile
hive_key_formula: "userBox['profile']['onboarding_completed_at'] (UTC ISO string) and userBox['progress']['last_workout_date'] (IST date key); unchanged keys, new readers."
sync_methods: none changed.
restore_methods: none changed (the skip guard reads SyncService.restoreSettledForCurrentUser).
cloud_table: user_profile.onboarding_completed_at (new cron read), user_progress (longest_gap_days no longer selected), user_schedule_weeks + user_workout_plan through schedule_day_rows / schedule_day_bounds (new cron and future-prediction read), scheduled_workouts (now only the last day's status for the veto), rank_promotions / ai_coach_interactions / user_profile (writes unchanged; none on a dry run).
cloud_columns: none changed.
contract_test_path: test/contracts/server_rank_rules_parity_test.dart
related_bugs: [b9f4d2, 3a7b9f, 8b1f3d, d7a3e5, e8f4a3, d7c3f1, e5c9b2, f1a9d3, 85e99f, 4c7e1a]
recurrence: >
  The initiative's class, not a recurrence of a fixed bug. Prior rank fixes, each kept: b9f4d2 (sequential walk, no
  skipping), 3a7b9f (no demotion), 8b1f3d (the floor rung is never announced), f1a9d3 (no false workout counts in a
  ceremony), e8f4a3 / d7c3f1 / d7a3e5 / e5c9b2 (the scheduled_workouts completion read: terminal statuses, a dead
  column, blank days, a raw-UTC window); this batch retires that read for the app's week rows, which removes those
  four classes on the server instead of patching a fifth. 85e99f (4a) supplies the streak guard and the vetoes, 4c7e1a
  (4c) the completion port. Known-good fix applied: port the app's rule into _shared with ONE fixture both sides run.
ist_handling: >
  The gap is whole IST days between two IST date keys (todayIST from the run's clock), never an instant difference.
  Weeks of service are elapsed time from an instant (floor((now - stamp) / 24 h), a future stamp 0) on both sides.
  Completion windows are the app's: windowWeeks * 7 IST days back through today. The cron's clock seam gives every
  test a 2031 clock and an 18:30 UTC case (00:15 IST the next day) tells an IST gap from a UTC floor.
cross_account_guard: >
  Every cron read is keyed by the roster's user ids (chunks of 100, service role, unchanged shape); the app's guard
  reads its own Hive session; restoreSettledForCurrentUser is per account (cleared on a user change).
provider_invalidations: >
  None new. The rank widgets keep RankService.onStateChanged; the display surfaces read rankServiceDaysOf at build.
telemetry_op_types: >
  App: LOW event rank_write_skipped (reason=stamp_absent | restore_unsettled_no_last_workout). Cron: response and
  error_summary keys schedule_read_failed, veto_read_failed users=N, completion_read_failed=N, weeks_unreadable=N,
  dry_run; streak_read / streak_fresh / would_promote_users / would_promote_by_rank in the response.
forbidden_patterns_checked: >
  No `DateTime.now().difference` for the gap (nowWall() / istTodayStr() seams); no Date.parse of a date key on the
  server (a strict key regex + a real-day check); no read of scheduled_workouts for completion; no user id or score
  in the repo (public repo); no kill switch (founder rule for this plan: the payload archives are the rollback).
proposed_fix: >
  App: `lib/core/services/rank_rules.dart` (pure); `rankEvaluationInputs` builds the gate inputs and a skipReason,
  and evaluateAndPromote returns before any write when it is set; the gap gate reads daysSinceLastWorkout; display
  surfaces use rankServiceDaysOf; gate text "trained in the last 14 days"; the dev sim stamps its journey start.
  Server: the ports in rank_engine.ts; the cron reads the stamp, fresh streaks (two-step veto), lazy memoised
  completion per window over the week rows, a clock seam, a strict body with dry_run; the old scheduled_workouts
  completion read, blankDaysInWindow and windowSinceDateUtc are removed; future-prediction reads adherence through
  the same port; ceremony_text gains Lt.
regression_test_planned: >
  test/contracts/server_rank_rules_parity_test.dart, test/contracts/rank_evaluation_inputs_behavioral_test.dart,
  test/services/rank_service_test.dart (the hand mirror deleted; the service's own gate + MCPO gap cases),
  test/profile/rank_ladder_gate_text_test.dart, supabase/functions/_shared/rank_rules_test.ts,
  supabase/functions/evaluate-rank-promotions/index_test.ts (14 new cases), supabase/functions/future-prediction/
  adherence_test.ts, supabase/functions/_shared/ceremony_text_test.ts (Lt).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "rank_rules.dart new; rank_service.dart, rank_ladder_screen.dart, service_record_section.dart, user_repository.dart, simulation_service.dart. Rank tests 58 + new 10 green (TZ=Asia/Kolkata); flutter analyze whole project in the gate loop." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "Read only: rank_evaluation_inputs_behavioral_test.dart seeds userBox profile / progress and reads them through the service." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "No schema change. The cron selects user_profile.onboarding_completed_at (live column, in backups/live_schema_columns.json) and drops user_progress.longest_gap_days from its select." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "Counts-only read before the deploy (the dry run's would_promote_by_rank) recorded in the live record below; no user id written to the repo." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration. Reads use 194/195/196's functions, live since Landing 4a / 4c." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "evaluate-rank-promotions (dry run first), future-prediction, proactive-coach-promotion and ai-proxy redeployed from main after the merge; versions in the live record." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "The rank job sends {} (migration 040), accepted by readCronRunBody; any other body is a 400 and a failed row." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched; the cron is service role." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched; DISABLE_LAPSE_GAP_POLICY keeps its meaning." }
  - { tier: 11, name: external_services, status: verified, evidence: "OneSignal: the congrats push is sent by the rank_promotions trigger (migration 073); a dry run writes no rank_promotions row (handler test)." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "Gap and weeks judged by one rule on both sides of one fixture each; completion through 4c's port; the streak through 4a's guard." }
impact_analysis: >
  Platform tier (`blast_radius_from_diff.dart` over the diff's paths): a _shared change reaching ai-proxy and three
  cron / user functions, plus the app's rank service; no schema. The cron can only get QUIETER than before except in
  one stated case (below).
---

# 4b1e7d: the rank rules match on both sides (OI-538 Landing 4b-i)

## What was wrong

R1, R2, R3, R6, R8 as in the symptom; anchors in the plan (`docs/plans/2026-12-01-coach-parity-l4.md`, "4b"
Defects and the round 5 / round 6 folds).

## The fix

- **Gap (ruling e).** One pure rule each side: `daysSinceLastWorkoutIst(lastKey, todayKey)`, a strict `YYYY-MM-DD`
  key and a real calendar day on both, null for absent, malformed or future (null passes). The app's gate reads it
  from `progress['last_workout_date']` through `UserRepository.getLastWorkoutDateKey`, today from `istTodayStr()`;
  the cron from the progress row and its run's IST date. `longest_gap_days` is no longer read anywhere (its push and
  column stay; OI filed).
- **Weeks of service (decision 2).** `rankServiceDaysOf(stamp, createdAt, now)` both sides; weeks = days ~/ 7. The
  app's promotion, display (`getNextRank`), the rank ladder screen and SERVICE DAYS all use it; `phase_started_at`
  is no longer a rank base. The server parses a stored timestamptz in the forms Dart reads one (`Z`, `+HH`,
  `+HHMM`, `+HH:MM`, a space separator, fractions) and refuses a zoneless or impossible one.
- **When the app may write a promotion (R5-A1).** `shouldSkipRankWrite = stampAbsent || (!restoreSettled &&
  lastWorkoutAbsent)`, computed inside `rankEvaluationInputs` with `SyncService.instance.restoreSettledForCurrentUser`;
  `evaluateAndPromote` returns before the `rank_promotions` select, upsert, profile update and celebration stamp, with
  one LOW event. With no readable stamp the app never writes (weeks from `createdAt` are larger, so louder); the cron
  reads the cloud stamp.
- **Streak (R8).** The cron counts `current_streak_days` only while `streakIsCurrent` (4a) holds, else 0. Two steps
  (R6-S1): the week rows of users whose last workout day is inside the 56-day clamp (and whose cached streak reaches
  the smallest streak gate, 7), then the cloud status of the last day only for users whose week row may lag on it
  (`lastDayIsStaleCopy`, exported from `streak_fresh.ts`).
- **Completion (R3).** Lazy, memoised per user and window (R5-S3 / R6-S2): `loadCompletionInputs` (the reads
  `loadCompletionRates` made, now exported; `loadCompletionRates` calls it) and 4c's `completionRateOverWindow` with
  `lapseGapPolicyOn()`; a failed read is the -1.0 sentinel (fails the gate). `future-prediction` reads its 4-week
  adherence through the same port (`adherence.ts`, its own module so a test imports it without `serve()`); the
  `scheduled_workouts` probe is gone (history = a loaded row whose status is not rest).
- **Run status and dry run (R5-S6).** A clock seam (`todayIST`, `now`), a strict body (`readCronRunBody`), and
  `{"dry_run": true}` that computes and writes none of the three tables. A failed schedule read, veto read or
  completion read for every user asked ends the cron row `failed` (it pages); for some users, `success` with
  `error_summary`. A dry run stays `success`.
- **Ceremony (R6).** `ceremony_text.ts` gains Lt (display and address "Lieutenant"); SubLt -> Lt (both addressed
  "Lieutenant") leaves out the "Address change" line; SD1 -> LS keeps "Address change: Sailor" (pinned).
- **Gate text.** "no >14-day gap" becomes "trained in the last 14 days" (true under ruling e).
- **Dev year-sim (R5-A6).** `journeyResetProfile` stamps `onboarding_completed_at` at the journey start, so the sim's
  weeks run from it and its weekly evaluations are not skipped (it writes `last_workout_date` before each one).
- **Found at build, fixed here:** `test/sim/lt_journey_plan_export.dart` (a dev export the suite never runs: no
  `_test.dart` suffix) seeded `primary_goal: 'muscle_gain'`, a token `FitnessGoals` rejects, so it failed on `main`
  before this batch. Seeded `build_muscle`; the 130-week journey to Lieutenant now runs green on the new rules.

## Stated divergences and residuals

- **The one case where the cron can be louder than the app:** a cloud stamp that is ABSENT falls back to
  `users.created_at` (the approved plan's "today's rule"). The app never writes a promotion without a stamp. Pre
  launch every account is a test account; stated, accepted (R6-S3).
- A stamp the server cannot parse (zoneless, impossible) makes that user not eligible on the server; the app reads it
  as absent (no write). Quieter on both sides.
- The app becomes STRICTER at MCPO: its gap gate used to read a field nothing wrote (never blocked); it now blocks
  after 14 IST days with no workout (intended, R5-S8).
- Stricter than the app, by design, in the streak cases 4a names: a completed in-between day (the stored value lags),
  a frozen day, a missed day with a freeze available; the app promotes on its next open, the cron waits.
- `future-prediction`'s adherence adopts the blank-day rule (a user-facing number changes for a user with blank days
  between plan rows).
- The sim's first weekly evaluation can hit `lastWorkoutAbsent` while the restore is unsettled; only SD2 is reachable
  then (harmless).

## Mutations (rule 21)

Server (`scratch` script, each file restored after its run; every one reddened its suite): M1 the cloud last-day
status dropped; M2 the stored streak always counted; M3 the dry-run guard removed; M4 the gap from a UTC instant; M5
weeks from created_at; M6 a failed completion read returns 1; M7 the finite-weeks check removed; M8 a present
unreadable stamp falls back to created_at; M9 a future stamp not clamped; M10 a future last day allowed; M11 the
SubLt -> Lt rule removed; M12 Lt removed from the address map; M13 adherence history counts rest rows; M14
adherence with the lapse gap off; M15 `loadCompletionInputs` drops the size-skip rule; M16 the veto read asks every
user; M17 an all-failed completion read not paging. 17 of 17 red. After the gate loop asked for the real-day check
of a date key to be written without `toISOString().slice` (it now compares the `Date.UTC` read-back), M8-M10 were run
again (red), and so was the whole check replaced by `return t` (red: `2031-02-30` and the timestamp-form key). The
day-only and year-only comparisons inside it are equivalent mutants: any impossible day or month moves the month.

App: D1 `||` -> `&&`; D2 the `!` dropped; D3 the inner `&&` -> `||`; D4 `stampAbsent` dropped; D5 the skip return
deleted (first run SURVIVED: the order pin matched a later `return;`; the pin now requires the return inside the
skip block, then red); D6 a future last day allowed; D7 the gate ignores the gap; D8 weeks from createdAt; D9 a
future base not clamped; D10 the old gate text; D11 the stamp parse bypassed (the first D11, the empty-string check
removed, was equivalent: `DateTime.tryParse('')` is null, so the redundant check was deleted); the sim's stamp line
removed. 12 of 12 red.

## B-pass fix round (review `docs/reviews/l4b1-rank-rules-bpass.md`)

Two seats, no P0 or P1. Fixed here:

- **Catch-up after a restore (seat B F1).** The splash's evaluation runs before the restore. On a fresh device it is
  skipped (`restore_unsettled_no_last_workout`), and nothing ran it again until the next workout. Writer: the restore
  settles the marker (`sync_service.dart` `_settleRestoreMarker`). Reader: `rank_service.dart` `rankEvaluationInputs`.
  `day_rollover_service.dart` now fires `evaluateAndPromote` unawaited, after the tick, in two places:
  - `reckonAndNotifyAfterRestore` (the background heal and CONTINUE);
  - `_doRolloverWithRef` (it runs after a foreground restore).
  It is idempotent, and it still skips while the restore is unsettled.
- **The write guard's argument (seat B F3).** The call site passed the marker in an argument that only a source
  pin checked, so `|| true` stayed green. `rankEvaluationInputs` now reads the marker itself when no argument is
  given, and `evaluateAndPromote` passes none. A behavioral test covers the default read, and a whole-statement pin
  (whitespace-insensitive) covers the call.
- **Padded stamp (seat A F2).** `parseStampMs` trimmed its input but Dart's `tryParse` does not, so the cron could
  count weeks for a stamp the app reads as absent. The trim is removed. The weeks fixture gains three cases (padded,
  date-only, zoneless); in the last two only the app reads the stamp, so the server is the quieter side.
- **The 56-day clamp (seat A F3).** A test now checks that a user past the clamp is not asked and does not widen the
  read for the other users in its chunk.
- **Dry-run counters (seat A F5).** They now count only announced rows; the floor rung is left out.
- **Dead guard (seat A F4).** The explicit veto-failure skip in `freshStreaks` is removed. It was an equivalent mutant:
  after a failed read `completedInCloud` is false, and `streakIsCurrent` refuses the stale row anyway. It still
  counts in `vetoFailed`, and the existing veto-failure test covers it.
- **Registry (seat A F1, seat B F2).** Every structured cite of every diffed file was mapped through the diff hunks:
  22 in the first pass, then 21 more after this round's edits. One cite was already stale on `main` and is fixed
  here: the streak gate input pointed at `_humanGateText` and now points at `rankEvaluationInputs`.
- **Wording (seat B F4).** Two comments in `rank_ladder_data.dart` still said `phase_started_at`. The TS comment named
  the wrong Dart file for the twin.

Mutations, every one red, each file restored after its run:
- **Server:**
  - the clamp filter removed;
  - the dry-run floor filter removed;
  - the trim restored.
- **App** (each 1 failed with the other 9 run, so none is a load failure):
  - the default read turned into `?? true`;
  - `restoreSettled: true` passed at the call site;
  - the heal's catch-up cut off by an early return;
  - the rollover's catch-up deleted.

## Live apply and deploy record

**Merge.** PR #392 merged 2026-12-02 (main `1b8a80c0`) after CI was green on `28843ca9` with the sweeps run. The
plan-review gate passed at the platform tier.

**Edge Function deploys (2026-12-02, about 16:00 IST).** The source was the `l4b1-rank-rules` tree, whose
`supabase/functions` equalled `origin/main` `1b8a80c0` (`git diff` empty). Every deploy used the live `verify_jwt`,
answered HTTP 201, and the smoke call reached the function:

| Function | Version | `verify_jwt` |
|---|---|---|
| `evaluate-rank-promotions` | v31 | false |
| `future-prediction` | v27 | true |
| `proactive-coach-promotion` | v25 | false |
| `ai-proxy` | v124 | false |

`future-prediction` was boot-verified with an anon-key Bearer: the module answered `{"error":"Invalid or expired
token"}`, its own 401 rather than the gateway's `UNAUTHORIZED_NO_AUTH_HEADER`. `ai-proxy` was deployed again at v125
in 4d-i's deploy round, from a `main` that contains this landing.

**Dry run (right after the deploy).** It was sent the way the cron sends it (`net.http_post` with
`private.cron_get_secret()`), with body `{"dry_run": true}`. The answer was HTTP 200: `status: success`,
`evaluated: 50`, `streak_read: 0`, `streak_fresh: 0`, `would_promote_users: 0`, `would_promote_by_rank: {}`.

It is consistent with the data (counts only):
- 0 of 40 progress rows hold a streak of 7 or more, so nobody needed a streak read;
- every one of the 50 users already has rank rows, and the floor rung is never counted;
- 2 users trained in the last 14 days;
- 1 profile has no onboarding stamp;
- the run wrote its one cron log row.

The nightly tick (00:00 IST) is the first real run.
