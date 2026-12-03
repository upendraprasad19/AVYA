---
bug_id: f6c1d8
date: 2026-12-04
batch: date-red-ci-dec4
tier: m_fix
status: fixed
blast_radius: feature
symptom: >
  From midnight IST on 2026-12-04 CI went red on every run (PR 419, step 5a, unrelated to it): unit-test
  shard 1 failed `server_text_snapshot_paths_test` ("branch 'seven_day_nutrition' did not run") and
  shard 3 failed `diet_plan_strategy_screen_test` ("a swap sheet opened before a regeneration changes
  nothing", precondition "the stale pick is not already in the plan"). Both passed at 23:40 IST on
  2026-12-03 on the same code (main run 47170330104) and fail locally after midnight IST. Neither
  test is wrong about production behaviour: each depends on the DAY.
concept: >
  Bug class 2.103 (clock-dependent tests; feedback class `feedback_clock_dependent_tests_class`): a
  reader mixes the clock seam with the device clock. (1) Five windowed reads of NutritionRepository
  read `DateTime.now()` while the coach snapshot's other readers use `nowWall()`; the test pins the
  seam to 2026-11-27, so its rows left the real clock's 7-day window at midnight IST on 12-04.
  (2) The diet plan seed is the DAY (`dietPlanSeed(DateTime.now(), n)`), so from 12-04 the Low carb
  plan holds the swap sheet's first alternative, which the test assumed it never did.
sot_registry_entry: not_applicable
writers:
  - { file: lib/features/nutrition/repositories/nutrition_repository.dart, method: "getDailyMacros, getProteinDeficitStreak, getWeightHistory, getSleepStats, getHydrationDeficitStreak: the window anchor `final now = nowWall();` (was DateTime.now())", line: 137 }
readers:
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method: "enrichContextForQuery seven_day_nutrition (getDailyMacros(days: 7)); every other reader of that builder already uses nowWall()", line: 585 }
  - { file: lib/features/ai_coach/services/pattern_detector.dart, method: "getDailyMacros(days: streak)", line: 207 }
hive_key_prefix: nlog_
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/nutrition/nutrition_repository_clock_seam_test.dart
related_bugs: [c4a5f0, c7a3e9, 39eb2a]
recurrence: >
  Recurrence of the clock-dependent-test class (feedback_clock_dependent_tests_class; diagnoses
  c4a5f0, c7a3e9, 39eb2a): a seam clock that equals the real clock on the authoring day hides a reader
  of the other clock until the day moves on. Cited prior fix pattern applied: pin the seam to a year
  the real clock is not in (2020) and an hour where the UTC and IST days differ.
ist_handling: >
  `nowWall()` is the instant (device-local semantics, honoring the test seam); the date keys are still
  `istDateStr(date)` through `_formatDate`, so no IST rule changes. In production `nowWall()` is
  `DateTime.now()`.
cross_account_guard: not_applicable — pure reads of per-user boxes; no write, no account state.
provider_invalidations: none
telemetry_op_types: none
forbidden_patterns_checked:
  - { pattern: "DateTime.now() in lib/features/nutrition/repositories/nutrition_repository.dart", absent: true }
proposed_fix: |
  (1) The five reads take `nowWall()`, the same seam every other coach-snapshot reader uses; production
  is unchanged (`nowWall()` is `DateTime.now()` without a test override). (2) The diet-plan swap-sheet
  test lists every alternative of the open sheet and taps the first one the regenerated plan does not
  hold, so it no longer depends on which day's seed built the plan; the guard it exists for (an
  alternative picked from a sheet opened before a regeneration must not land) is unchanged.
regression_test_planned: |
  test/nutrition/nutrition_repository_clock_seam_test.dart (new, 5 tests, seam pinned to 2020-06-10
  20:00Z = 2020-06-11 01:30 IST): one per read. test/nutrition/diet_plan_strategy_screen_test.dart (the
  swap-sheet test, now independent of the day).
mutation_proof: |
  Rule 21. (a) Each of the five reads reverted alone to `DateTime.now()`: 5 of 5 red, each in its own
  test, file restored byte-identical. (b) The production guard of the swap test, `epoch != _planEpoch`
  in `_applyPick`, removed: the rewritten test goes red (the stale pick lands), file restored.
impact_analysis: |
  Production: none (`nowWall()` equals `DateTime.now()` outside tests; the year-sim and dev panel that
  override the seam now see these five reads too, which is the point of the seam). Tests: the coach
  snapshot tests that pin the seam stop depending on the day. Other tests that pin `setTestClockTo` to
  2026-11-27 and read through a path that still uses the device clock would go red the same way; the
  full CI run after this fix is the sweep.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "nutrition_repository.dart (5 reads); two test files; flutter analyze clean; server_text_snapshot_paths_test, diet_plan_strategy_screen_test and the new test green after midnight IST (2026-12-04 00:12 IST run locally, red before)." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "Reads only; the new test seeds nlog_, healthBox weight / sleep / water rows and reads them back through the five functions." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "The coach snapshot path (seven_day_nutrition) is the reader: server_text_snapshot_paths_test builds the snapshot and now sees the seeded rows." }
---

# NutritionRepository read the device clock while its tests pinned the seam (CI red from 2026-12-04 IST)

CI turned red at midnight IST on 2026-12-04 for every PR. The two failing tests were found in the
logs of PR 419's run (shards 1 and 3), reproduced locally with `TZ=Asia/Kolkata` after midnight, and
traced to a clock mix (five repository reads) and a day-keyed plan seed (one test's precondition).

Writer / reader: see the front matter. The test that turned red,
`server_text_snapshot_paths_test.dart`, pins `setTestClockTo(2026-11-27 04:30Z)` and seeds nutrition
rows by `_day(offset)` from that seam; `getDailyMacros(days: 7)` cut at the REAL now minus 7 days, so
the rows dated 11-27 left the window when the real date reached 12-04 IST.

Sweep: the CI run of this branch is the enumeration of every other test that depends on the day (the
full suite runs after midnight IST now); any further failing test is fixed in this same branch by the same
pattern (pin the seam to 2020, read through the seam), never left for another batch.
