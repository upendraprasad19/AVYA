---
bug_id: d4b7e2
date: 2026-12-30
batch: free-template-limit
tier: m_fix
status: fixed
blast_radius: account
symptom: >
  Found by a plan review, not reported. After a restore in a session that is already open, MY TEMPLATES on Train keeps the list from before it until a restart, and a count on that list is too low.
concept: workout_templates
sot_registry_entry: workout_templates
writers:
  - { file: lib/core/services/sync/sync_workout.dart, method: "the template restore (a raw box put)", line: 2405 }
readers:
  - { file: lib/features/train/providers/train_provider.dart, method_or_widget: "TemplatesNotifier.build", line: 3568 }
hive_key_prefix: "workoutBox tmpl_"
hive_key_formula: "tmpl_<uuid>"
sync_methods: []
restore_methods: [_restoreWorkoutTemplates]
cloud_table: workout_templates
cloud_columns: [name]
contract_test_path: test/features/train/free_template_limit_behavioral_test.dart
related_bugs: [b3c9d4, 9c8958]
recurrence: >
  The class of 9c8958 and b3c9d4: a provider that reads a box once, and a write from outside that nobody tells it of. Same fix as the other readers: it watches restoreCompletedTickProvider.
ist_handling: "none: no day is computed."
cross_account_guard: "unchanged: the provider watches authUserIdTokenProvider."
provider_invalidations: "templatesProvider rebuilds on restoreCompletedTickProvider."
telemetry_op_types: none
forbidden_patterns_checked: >
  No second count of templates beside the list Train shows.
proposed_fix: >
  TemplatesNotifier watches restoreCompletedTickProvider.
regression_test_planned: >
  test/features/train/free_template_limit_behavioral_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "train_provider.dart." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the test puts six more rows in a real box behind the provider and reads nine after the restore tick, three before it." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "none." }
impact_analysis: >
  Only what Train lists after a restore, and the free limit of seven that is counted on it.
---

# Templates restored in an open session are not listed

See the front matter and `docs/plans/2026-12-30-free-template-limit.md`.

## Break

Without the watch, `a restore's templates are listed and counted at once` is red: one test of the file.
