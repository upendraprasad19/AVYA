---
bug_id: d4c7a1
date: 2026-12-04
batch: coach-parity-l4e-ii-a2-i
status: fixed
blast_radius: feature
symptom: >
  CI on PR 418 (run 47174751501, 2026-12-03 18:32 UTC = 2026-12-04 00:02 IST) went red in Unit Tests shard 1/4 on two
  tests no file of the PR touched, both green on the same branch about an hour earlier:
  (1) server_text_snapshot_paths_test.dart "the built snapshot the fixture reaches every conditional key": "branch
  'seven_day_nutrition' did not run ('hello')"; (2) diet_plan_strategy_screen_test.dart "a swap sheet opened before a
  regeneration changes nothing": "precondition: the stale pick is not already in the plan". Both reproduce locally on
  2026-12-04 IST and pass after the fix.
concept: >
  A test clock pinned to a day (setTestClockTo, or the real date feeding a seed) while the code under test reads the
  real clock: the test is right only while the real date stays near the pinned one, and turns red on a fixed day.
sot_registry_entry: none (no writer/reader contract changed; the clock seam is lib/core/utils/ist_date.dart nowWall).
writers:
  - { file: test/contracts/server_text_snapshot_paths_test.dart, method: "setTestClockTo(_clock), _clock = 2026-11-27 04:30 UTC (the fixture's meals are _day(offset) of that clock)", line: 542 }
  - { file: lib/features/nutrition/screens/diet_plan_screen.dart, method: "seed = dietPlanSeed(DateTime.now(), _regenerations) when no override", line: 330 }
readers:
  - { file: lib/features/nutrition/repositories/nutrition_repository.dart, method: "getDailyMacros: final now = DateTime.now() (now nowWall()), the 7-day window of the snapshot's seven_day_nutrition branch", line: 140 }
  - { file: lib/features/nutrition/repositories/nutrition_repository.dart, method: "four more real-clock windows (257, 337 getWeightHistory, 369 sleep, 419 hydration), now nowWall()", line: 257 }
  - { file: test/nutrition/diet_plan_strategy_screen_test.dart, method: "the swap-before-regeneration test's precondition, now on a pinned seed", line: 979 }
hive_key_prefix: none (read side only).
hive_key_formula: unchanged.
sync_methods: none.
restore_methods: none.
cloud_table: none.
cloud_columns: none.
contract_test_path: test/contracts/nutrition_repository_clock_seam_test.dart
related_bugs: [b7c2d9, c4a5f0, c7d4e2]
recurrence: >
  Yes: the clock-dependence class (memory feedback-clock-dependent-tests-class: "a test clock pinned to the day the
  test is written equals the device clock and goes red the next morning"; diagnose b7c2d9, a clock seam coverage gap;
  c4a5f0, real-clock races). c7d4e2 (Landing 3b) wrote the snapshot test with the clock pinned to 2026-11-27; the
  repository's real-clock 7-day window still reached that day until 2026-12-03 and not from 2026-12-04. Known-good
  fix (b7c2d9): the reader reads the seam (nowWall), release-identical; a seeded screen test pins its seed.
ist_handling: >
  nowWall() is the device wall clock in production (ist_date.dart), so the five windows are unchanged in a release
  build; under a test clock they follow it. The diet seed is DateTime(2026, 12, 3).hashCode, dietPlanSeed's formula
  for the day the test last passed (TZ pinned to Asia/Kolkata in CI and locally).
cross_account_guard: n/a (no write, no read outside the session's boxes).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No DateTime.now() left in nutrition_repository.dart (source pin); no test loosened (the snapshot test keeps its
  assertion; the diet test keeps its precondition and only fixes its seed).
proposed_fix: >
  (1) NutritionRepository's five windows read nowWall(). (2) The diet test sets debugDietPlanSeedOverride (the seam its
  sibling screen tests use) and resets it in addTearDown.
regression_test_planned: >
  test/contracts/nutrition_repository_clock_seam_test.dart: getDailyMacros under a clock pinned in 2020 finds a 2020
  meal (a real-clock window cannot), and a source pin (no DateTime.now(), five nowWall windows). The two failing tests
  themselves are the end-to-end proof.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "nutrition_repository.dart five windows on nowWall; the two failing tests pass; analyze clean." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the new test logs a meal through NutritionWriteService into the real nutrition box and reads it back through getDailyMacros." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no server code." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "no request shape changed (the snapshot's keys are unchanged)." }
impact_analysis: >
  Tests only in effect: a release build reads the same clock. main is red from 2026-12-04 00:00 IST on any run that
  reaches these two tests; this fix lands with PR 418.
---

# Pinned-clock fixtures rot at IST midnight

## What was wrong
Two tests depended on the real date while pinning another:
- The snapshot test pins the clock to 2026-11-27 and seeds meals around it; `getDailyMacros` computed its 7-day window
  from `DateTime.now()`. On 2026-12-04 the window started 2026-11-27 and the fixture's earlier meals, then its whole
  week, fell out: the `seven_day_nutrition` branch did not run.
- The diet test's plan picks follow `dietPlanSeed(DateTime.now(), ...)`; on 2026-12-04 the sheet's first alternative
  is also in the regenerated plan, so the test's precondition failed.

## The fix
- `NutritionRepository`: every `final now = DateTime.now();` (five windows) is `nowWall()`, release-identical.
- The diet test pins `debugDietPlanSeedOverride` to `DateTime(2026, 12, 3).hashCode` and clears it in `addTearDown`.

## Mutations
- `getDailyMacros` back to `DateTime.now()` (line 140, applied by `sed`, `grep -c` = 1, restored with `cmp`): both new
  tests red (the 2020 meal is outside the real window; the source pin counts it). A first version pinned 2030 and
  stayed green under this mutant (the window has no upper bound, so a future row passes either way); it was changed to
  2020.
- The diet test without the override: red on 2026-12-04 (the CI run and the local run before the fix).
- The snapshot test with the old `getDailyMacros`: red on 2026-12-04 (same).
