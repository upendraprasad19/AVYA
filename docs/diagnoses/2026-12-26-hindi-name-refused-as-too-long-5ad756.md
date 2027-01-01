---
bug_id: 5ad756
date: 2026-12-26
batch: names-counted-as-seen
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  None reported. From the code: a name of an own exercise or a template with, say, 40 Hindi letters is refused with "must be 60 characters or less", although the field let it in.
concept: The length of a name, OI-756. The field counts characters as a person sees them, the rule counted UTF-16 units.
sot_registry_entry: train_number_field_bounds
writers:
  - { file: lib/features/train/repositories/workout_repository.dart, method: "createCustomExercise and createTemplate: both ask customNameError before they store", line: 1353 }
readers:
  - { file: lib/core/services/custom_exercise_rules.dart, method_or_widget: "customNameError, shownLength", line: 57 }
  - { file: supabase/functions/_shared/custom_name_rules.ts, method_or_widget: "the port, asked by createCustomExercise.ts and createCustomTemplate.ts", line: 30 }
  - { file: lib/core/services/template_names.dart, method_or_widget: "templateBuilderNameMaxLength (does the stored name fit the field)", line: 127 }
hive_key_prefix: custom_exercise_
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: user_custom_exercises
cloud_columns: [name]
contract_test_path: test/contracts/custom_name_parity_test.dart
related_bugs: [e7a4d1]
recurrence: >
  No recurrence: the rule (OI-604, c3f604/d4f604) counted units on both sides alike from its first day, and its fixture pinned that count for emoji. Found by the second plan review of e7a4d1.
ist_handling: "not_applicable (no date)."
cross_account_guard: "not_applicable (a pure rule)."
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  No second count: field and rule on the phone use one package, and the fixture binds the server's count to it. A bound on the units stays, so a name cannot grow without end; 600 units are at most 1,800 bytes, under the 2,700 an index entry may have.
proposed_fix: >
  shownLength on both sides (characters in Dart, Intl.Segmenter in TypeScript); customNameError: at most 60 shown characters and 600 units.
regression_test_planned: >
  test/contracts/custom_name_parity_test.dart and supabase/functions/_shared/custom_name_rules_test.ts over one fixture; test/features/train/custom_exercise_sheet_bounds_test.dart: what the field lets in is saved. Breaks: see the end of this file.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "custom_exercise_rules.dart, template_names.dart; dart analyze without an error or a warning." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the sheet's test reads the stored row: the 60 letters as they were typed." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "backups/live_schema_columns.json and the migrations: the names are text without a length; the unique indexes of 057, 064 and 145 take an entry of about 2,700 bytes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no row is changed." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "the port changes with the next deploy of ai-proxy, which needs the founder's go; until then the coach refuses such a name as today. The finished port ran in the public image of the server's runtime (1.79.1, 1.84.1): every case as the fixture says." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none involved." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none involved." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none involved." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one fixture read by both sides." }
impact_analysis: >
  Whoever names an exercise or a template in Hindi or another script with signs, or with emoji. A Latin name is counted as before.
---

# A shorter Hindi name was refused as too long

See the front matter and `docs/plans/names-counted-as-seen.md`.

**Breaks of the server's rule, each applied alone in a copy, checked to have applied, and put back: 9, all caught** by the six tests of `custom_name_rules_test.ts`: units again; no bound on the units; that bound one off, or 601; the count one off; code points; words; "and" for "or"; the bound on the units asked of the name with its blanks (this one stayed green at first; the first plan review found it, and a case for it is in the fixture now).
