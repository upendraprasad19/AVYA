---
bug_id: e84d1a
date: 2026-12-14
batch: remove-telegram-coach (CI red on PR 513 and on main at 2de79e3d5)
status: fixed
tier: m_fix
blast_radius: platform
related_bugs: [b76754, d4c7a1]
recurrence: "Same class as b76754 and d4c7a1 (a test reads the wall clock through code under test). New in this file: the other look-back in it, bodyweightTrendSignal, already used nowWall()."
symptom: |
  From 2026-12-14 the three plan-generator sweep shards 2/5, 4/5 and 5/5 failed on main (run 49226997549, a test-and-docs-only merge) and on PR 513, in titration_plateau_gate_{build_muscle,general_fitness,lose_fat}_test.dart. The pinned "mixed under-bottom" counts moved (general_fitness: expected 2611, got 2617; build_muscle: 3995 to 3992). The same code passed on 2026-12-13.
concept: history_analyzer_lookback_clock
sot_registry_entry: not_applicable
writers:
  - { file: test/plan_generator/plan_audit/history_sim_lib.dart, method_or_widget: "HistorySim.logHistory writes exlog_* rows in the weeks before the pinned today (the last one 2 to 4 days before it)", line: 106 }
readers:
  - { file: lib/shared/repositories/plan_engine/training_history_analyzer.dart, method_or_widget: "weakMuscles 84-day cutoff", line: 45 }
  - { file: lib/shared/repositories/plan_engine/training_history_analyzer.dart, method_or_widget: "demotedExercises 84-day cutoff", line: 376 }
hive_key_prefix: "exlog_, schedule_ (read only)"
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/history_analyzer_clock_seam_test.dart
ist_handling: ["The cutoff is still the device instant minus 84 days; nowWall() is DateTime.now() in release."]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Not applicable: no write, and the boxes read are unchanged."
forbidden_patterns_checked:
  - { pattern: "DateTime.now()", absent: true, scope: "lib/shared/repositories/plan_engine/training_history_analyzer.dart" }
proposed_fix: |
  Both cutoffs read nowWall(), the clock seam, instead of DateTime.now(). The titration gate already pins that clock to 2026-11-16, so its window no longer moves. No pin was re-measured.
regression_test_planned: |
  test/contracts/history_analyzer_clock_seam_test.dart: each function with the clock pinned in 2020 (rows just before it count) and in 2099 (rows of the real present do not).
mutation_proof: |
  Rule 21. Before the fix all 4 cases were red. With only weakMuscles fixed, the 2 demotedExercises cases stayed red. With both fixed, the 4 cases and the swap-demoted contract pass, and titration_plateau_gate_general_fitness_test.dart passes again with its old pins.
impact_analysis: |
  Release behaviour is identical: setTestClock is a no-op in release, so nowWall() is DateTime.now(). Only debug and test builds with a pinned clock now move the two windows with it.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "training_history_analyzer.dart two cutoffs; contract test and gate test green." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "Test writes exlog_ and schedule_ rows and reads them through both functions." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed by this fix." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# The history analyzer read the raw clock

`weakMuscles` and `demotedExercises` cut history off at 84 days before `DateTime.now()`. The titration gate simulates a history around a pinned 2026-11-16, so from 2026-12-14 the earliest simulated rows fell outside the real-clock window and the muscle shares changed. `nowWall()` is the existing seam for this.
