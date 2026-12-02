---
bug_id: 4b2a7c
date: 2026-12-02
batch: coach-parity-l4b2a
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, the coach/app one-rule initiative), not reported by a user. The coach snapshot's rank keys
  were a second derivation of what the app shows (plan "4b" defect R7). `eta_next_promotion` was computed by
  `_getEtaNextPromotion` from a cadence projection (`at_current_cadence` / `at_plan_cadence`), not the number the
  rank chip shows (`RankService.getNextRank().daysUntilEligible`); it returned "cannot estimate" for every rank with a
  completion gate and hard-coded deployments 0. `next_rank` (`_getNextRankFromLadder`) had its own copy of the gate
  walk: no gap or completion gate, no deployments in `current_state`, weeks of service from the snapshot's data
  window. `current_rank.total_workouts` counted `wlog_` keys, not `progress.total_workouts_done` (the rank rule's
  count and the Profile number). And `getCurrentRank()` swallows a read failure into SD2, so a broken read showed as
  "next rank SD1".
concept: >
  A second derivation of what the app already decides (the initiative's class; founder standing rule 2026-11-30:
  a coach number reuses the app's own rule, a difference is a defect, ruling (c)).
sot_registry_entry: >
  server_rank_rules: readers added (rank_rules.dart nextRankEta / nextRankBindingConstraint / inputsNotReadyReasonOf,
  RankService.nextRankView / totalWorkoutsDone / _unmetGates, AiSnapshotBuilder.nextRankSnapshotOf /
  etaNextPromotionOf); three fixtures (rank_ladder_fixture.json, rank_eta_fixture.json,
  rank_unmet_gates_fixture.json). rank_monotonic_current_code: the snapshot reader names nextRankSnapshotOf.
writers:
  - { file: lib/core/services/rank_service.dart, method: "evaluateAndPromote — profile.current_rank_code (unchanged)", line: 75 }
  - { file: lib/features/train/services/workout_completion_bookkeeping.dart, method: "afterCompletion — progress.total_workouts_done / last_workout_date (unchanged)", line: 104 }
  - { file: lib/features/onboarding/providers/onboarding_provider.dart, method: "completeOnboarding — profile.onboarding_completed_at (unchanged)", line: 581 }
readers:
  - { file: lib/core/services/rank_rules.dart, method: "nextRankEta / nextRankBindingConstraint / inputsNotReadyReasonOf (new, pure)", line: 59 }
  - { file: lib/core/services/rank_service.dart, method: "getNextRank — the chip, now through nextRankEta", line: 250 }
  - { file: lib/core/services/rank_service.dart, method: "nextRankView (new) — one rankEvaluationInputs call, the chip's number, the open gates", line: 278 }
  - { file: lib/core/services/rank_service.dart, method: "totalWorkoutsDone (new) — the tolerant count read", line: 365 }
  - { file: lib/core/services/rank_service.dart, method: "rankEvaluationInputs — streakDays hand-off, viewWeeks", line: 527 }
  - { file: lib/core/services/rank_service.dart, method: "_unmetGates (new) — the rule's gate walk; _qualifies = firstOnly isEmpty", line: 617 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "buildAiContext — next_rank / eta_next_promotion from one view", line: 264 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "nextRankSnapshotOf / etaNextPromotionOf (new)", line: 1607 }
hive_key_prefix: profile
hive_key_formula: "userBox['profile']['current_rank_code' | 'onboarding_completed_at'], userBox['progress']['total_workouts_done' | 'last_workout_date' | 'deployments_complete']; unchanged keys, new readers."
sync_methods: none changed.
restore_methods: none changed (the not-ready reason reads SyncService.restoreSettledForCurrentUser through rankEvaluationInputs).
cloud_table: none read or written by this change (the snapshot is pushed as before).
cloud_columns: none.
contract_test_path: test/contracts/server_rank_rules_parity_test.dart
related_bugs: [4b1e7d, b9f4d2, 3a7b9f, 8b1f3d, c7d4e2, 5b8e3d]
recurrence: >
  The initiative's class (Landing 3a 5b8e3d and 3b c7d4e2 did the same for the schedule and the numbers), not a
  recurrence of a fixed bug. 4b-i (4b1e7d) supplied the rank inputs this reads (rankEvaluationInputs, the write
  guard). Known-good fix applied: the coach reads the app's own function; the pure rule gets ONE fixture both sides
  run (the TS port of nextRankEta and the binding rule lands in 4b-ii-b over the same fixtures).
ist_handling: >
  No new date arithmetic. Weeks of service and the MCPO gap come from rankEvaluationInputs (4b-i: rankServiceDaysOf,
  daysSinceLastWorkoutIst over IST date keys, nowWall() / istTodayStr() seams). Tests run under TZ=Asia/Kolkata.
cross_account_guard: >
  Reads only the open Hive session (userBox profile / progress) through UserRepository and RankService; no cloud read.
provider_invalidations: >
  None new. The snapshot is built per send; the chip keeps RankService.onStateChanged.
telemetry_op_types: >
  recordNonFatal reasons rank_service_next_rank_view (the view's catch), rank_service_next_rank_view_completion (a
  completion read that threw on the view's path), rank_service_total_workouts_done (a throwing progress read).
forbidden_patterns_checked: >
  No new Hive key; no `DateTime.now().difference`; no cast of a stored count (`v is num ? v.toInt() : 0`); no second
  copy of the gate table (the hand mirror test/rank_service/server_client_parity_test.dart is replaced by the
  ladder fixture read by both the Dart and the TS test); no user data in the repo.
proposed_fix: >
  rank_rules.dart gains nextRankEta (the chip's rule, now called by getNextRank), nextRankBindingConstraint and
  inputsNotReadyReasonOf. RankService gains _unmetGates (the rule's walk; _qualifies is its firstOnly form, so the
  promotion and the coach use one walk), nextRankView (sealed NextRankTop / NextRankFailed / NextRankReady) and
  totalWorkoutsDone. The snapshot builds next_rank and eta_next_promotion from ONE view, with the streak it already
  walked; eta_next_promotion joins trimKeepKeys; current_rank.total_workouts reads totalWorkoutsDone().
regression_test_planned: >
  test/contracts/server_rank_rules_parity_test.dart (three new fixtures), supabase/functions/_shared/rank_rules_test.ts
  (the ladder fixture against rank_engine.ts), test/rank_service/next_rank_view_test.dart (new: the walk's firstOnly
  and catchCompletion, provider precedence, every view state, the streak hand-off, the chip-equality property grid,
  totalWorkoutsDone), test/ai_coach/snapshot_keys_test.dart (rewritten rank tests), test/contracts/
  ai_snapshot_budget_trim_test.dart (the ETA survives a tight trim).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "rank_rules.dart, rank_service.dart, ai_snapshot_builder.dart. 75 affected test files (922 tests) green under TZ=Asia/Kolkata; flutter analyze whole project in the gate loop." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "Read only: next_rank_view_test.dart and snapshot_keys_test.dart seed userBox profile / progress and read them through the service and the builder." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema read or change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No cloud read." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No Edge Function change (rank_rules_test.ts is a test of rank_engine.ts, unchanged); nothing to deploy." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None touched (the cron's port of the ETA is 4b-ii-b)." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "None touched." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "None touched." }
  - { tier: 12, name: client_to_server_contract, status: fixed_in_this_batch, evidence: "The snapshot keys the server texts read: next_rank / eta_next_promotion change shape; server_text_snapshot_paths_test (in the affected set) green; the coach texts that name them are rewritten in 4b-ii-b." }
impact_analysis: >
  Platform tier (`blast_radius_from_diff.dart` over the diff's paths: rank_service.dart and the snapshot builder).
  App only; no server change, no deploy. The coach's rank keys change shape until 4b-ii-b rewrites the server texts
  that name the old ones (see "Window").
---

# 4b2a7c: the coach is told the next rank the app shows (OI-538 Landing 4b-ii-a)

## What was wrong

Defect R7 of the plan (`docs/plans/2026-12-01-coach-parity-l4.md`, "## 4b", Defects), with the rest as in the symptom.
The chip (`getNextRank`) and the coach (`_getEtaNextPromotion`) answered "when is my next rank?" by two different
rules, and the coach's version could not see three of the six gates.

## The fix

As in `proposed_fix`; the normative spec is the plan's "4b-ii-a normative spec" (rounds 10 to 12). The snapshot keys:

- `next_rank`: `{code, display, requirements, current_state: {workouts, weeks}, remaining, binding_constraint}`.
  `requirements` / `remaining` carry exactly the keys whose gate is set (`workouts`, `streak_days`, `weeks`,
  `deployments`); `remaining.weeks` uses the walk's weeks (0 when unknown, as the chip does); `current_state.weeks` is
  null when weeks of service are unknown. Null at the top rank; `{inputs_not_ready: 'read_failed'}` when the read threw.
- `eta_next_promotion`: `{other_gates_open, days_until_eligible, days_capped (only when true), inputs_not_ready}`,
  `other_gates_open` first. `days_until_eligible` is the chip's number in every stamp state (ruling (c) with no
  exception, round 10 A10-F1); `inputs_not_ready` is `stamp_absent` / `restore_unsettled` / null.

## Build deviations from the converged spec (stated)

- **Fewer keys, same facts.** The spec put the ETA, `days_capped`, `other_gates_open` and the not-ready pair in
  `next_rank` too, and the pair as `inputs_not_ready` (bool) + `inputs_not_ready_reason`. Measured on the heavy
  fixture of `coach_snapshot_schedule_as_shown_behavioral_test.dart`, the kept set (`trimKeepKeys`, never trimmed)
  came to 7,654 characters, over Landing 3a's 7,500 bar. Built: each fact once (in `eta_next_promotion`, which is
  kept), `days_capped` only when true, and the pair as one key (`inputs_not_ready`: the reason or null). Kept set
  measured at 7,471. No fact the spec sends is lost. **Corrected by the B-pass (seat B F3):** 7,471 is the lightest
  rank state (SD2, no `earned_at`). With the rank keys at their largest (every current rank, an `earned_at` stamp, a
  4-digit count, the guard holding) the same heavy week measures up to 7,555 (current rank PO), over the bar. Landing
  3a's own plan states the rule for that case ("above 7,500 the exercises go to the first two sessions only"), which
  3a never reached. It is now applied at run time (`AiSnapshotBuilder.capKeptSessionExercises`, `keptSetLimit`
  7,500): only a snapshot whose kept set is over the limit loses the exercise lists of its third and later
  `weekly_sessions` entries (name and dates stay); a lighter one is unchanged. Worst case after the rule: 7,498.
- **The promotion's workout count is read tolerantly (B-pass seat A F2).** `rankEvaluationInputs` now reads the count
  through `totalWorkoutsDone()` (the spec's A12-F2 choice: one read for the rule and the coach), so a stored double is
  truncated and any other value is 0, where the old `as int?` cast threw and `evaluateAndPromote` promoted nobody. No
  real rung sets `totalWorkoutsAtLeast` and the writer stores an `int`, so no promotion decision changes; the count in
  `rank_promotions.trigger_metadata` would read the truncated value for such a row.
- **`read_failed` vs the chip.** On a read failure the coach is told `read_failed`; the chip (`getNextRank`, through
  `getCurrentRank`) shows SD2's next rank. The coach is QUIETER than the chip there (it claims no number), the one
  stated difference; the chip is left as it is (a display, never a write).
- **The `settleRankInputs` helper** (spec: `test/helpers/rank_inputs_ready.dart`) was not needed: every affected file
  (`grep` of `buildAiContext`, the rank symbols and the trimmer, 75 files, 922 tests) is green, and the tests that
  assert the rank keys seed the stamp and the last workout day themselves or assert the not-ready reason.

## Two workout counts (stated)

`current_rank.total_workouts` and `next_rank.current_state.workouts` are now `progress.total_workouts_done` (the rank
rule's count, a monotonic counter, the Profile number). The promotion tool `getPromotionStatus` reads distinct
workout-log days instead; 4b-ii-b renames that tool's key `distinct_workout_days` and the manual names which is which.
Both are the app's own numbers; they answer different questions.

## Window until 4b-ii-b

Until 4b-ii-b lands, the manual (`captain_manual.ts`, its rank lines) still asks for the cadence ETAs the snapshot no
longer carries and has no line for the new keys (`other_gates_open`, `days_until_eligible`, `inputs_not_ready`). A
coach on this app build gets the right facts under the old wording. No write depends on it (no coach tool writes a
rank). Pre-launch (every account is a test account): accepted, `upstream_blocked`, `reopen_when: store launch` if
4b-ii-b has not landed by then.

## B-pass (review `docs/reviews/l4b2-rank-coach-bpass.md`)

Two fresh seats on `43f4ab81` (A: the rule and the view; B: the snapshot, the docs, the cites). No P0 or P1. Fixed
here: A-F1 a promotion-walk test (`testQualifiedRankCode` with MCPO's gap open and a counting, throwing completion
read: `CPO`, 0 calls; the seat's survivor `_qualifies` with `firstOnly: false` is now red); A-F2 stated above; A-F3
the `_unmetGates` doc and the unmet-gates fixture comment give the real order (weeks at the first of its two checks);
B-F1 / B-F2 the SD1 rung's `requirements` / `remaining` / `current_state` and `display` asserted (both seat survivors
red now); B-F3 the size rule above; B-F4 `snapshot_contract.yaml`'s three data-window `writer_line`s (stale on `main`
already) point at the real writes; B-F5 `ai_service.dart`'s never-drop comment names `eta_next_promotion`. A-F4 (one
telemetry event per coach message while a completion scan keeps failing) and B-F6 (the folded not-ready key) are
accepted as stated.

## Mutations (rule 21)

A harness applied each mutant, checked that it applied (exactly one match, the new text present), ran
`next_rank_view_test.dart`, `snapshot_keys_test.dart`, `server_rank_rules_parity_test.dart`,
`ai_snapshot_budget_trim_test.dart` and `rank_card_eta_test.dart` under `TZ=Asia/Kolkata`, then restored the file; a
file that failed to load is reported as LOAD-ERROR, never red (none did).

- `rank_rules.dart`: the streak factor 1.75 -> 1.5; the larger term -> the smaller; `capped` never set; the cap 365 ->
  366; the weeks term at `>= 0`; the tie (`>=` -> `>`); the fallback order with completion before gap; no fallback;
  `restore_unsettled` kept as the long telemetry string. All red.
- `rank_service.dart` `_unmetGates`: `firstOnly` ignored; `weeks` listed twice; a null gap blocks; the gap at `>=`;
  `catchCompletion` always on (the promotion walk would swallow a throw); `catchCompletion` never on; an unknown code
  empty; the `total_workouts` clause dropped (synthetic gate rows). `_EvalState`: the override wins over the provider.
  All red.
- `nextRankView` / inputs: the streak hand-off ignored; a failure read as top; the view without `catchCompletion`
  (first run SURVIVED: no test made the view's completion read throw; a seam `debugCompletionRateProvider` was added
  and the test now first proves the seam reaches the rule, since the repo's own read over an empty box also lists
  completion, which a seam-unwired mutant then exposed as a second survivor; both red after); `other_gates_open`
  keeping `streak`; an unknown code read as Capt; `totalWorkoutsDone` reading only an `int`; the rule's
  `totalWorkouts` hard-wired to 0 (first run SURVIVED: no test read `next_rank.current_state.workouts`; the snapshot
  test now asserts it, red); `viewWeeks` as the walk's 0; the chip's streak override ignored. All red at the end.
- Snapshot: `current_rank.total_workouts` 0; `remaining.weeks` from the nullable weeks; `days_capped` always sent; a
  failed ETA null; the deployments requirement dropped; the trimmer's keep entry for `eta_next_promotion` removed. All
  red.
- **Equivalent, stated:** (1) the binding fallback order with `gap` before `deployments`: no rung sets both gates, so the
  two never compete (`total_workouts` is set by no rung either); the order that matters on the real table, `gap`
  before `completion` (MCPO), is red above. (2) The snapshot building the view WITHOUT its walked streak: the view's
  default reads the same `currentStreak()` walk, so the numbers match; the hand-off keeps it one walk, and it is pinned
  by presence (`snapshot_keys_test.dart`, the whole two-statement sequence, whitespace-insensitive), which reddens on
  that mutant. (3) The ETA cap `>` vs `>=`: 365 is reachable only as the cap, so the two are equal by construction;
  the 364 / 371 fixture rows pin the cap itself.

Counts: 35 harness mutants plus the trimmer keep entry (run by hand). First run: 32 mutants, 28 red and 4 SURVIVED
(the gap / deployments order, the view without `catchCompletion`, the rule's `totalWorkouts` at 0, the snapshot
without its walked streak). Final: every mutant red except the gap / deployments order (equivalent, stated); the
walked-streak mutant is equivalent in value and red only on its presence pin; the cap `>=` mutant was not run
(equivalent by construction).

Fix round (after the B-pass), the same harness, each applied, confirmed and restored: `_qualifies` with `firstOnly:
false`; the snapshot's weeks requirement at `> 1`; `display` as the code; the size rule not called; the size rule
keeping three sessions; the size rule firing on every snapshot. 6 of 6 red.
