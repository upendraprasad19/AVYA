---
bug_id: d7a3f0
date: 2026-12-23
batch: as4a3-burn-correction-input (found while listing the readers of the stored tdee)
status: fixed
blast_radius: account
related_bugs: []
recurrence: "Not a known one. The bug history has no entry for this notice; the class is a rule that compares with one of two numbers (the burn) and is worded, and used, as if it were the other (the target)."
symptom: |
  Never reported; found by reading. A user on a Cut whose calorie target is held up by the least the app plans (1,200, or 1,500 for a man) can have a target ABOVE the formula's burn. When they eat exactly that target on 4 of the last 7 days, the coach is told "Goal: fat loss. Calories above maintenance 4 of last 7 days." Example: a woman of 45, 40 kg, 145 cm, desk job, 3 days: burn 1,096, target 1,200. Rare today; a burn correction (AS4a-3) makes the case common for small users, because it lowers the burn and not the floor.
concept: goal_drift_notice
sot_registry_entry: not_applicable
writers:
  - { file: lib/core/utils/bmr_calculator.dart, method_or_widget: "calculateTargets: the floor raises daily_calories and leaves tdee", line: 260 }
readers:
  - { file: lib/features/ai_coach/services/pattern_detector.dart, method_or_widget: "_goalDrift", line: 329 }
  - { file: lib/features/ai_coach/services/ai_snapshot_builder.dart, method_or_widget: "_getCoachNotices, which hands the sentence to the coach", line: 1069 }
hive_key_prefix: profile
hive_key_formula: "userBox['profile'], fields tdee and daily_calories"
sync_methods: []
restore_methods: []
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/goal_drift_floor_behavioral_test.dart
ist_handling: []
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "Unchanged: the detector reads the open session's boxes."
forbidden_patterns_checked:
  - { pattern: "a second copy of the 1,200 / 1,500 floor", absent: true, scope: "lib/features/ai_coach" }
proposed_fix: |
  A day counts when it is above both numbers. Where the target is under the burn, the usual case, nothing changes; without a stored target it is the burn alone, as before.
regression_test_planned: |
  Real rows and the real detector: at, under and one calorie over a target that stands above the burn; the usual case at and one over the burn; no target and a target of 0; another goal.
mutation_proof: |
  Three mutants of the one comparison in pattern_detector.dart (`cal > limit`), each run against test/contracts/goal_drift_floor_behavioral_test.dart on 2026-12-24: `cal > tdee` (the code before the fix) reddened 1 of 2 tests, `cal > target` 1, `cal >= limit` 2.
impact_analysis: |
  Only users with the goal lose_fat reach the rule. The sentence goes to the coach's snapshot; no screen prints it. The server has no copy of the rule (grep of supabase/functions for the sentence and for a comparison with tdee).
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "pattern_detector.dart, one limit in place of tdee." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "Behavioural test over real boxes; both fields are written together by every target write." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "No column read or written." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "No change." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "None for this fix." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "No Edge Function changed; none has the rule." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: verified, evidence: "The notice is one string in the coach's snapshot; its shape is unchanged." }
---

# The coach was told of overeating on days a user kept to their target

`_goalDrift` compared a day's calories with the burn (`tdee`). For a small user on a Cut the least the app plans can stand above that burn, so keeping to the target looked like drift. A day now counts when it is above both.
