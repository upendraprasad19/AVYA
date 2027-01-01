---
bug_id: 4b2b9e
date: 2026-12-02
batch: coach-parity-l4b-ii-b
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. The coach's rank answers did not
  use the app's rank rule. getPromotionStatus walked its own streak (consecutive log days), its own gap (the longest in
  a year, not ruling (e)), weeks from users.created_at with an invented 28-day fallback, deployments as current_phase
  - 1, and per-rung cadence ETAs no app screen gives; it called the ladder "10-rung". The manual's SECTION 4 said
  "10-RUNG", gave LS 16 / PO 60 / CPO 100 streaks and a "workout-count track" (SubLt 100 ... Capt 500 workouts) no gate
  has, left out Lt, said a rank is "highest by EITHER track", made MCPO a "52-week active streak", told the coach to
  give ETAs at snapshot.cadence, and its ceremony examples were jumps a sequential ladder cannot make. The address
  block disagreed with ceremony_text.ts, the routing line promised "ETA scenarios", SECTION 2's "200 workouts" read as
  a rank promise, and the CEREMONIAL example tied Leading Seaman to Phase I. The congrats push named a streak-weeks
  cause no gate uses and promised "the next rank" at Capt too.
concept: >
  A second derivation of what the app already decides (the initiative's class). The fix makes the server read the
  app's rule (unmetGates, the twin of RankService._unmetGates; the freshness read; the app's weeks, gap, deployments
  and total) and REMOVES the tool's own next-rank time instead of copying it a third time: the snapshot's
  eta_next_promotion (4b-ii-a, the chip's own number) is the one source of the next rank's time, open gates and
  binding constraint. The manual's rank text is generated from LADDER / GATES / formatPromotionCeremony.
sot_registry_entry: >
  rank_gates (new concept; writer RankService._unmetGates, readers _shared/rank_gates.ts unmetGates and
  getPromotionStatus; behavioral_test_path supabase/functions/_shared/rank_gates_test.ts). server_streak_fresh rows:
  loadStreakFreshness (_shared/streak_fresh_read.ts) and the cron's freshStreaks wrapper. getPromotionStatus's date
  read re-cited (distinct_workout_days, soft). Shifted cites in evaluate-rank-promotions, captain_manual and
  proactive-coach-promotion remapped through the hunks.
writers:
  - { file: lib/core/services/rank_service.dart, method: "_unmetGates — the app's rule (4b-ii-a)", line: 617 }
  - { file: lib/core/services/rank_service.dart, method: "nextRankView — the snapshot's next_rank / eta_next_promotion (4b-ii-a)", line: 278 }
  - { file: supabase/functions/_shared/captain_manual.ts, method: "rankLadderManual / rankQuestionsManual — the manual's rank text from the app's tables", line: 66 }
  - { file: supabase/functions/proactive-coach-promotion/congrats.ts, method: "variant — the congrats copy", line: 41 }
readers:
  - { file: supabase/functions/_shared/rank_gates.ts, method: "unmetGates — the TS twin", line: 23 }
  - { file: supabase/functions/_shared/streak_fresh_read.ts, method: "loadStreakFreshness — moved verbatim from the cron", line: 31 }
  - { file: supabase/functions/_shared/tools/progress/getPromotionStatus.ts, method: "handler — the ladder, each rung's gates, the next rank's name", line: 121 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "the rank keys the manual's reading order names", line: 115 }
hive_key_prefix: none (server only).
hive_key_formula: none.
sync_methods: none changed.
restore_methods: none changed.
cloud_table: none changed; reads user_profile, users, user_progress, workout_logs, schedule_day_rows / schedule_day_bounds, scheduled_workouts.
cloud_columns: none changed.
contract_test_path: supabase/functions/_shared/rank_gates_test.ts
related_bugs: [4b1e7d, 4b2a7c, 85e99f, 4c7e1a]
recurrence: >
  The initiative's class ("a coach or server value must use the app's own rule"; founder standing rule 2026-11-30), not
  a recurrence of a fixed bug. Nearest priors: 4b1e7d (4b-i ported the rank inputs to the cron), 4b2a7c (4b-ii-a made
  the snapshot carry the chip's own next-rank number), 85e99f (4a's freshness rule), 4c7e1a (the completion port).
  Known-good fix: read the shared port, never a second rule; here also remove the copy the snapshot already carries.
ist_handling: >
  todayIST = istDateStr(now) (ToolContext.now seam, default new Date()); the gap is daysSinceLastWorkoutIst over IST
  date keys; freshnessCandidate keeps a last day inside [today - 56, today]; the completion window ends at todayIST.
cross_account_guard: >
  Every read is .eq("user_id", ctx.userId) / .eq("id", ctx.userId) or an rpc with p_user_ids [ctx.userId]; the
  service-role client is ai-proxy's, built per request. No write.
provider_invalidations: none (server only).
telemetry_op_types: >
  None new. The tool loop logs the tool's latency in ai_coach_interactions.tool_calls; schedule reads log only a label
  and an error code.
forbidden_patterns_checked: >
  A time estimate, binding_constraint, remaining, cadence, actual_4w or plan_target anywhere in the tool's output (the
  "no time field" test walks every key); "ETA scenarios", "10-RUNG", "EITHER track", "PO / CPO / MCPO", "eta_at_",
  "approx_date", "Provide ETA", "snapshot.cadence." in every served ON manual variant and the tool description; "SECTION
  4" and the phase-range bans in the new texts; "streak", "next rank", "already waiting" in every congrats variant at LS
  and Capt. No user id or score in the repo (public).
proposed_fix: >
  (1) _shared/rank_gates.ts unmetGates. (2) _shared/streak_fresh_read.ts freshnessCandidate / loadStreakFreshness,
  moved verbatim from the cron's freshStreaks, which becomes a wrapper (byte-for-byte decision, the 26 handler tests
  unchanged). (3) getPromotionStatus rewritten: the app's values, soft deadlines inside the tool's 4,000 ms
  (completion 2,500 ms, freshness the earlier of 3,000 ms and 2,500 ms after the progress read, both 300 ms retries),
  the next rung all met null, no time, no cadence; the log read soft. (4) The manual: six parity pairs (the ladder, the
  rank questions and ceremony, the address, the routing line, the CEREMONIAL example, a pure-addition contract line),
  generated from the app's tables. (5) Two tool-text parity pairs. (6) congrats.ts: a record, never a cause; no
  next-rank promise.
regression_test_planned: >
  supabase/functions/_shared/rank_gates_test.ts (the app's fixture, firstOnly, the edge rows, equivalence with qualifies
  over a grid); supabase/functions/_shared/streak_fresh_read_test.ts; supabase/functions/_shared/tools/__tests__/getPromotionStatus_test.ts
  (29); supabase/functions/_shared/captain_manual_rank_test.ts (9); supabase/functions/_shared/parity_text_rules_test.ts
  (counts 15 / 19, the ON golden re-captured, the OFF goldens byte-identical); supabase/functions/proactive-coach-promotion/index_test.ts;
  test/contracts/server_text_snapshot_paths_test.dart (every new word and path).
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "No app code changes; the app's rule (RankService._unmetGates) and its snapshot keys (4b-ii-a) are read, and the shared fixture rank_unmet_gates_fixture.json runs on both sides." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "Server only." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "Every column read is in backups/live_schema_columns.json (user_profile.current_rank_code / onboarding_completed_at, users.created_at, user_progress.current_streak_days / last_workout_date / deployments_complete / total_workouts_done, workout_logs.date); no schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No write." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "Deploys after the merge (ai-proxy, weekly-report, ai-media-proxy, proactive-coach-promotion, evaluate-rank-promotions; the list re-derived from deno info); recorded in the Live record." }
  - { tier: 7, name: cron_jobs, status: verified, evidence: "evaluate-rank-promotions: freshStreaks is a wrapper with the same decision (26 handler tests unchanged); a live dry run before and after the deploy is compared." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No table touched; the tool uses ai-proxy's service-role client (schedule_day_rows / _bounds are service_role only)." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: verified, evidence: "Gemini reads the new manual and tool texts; the OneSignal congrats push keeps its sender, only its copy changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "The manual names only keys a 4b-ii-a build sends (server_text_snapshot_paths_test.dart builds the snapshot through the app's writers); an older build is read by reading step (2)." }
impact_analysis: >
  Platform tier (EF + _shared). The coach answers rank questions from the app's rule: the next rank's time only from the
  snapshot (the chip's number), the ladder beyond it as gates and current values with no invented times. The congrats
  push stops naming a streak cause. OFF (DISABLE_COACH_PARITY_TEXT_RULES) restores the old manual and tool TEXT, not
  the tool's old output shape (stated, founder ruling (c); removal OI-552). Rollback: redeploy the previous payloads.
---

# The coach's rank answers use the app's rule (OI-538 Landing 4b-ii-b)

## What was wrong
See the symptom. In one line: the coach computed ranks its own way (its own streak, gap, weeks, deployments and ETAs)
and its manual described a ladder the app does not have.

## The fix
- `unmetGates` (`_shared/rank_gates.ts`) is the app's open-gates rule, ported; one fixture both sides read.
- The streak freshness read moved to `_shared/streak_fresh_read.ts`; the rank cron's `freshStreaks` wraps it unchanged.
- `getPromotionStatus` returns the ladder with each rung's gates and the user's own values (weeks from the onboarding
  stamp, the stored streak only while it is fresh, the IST gap, the stored deployments and total workouts, completion
  over the app's week rows), the next rank's name, and no time: every gate of the next rung reads `met: null`, because
  the snapshot's `eta_next_promotion` is the one source of the next rank's time, open gates and binding constraint.
- The manual's rank text (ladder, reading order, ceremony examples, codes, address block) is generated from `LADDER`,
  `GATES` and `formatPromotionCeremony`, so it cannot drift from the rule.
- The congrats push names the session count as a record and promises no next rank.

## Design change during review
Rounds 13 to 16 spent about half their folds keeping a tool copy of the next rank's time equal to the snapshot's. Round
17 removed that copy (feedback "remove the mechanism when rounds chase its symptoms"): the snapshot already carries the
chip's own number. Round 18 also removed the tool's `cadence` block (a second copy of `snapshot.cadence`, counted
differently, with no rank time left to use it).

## Stated
- The cloud copies (rank code, deployments, gap, stamp, stored streak, total workouts) can trail the device by one sync
  or lead it (the nightly cron writes the cloud rank first), so the tool's `current_rank_code` and `next_rank.code` can
  differ from the snapshot's; the manual says the snapshot wins.
- `streak_confirmed: true` passed `streakIsCurrent` (quieter than the app, two named residuals in `streak_fresh.ts`).
- Completion is read from cloud week rows and can trail the app's local box by a day; at the 2,500 ms deadline it is
  unavailable (quiet direction). A deadline-abandoned read keeps running in the background (read-only).
- A zoneless stamp (which the app would read, and a `timestamptz` never returns) is treated as absent by the tool;
  weeks then fall back to `public.users.created_at`, where the app uses the auth user's `createdAt`, and are louder; the
  manual calls them provisional (`stamp_readable` false).
- A missing cloud `last_workout_date` passes the gap gate (ruling e).
- The cron's `totalWorkouts` gate input is distinct log days where the app's is `total_workouts_done`: inert while no
  rung sets `totalWorkoutsAtLeast` (ledgered upstream_blocked, reopen_when a rung sets that gate).
- The app's `other_gates_open` (`nextRankView`) lists only the NEXT rung's open gates. Promotion walks the ladder
  bottom-up and stops at the first rung that fails (`RankService._qualifiedRankCode`, `rank_engine.ts
  highestQualified`). Every rung the user already holds is re-checked on today's values, so a lapsed held-rung
  gate stops the promotion while the next rung's `other_gates_open` is empty. Examples: an MCPO gap of more than 14
  days; an SD1 streak under 7 for a user at SubLt; PO or CPO deployments; MCPO completion. This is app-side
  behaviour and is not changed here. Step (4) of the manual says it in general, and the gap sentence says it for the
  gap (B-pass seat B F1; seat C F1 widened step (4) from gap-only).
- `unmetGates` treats a gate field as set with `!= null`, so a field the table sets to `undefined` is unset, as Dart's
  null is (B-pass seat A F4; the table holds no `undefined`).
- `rankGateWords` throws on an unknown gate key when the module loads (B-pass seat B F3). This is deliberate: a new
  gate must get its words before the manual can be built, and the rank manual test pins the throw.
- The congrats push's session count is `total_workouts_done`; the ceremony row's is the cron's distinct days.
- OFF restores the old manual and tool text, which promise ETAs the tool no longer returns (founder ruling (c): the old
  shape was the defect; removal OI-552).
- Readers of the removed tool output: the handler, its description and the `scenario_cadence` text (parity pairs), the
  manual's `:252` / `:435` lines (pairs), the test pins (removed with the export), registry `getPromotionStatus` note,
  `tools/registry.ts:59`, the ON golden (re-captured). Nothing in the app parses tool output.

## Mutations
37 mutants, each applied (present-check before the run), each red; the harness reports LOAD-ERROR separately and none
loaded badly:
- rank_gates.ts (8): non-finite weeks passing, `<` to `<=` on the streak, `>` to `>=` on the gap, a null completion
  passing, `!= null` to `!== undefined`, firstOnly ignored, an unknown code empty, the gate's weeks dropped.
- streak_fresh_read.ts (6): a failed veto user not unknown, a failed schedule read stale, no sort, no 56-day floor, no
  future cut, the retry delay not passed down.
- getPromotionStatus.ts (14): the next rung judged, the streak / completion `met` override dropped, an unreadable stamp
  used, deployments 0, the total rounded, a missing profile achieving rungs, a missing profile naming a next rank,
  Capt reading completion, a truncated log read counted, the freshness retry left at its default, a confirmed 0 read
  as stale, a required-read error swallowed, the deadline timer not cleared (it first SURVIVED Deno's leak check; a
  test that records every set and cleared timer now reddens it).
- captain_manual.ts (6): the gate table parameter ignored, an unknown gate key accepted, officer weeks not in years,
  `>= 104` to `> 104` on the window, the SD2 ceremony weeks, "or rank" on every group.
- the cron wrapper (3): the smallest-gate filter dropped, unknown counted as fresh, the raw date passed as `last`.

B-pass fold round (`docs/reviews/l4b2b-rank-server-bpass.md`), 6 more mutants:
- a1, the log read's soft deadline removed (the read hangs): RED.
- a3, the cron's `!(streak >= 7)` filter put back as `streak < 7`: RED (a NaN streak is asked).
- a2, a rejected completion branch mapped to `null` instead of `"unavailable"`: SURVIVED. It is equivalent today:
  `loadCompletionInputs` catches a throwing rpc and fails the user, so the branch does not reject. The mapping is
  defensive, and the test pins the observable outcome (a throwing bounds rpc reads unavailable).
- b1 (two mutants): the gap sentence reverted to "blocks MCPO while it lasts", and step (4) reverted to "every gate
  holds and the app promotes at its next check". b2: the both-null, non-Capt clause dropped from step (1). All three
  RED: the rank manual test and the ON golden each fail.

Seat C (fresh, on the fix round 23dd1eac), 2 more mutants:
- c1: step (4) put back to the gap-only wording. RED.
- c2: the log deadline set to 1e9. RED by assertion. Before seat C F2 this test only hung; it now races the call
  against a 2,000 ms guard.

## Live record
Merged as PR #400 (merge commit `f398a4f6`, CI green). A GitHub Actions outage dropped the first push's run, and
reopening the PR started CI about an hour later. Recorded with the 4e-i-a landing (the 4d-iii precedent).

Deployed 2026-12-03 at about 01:00 IST, from `main` `f398a4f6`, through the host shell (`emit_payload.js`,
`deploy_via_api.js`). `verify_jwt` was read live first, and each function's value is unchanged.

| Function | Before | After | verify_jwt |
|---|---|---|---|
| ai-proxy | v125 | v126 | false |
| ai-media-proxy | v41 | v42 | true |
| weekly-report | v49 | v50 | true |
| proactive-coach-promotion | v25 | v26 | false |
| evaluate-rank-promotions | v31 | v32 | false |

Every function answered an anon-key Bearer with its own 401 (booted; no 503).

The `evaluate-rank-promotions` dry run (`{"dry_run": true}` from SQL with the cron secret, request `d88592e3`) returned
`evaluated 50, promoted 0, streak_read 0, streak_fresh 0, would_promote_users 0, would_promote_by_rank {}`. That is
identical to the 17:10Z baseline taken before the deploy.
