---
bug_id: b83d17
date: 2026-12-26
batch: coach-injury-tags
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The coach's injury swap hands an injured user an exercise the library marks unsafe for that injury (lower back: Front Squat), and leaves marked exercises in the plan (OI-403).
concept: Which exercises an injury rules out.
sot_registry_entry: exercise_injury_tags
writers:
  - { file: assets/data/exercise_library.json, method: "injury_contraindications of each row", line: 1 }
readers:
  - { file: lib/features/ai_coach/services/injury_swap_planner.dart, method_or_widget: "InjurySwapPlanner.plan (planned row)", line: 132 }
  - { file: lib/features/ai_coach/services/injury_swap_planner.dart, method_or_widget: "_findSubstitute", line: 333 }
  - { file: lib/shared/repositories/plan_engine/exercise_selector.dart, method_or_widget: "_isContraindicated", line: 1027 }
  - { file: lib/shared/repositories/exercise_repository.dart, method_or_widget: "queryV4", line: 502 }
hive_key_prefix: "exerciseBox (library id), schedule_, profile"
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: test/contracts/coach_injury_swap_tags_behavioral_test.dart
related_bugs: [d30de7, 81a2dd, d8f4b2]
recurrence: >
  The class of 81a2dd, in the same function: the app picks the exercise here and skipped a rule the plan follows (there the equipment, here the injury tags). The known-good fix is used again: the planner applies the plan's own rule, and names what it cannot replace.
ist_handling: "unchanged: istDateStr per day."
cross_account_guard: "unchanged: the open profile and boxes."
provider_invalidations: "unchanged: the dispatcher's."
telemetry_op_types: none.
forbidden_patterns_checked: >
  No second copy of the rule: two old copies were folded into one function. plan_generator.dart is untouched.
proposed_fix: >
  InjuryVocab.isContraindicated is the one rule; the planner uses it for what leaves the plan (the part's token) and for a substitute (the token and the injuries in the profile). The substitute is the best row of the app's own library: same kind, core list for the level, same movement, same muscle, no heavy lift for a lighter one, curated list.
regression_test_planned: >
  test/contracts/coach_injury_swap_tags_behavioral_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "injury_swap_planner.dart, injury_vocab.dart, exercise_selector.dart, exercise_repository.dart." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the tests put a day, a profile and the shipped library into real boxes and read the plan." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "the tool's sentence names the marked exercises too; live with the next ai-proxy deploy, which needs its own go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "the payload is unchanged." }
impact_analysis: >
  A PRO user who tells the coach about an injury: more exercises leave the plan than before, and every substitute from the library is safe for the injury. Plans made by the generator do not change.
---

# The coach's injury swap ignored the injury tags

See the front matter and `docs/plans/coach-injury-tags.md`.

Breaks of the ranking, each run alone in a copy, all red (one or two tests): skills allowed, jumps allowed, the level ignored, the movement ignored, the movement before the level, the curated list ignored, a community copy offered, no look-up by name, the last of equals instead of the first. The unbroken copy: 50 green.

After the second review, each run alone in a copy, all red (one or two tests; the unbroken copy: 10 green): the level from the key nobody writes, conditioning drills allowed, jogging on the spot allowed, the kind ignored, the movement as strong as the kind, the unit ignored, a community copy in the look-up by name, any impact but plyometric allowed, the category ignored.

After the code review the order of preference was rebuilt, and each step has a test. Eighteen breaks, each run alone in a copy (the unbroken copy: 11 green):

| Broken | Tests red |
|---|---|
| kind ignored | 3 |
| kind as strong as the level | 1 |
| the level asked of drills too | 1 |
| level ignored | 3 |
| an easier core list does not count | 1 |
| without a level: advanced | 1 |
| the phase ignored | 1 |
| movement ignored | 2 |
| muscle ignored | 2 |
| heavy lifts not held back | 1 |
| no lift more demanding at all | 1 |
| the curated list is a set | 1 |
| the type ignored | 1 |
| the unit ignored | 3 |
| yoga is no mobility | 1 |
| the category cardio is strength | 1 |
| no look-up by name | 1 |
| a community copy in the look-up | 1 |
