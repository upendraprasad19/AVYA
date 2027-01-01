---
bug_id: c1e616
date: 2026-12-16
batch: coach-one-rule-b1
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  The 8 pm and 9 pm pushes say "N exercises left in <workout>" from _shared/partial_day_count.ts, a hand copy of the app's
  partial-day rule with no fixture shared with a Dart test: a change to the app's rule would leave the pushes counting the old way.
concept: Rule 25 (coach and app use one rule), OI-616. No behaviour change; the missing guarantee is the defect.
sot_registry_entry: partial_day_count_rule
writers:
  - { file: supabase/functions/_shared/partial_day_count.ts, method: "countPartialDay, the port (unchanged)", line: 57 }
readers:
  - { file: lib/features/train/services/coach_day_completion.dart, method_or_widget: "plannedExerciseLoggedName, the extracted pure core of loggedNameForPlannedExercise (current name, then swapped_from)", line: 132 }
  - { file: lib/features/train/services/coach_day_completion.dart, method_or_widget: "decideCoachDay / plannedExercisesOf", line: 60 }
hive_key_prefix: exlog_
hive_key_formula: "WorkoutWriteService.exlogKey(date, name): lower-cased, trimmed name; unchanged."
sync_methods: [none]
restore_methods: [none]
cloud_table: workout_log_exercises
cloud_columns: [exercise_id, workout_log_id]
contract_test_path: test/contracts/partial_day_count_parity_test.dart
related_bugs: [c97729, c1e597]
recurrence: >
  Rule-25 class (OI-538 4f-i B-pass inventory). Known-good fix: one fixture both sides read.
ist_handling: not_applicable (no date logic changes; the loader's IST week read is unchanged).
cross_account_guard: not_applicable (pure functions).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  The accept callback keeps `value is Map && accept(value)` (the chat snapshot's rule); the server may be quieter only for a
  reason in the fixture's closed list and is never louder (asserted both ways).
proposed_fix: >
  Extract plannedExerciseLoggedName (pure); fixture partial_day_count_fixture.json with app {planned, logged, decision}, server
  {planned, logged, left} | null and a relation (equal | quieter:stale_plan_guard). The registry rows are `test:`, not pinned:
  the pushes reach countPartialDay through loadPartialDays (_shared/partial_day_loader.ts), so T3b cannot see the import.
regression_test_planned: >
  test/contracts/partial_day_count_parity_test.dart (15 cases + the accept path), supabase/functions/_shared/partial_day_count_test.ts
  fixture test. Existing coach_day_completion_rule_writer_to_reader_test.dart and active_workout_logged_in_chat_behavioral_test.dart
  green (80). MUTATION PROOF (self-attested, applied once, match count confirmed, restored): the swapped_from arm dropped in
  plannedExerciseLoggedName: 1 Dart test red; dropped in the port: 2 Deno tests red.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "byte-identical extraction; existing tests green." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the Hive lookup and its accept test moved into the hasLog closure unchanged." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes; the rule reads existing columns only." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no server code changes; only a test. No deploy." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "the OneSignal call is unchanged; only its text or audience is decided here." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "the 8 pm / 9 pm jobs are unchanged." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture drives the app's own functions and the port." }
impact_analysis: None for users; a future change to either side's rule now turns a test red.
---

# Partial-day count: one fixture

See the front matter.
