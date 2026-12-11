---
bug_id: 5f1c9e
date: 2026-12-11
batch: snackbar-persist-and-slot-delete-sync (founder phone and web walk 2026-12-11, bug 1 of 2)
status: fixed
tier: m_fix
blast_radius: feature
symptom: >-
  On the phone (Android 1.0.0+51) the "Meal deleted" bar with UNDO stayed at the bottom across every tab and never went away. Later an accidental tap on that
  UNDO restored an item deleted long before: in the cloud it came back with its original id and creation time (nlog_2026-12-11_lunch_b9b6dcf7, created
  12:58:44 PM IST, slot revision 4 written 1:08:52 PM IST).
concept: food_log_delete_with_undo
sot_registry_entry: food_log_delete_with_undo
writers:
  - { file: lib/features/nutrition/screens/nutrition_screen.dart, method: "_deleteMeal UNDO bar (10 s) and the delete-confirm UNDO bar (5 s): SnackBar(duration:, action:) without persist", line: 786 }
  - { file: lib/core/services/nutrition_write_service.dart, method: "deleteLog -> _rememberDeleteOwner (the stash and the owner record had no lifetime)", line: 604 }
readers:
  - { file: lib/core/services/nutrition_write_service.dart, method: "restoreLastDeleted / restoreFoodLog via _deleteOwnedByCurrentOwner", line: 701 }
hive_key_prefix: nlog_
hive_key_formula: "unchanged: nlog_<IST date>_<slot>_<8 hex> (+ _n occurrence)"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: nutrition_logs
cloud_columns: [none changed]
contract_test_path: test/contracts/undo_window_behavioral_test.dart
ist_handling:
  - { file: lib/core/services/nutrition_write_service.dart, line: 768, fn: "not applicable: the undo window is an elapsed-time bound on the device clock, not a date key" }
provider_invalidations: "None added: restore keeps its existing _invalidateNutritionProviders call; a refused restore writes nothing."
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged: _deleteOwnedByCurrentOwner still requires equal non-null owner hashes; the window is one more refusal in front of it."
forbidden_patterns_checked:
  - { pattern: "SnackBar( with action: and no persist: false", absent: true, scope: "lib/ (scripts/check_snackbar_action_persist.dart)" }
proposed_fix: >-
  Two parts, one root cause. (1) Every SnackBar with an action says persist: false (six sites: nutrition_screen 786 and 955, diet_plan_screen 454,
  progress_photos_screen 261, active_workout/swap_sheets 252, active_workout/screen 167), so the bar obeys its duration. A new gate
  scripts/check_snackbar_action_persist.dart (scan in scripts/snackbar_persist_lib.dart) fails any SnackBar( whose own arguments hold action: and not
  persist: false, so a new action bar cannot forget it. (2) The undo stash now has a lifetime: deleteLog stamps the delete time next to the owner record and
  _deleteOwnedByCurrentOwner refuses once it is older than kUndoWindow (30 s; a clock stepped back reads as expired). Both restore paths go through it, so a
  late tap on any bar that outlives its time restores nothing. The bars last 5 to 10 s; 30 s leaves room for a bar that is still fading.
  SDK side (outside the repo, read on the VPS): material/snack_bar.dart:303 `persist = persist ?? action != null` and material/scaffold.dart:622 `if (snackBar.persist) return;`
  inside the duration timer, so the duration is ignored.
  Verified before fixing: Flutter 3.41.4 is the pinned SDK (.fvmrc, .github/workflows/test.yml:55); persist: was used 0 times in lib/. Other sites are harmless on
  a late tap: SHARE AS PDF and GO PRO only open a share and a paywall; the two active-workout UNDOs resolve the exercise by name, check mounted and are
  cleaned up when the workout ends.
regression_test_planned:
  - test/contracts/undo_window_behavioral_test.dart (inside the window restores, 3 h later restores nothing and writes nothing, for restoreLastDeleted and restoreFoodLog; the 30 s edge; a clock stepped back is expired)
  - test/widgets/action_snackbar_dismisses_test.dart (pins the SDK default: an action bar without persist: false stays 60 s past a 10 s duration; with persist: false it is gone after 11 s)
  - test/scripts/snackbar_action_persist_lib_test.dart (scan truth table, strings and comments blanked, the real tree has no action bar without persist: false and the scan sees more than 100 bars) and test/scripts/snackbar_action_persist_e2e_test.dart (the real script exits 1 / 0 / 1)
  MUTATION PROOF (self-attested, each applied and confirmed with grep -c, none a compile error; M2 was read to be an assertion failure, "Expected: false Actual: true"): window always open (4 red); no negative-age guard (1 red); edge < instead of <= (1 red); the window call removed from the owner check (4 red); the real nutrition_screen site without persist: false (1 red, the real-tree test); the scan never flags (6 red); persist: true accepted (1 red); strings and comments not blanked (2 red); action: matched at any depth-1 name (SURVIVED the first test set; the real SnackBar parameter actionOverflowThreshold was added as a fixture and killed it, 1 red); colon check dropped (1 red); main() never fails (1 red); the empty-tree guard dropped (1 red). Review round 1 (P2): the scan missed the SnackBar.new( spelling; the regex now accepts it and a test covers it; with that branch removed 1 test reddens (grep -c confirmed it applied). Review round 2 (two surviving mutants in the blanker): raw-string handling off (raw = false) and the ${...} interpolation branch disabled both stayed green; a raw-string fixture and an interpolation-with-quote fixture were added and each mutant now reddens 1 test. The gate on the unfixed tree named exactly the 6 sites.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "six SnackBar sites, nutrition_write_service.dart undo window, the new gate; whole-project flutter analyze shows 0 warnings or errors; the four new test files pass." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "a refused restore writes nothing: the undo_window test asserts the nlog_ keys are empty after a late UNDO." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema touched." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "read-only: the cloud rows of the founder test (lunch rev 4, 2 entries, 07:38:52 UTC) match the restored-old-item account; nothing written." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "No function." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
  - { tier: 12, name: client_to_server_contract, status: not_applicable, evidence: "Client only; the restore's push is unchanged." }
related_bugs:
  - OI-653  # snackbars do not go away on the founder's iPhone web app: its case ("Added to your foods") has no action, so this cause does not explain it
recurrence: >
  Not a recurrence: grep of docs/diagnoses/INDEX.md for snackbar and persist found no earlier diagnose. Nearest classes: OI-493 Landing B (the undo stash holds only
  the latest delete, so a stale UNDO is a no-op) closed the wrong-row case but gave the stash no lifetime. This batch closes that. Bug class 2.140 (a cooldown
  written as now - stamp < window stays frozen after a backwards clock step) applies to the new window and is handled.
impact_analysis: >-
  Every UNDO and action bar now goes away on its own (5 to 10 s). A tap on an old bar can no longer put an old delete back. Reaches users with the next APK and web
  deploy. No data change.
---

# Action snackbars never went away (5f1c9e, OI-676)

Flutter 3.41.4 gives a `SnackBar` with an `action` `persist = true` by default and a persistent bar ignores its `duration`. The app set no `persist:` anywhere, so all
six action bars stayed until tapped. The UNDO stash had no lifetime either, so the late tap restored a delete from hours earlier.
