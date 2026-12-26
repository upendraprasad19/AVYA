---
bug_id: a61f0c
date: 2026-12-26
batch: seven-exercise-texts
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  Seven exercises of the library say their amount in another unit than the one they are counted in, so a plan or a swap asks for a Dead Bug of 9 seconds ("8-10 each") or a Bear Crawl of 20 ("20 meters") (OI-766). Found by the first plan review of docs/plans/swap-by-type.md (P3-4).
concept: The default amount of a library exercise, in the unit its logging_type counts.
sot_registry_entry: exercise_library_schema
writers:
  - { file: scripts/add_library_batch_c_v15.js, method: "the default_reps stage (defaultRepsRow)", line: 451 }
  - { file: lib/core/services/seed_service.dart, method: "_exerciseLibraryVersion", line: 213 }
readers:
  - { file: lib/shared/repositories/plan_engine/session_budget.dart, method_or_widget: "SessionBudget.timedItemSeconds", line: 160 }
  - { file: lib/shared/repositories/plan_engine/exercise_selector.dart, method_or_widget: "the planned row's reps", line: 1072 }
  - { file: lib/core/services/swap_service.dart, method_or_widget: "ownPrescription", line: 183 }
  - { file: lib/features/train/screens/active_workout/swap_sheets.dart, method_or_widget: "_showExercisePickerSheet", line: 43 }
hive_key_prefix: "exerciseBox (library id)"
hive_key_formula: "unchanged"
sync_methods: []
restore_methods: []
cloud_table: exercise_library
cloud_columns: [default_reps]
contract_test_path: test/contracts/library_seed_v33_upgrade_behavioral_test.dart
related_bugs: [e41d80]
recurrence: >
  None: no diagnosis names a library text in another unit than its row. Next to it, a swap that kept another measure's numbers (e41d80).
ist_handling: "none: no date is read or written."
cross_account_guard: "none: the library is the same for every account."
provider_invalidations: "none: the seed runs before the first screen."
telemetry_op_types: none.
forbidden_patterns_checked: >
  The library file is the importer's output, never edited beside it; no type changes, so no log or record changes its unit. plan_generator.dart is untouched.
proposed_fix: >
  The seven texts say the amount in the row's own unit, from its rep_range (Ankle Circles: a short hold for each foot); library version 33; a hold picked in a running workout comes in seconds, as a planned one; the cloud copy follows with the next seed migration.
regression_test_planned: >
  test/contracts/library_seed_v33_upgrade_behavioral_test.dart, test/scripts/library_media_importer_test.dart, test/contracts/exercise_library_cloud_seeded_test.dart, test/features/train/exercise_name_unique_screen_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "exercise_library.json and the version in seed_service.dart; a check over all 872 rows finds none left." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "a v32 box ends at v33 in a real box; days already planned keep their text." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column changes." }
  - { tier: 4, name: postgres_data, status: fixed_in_this_batch, evidence: "read live after the apply: the seven texts are in, and the 936 rows without default_reps have the checksum they had before." }
  - { tier: 5, name: migrations_applied, status: fixed_in_this_batch, evidence: "226, 2026-12-26 18:51 IST, with the founder's go; backups/applied_migrations.json." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no server function reads default_reps of a library row." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "none." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "exercise_library_cloud_tuples_match_test.dart holds the file and the seed migration equal; green with the generated file in place." }
impact_analysis: >
  New plans, swaps and templates ask for a fitting time for six holds and for 20 to 30 reps of Mountain Climber. Which exercises are picked and how many sets does not depend on the text.
---

# Seven exercises said their amount in another unit

See the front matter and `docs/plans/seven-exercise-texts.md`.
