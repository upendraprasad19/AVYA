---
bug_id: 2f7b90
date: 2026-12-26
batch: new-user-walk
tier: m_fix
status: fixed
blast_radius: account
symptom: >
  A new user on the web app: the word of the confirmation link is gone after four seconds; "Export My Data" does nothing; the Progress Review says "Your logs have not finished loading on this phone" until the next start; fields with a frame inside their frame, and some twenty wrong texts and distances (OI-772).
concept: What a new account sees between the sign-up and its first evening with the app.
sot_registry_entry: streak_decay_restore_settled_marker
writers:
  - { file: lib/core/services/restore_health.dart, method: "firstReload", line: 194 }
  - { file: lib/features/auth/screens/sign_in_screen.dart, method: "the listener (AuthStatus.info on the sign-up step)", line: 205 }
  - { file: lib/features/profile/services/share_user_data_export.dart, method: "shareUserDataExport", line: 17 }
  - { file: lib/core/theme/bare_input_decoration.dart, method: "InputDecoration.bare", line: 8 }
readers:
  - { file: lib/core/services/sync_service.dart, method_or_widget: "ownLogsBackForCurrentUser", line: 2550 }
  - { file: lib/features/profile/screens/profile/export_data.dart, method_or_widget: "_exportData", line: 7 }
hive_key_prefix: "unchanged; the reload writes what every start writes"
hive_key_formula: "unchanged"
sync_methods: [syncWorkoutData]
restore_methods: [restoreAndHealForRetry]
cloud_table: null
cloud_columns: []
contract_test_path: test/onboarding/reload_after_onboarding_test.dart
related_bugs: [a34ce6, d4e8a2, a1f9c4]
recurrence: >
  Next to a34ce6 (who may say "your own logs are back"): that repair asks the marks of a reload that ended, and a new account has none. No recurrence of a repaired fault; the export, the fields and the notice have no entry in the index.
ist_handling: "none; the date of birth is shown as stored."
cross_account_guard: "the first reload goes through RestoreHealth like a retry: a change of account forgets that it is owed, and one that began for another account says nothing."
provider_invalidations: "unchanged: the end of the reload's heal repaints the tabs."
telemetry_op_types: [restore_retry, export_data]
forbidden_patterns_checked: >
  No Supabase call in a widget, no setState for shared state, no regex lookbehind in lib/. The JSON export still reads keys by name (progress_photos_not_exported_test).
proposed_fix: >
  One reload once the new account's rows are in the cloud, with the guards of a retry; the sign-in step with a lasting line; the export from memory in a browser and a word on failure; `.bare` for a field in a box of its own; a snackbar and a hint colour in the theme; the words put right.
regression_test_planned: >
  test/onboarding/reload_after_onboarding_test.dart, test/auth/sign_up_confirmation_notice_test.dart, test/profile/share_user_data_export_test.dart, test/sync/restore_health_test.dart, test/nutrition/protein_cheat_sheet_test.dart, test/widgets/new_user_walk_details_test.dart, test/features/ai_coach/message_limit_cache_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "tests above; the screens looked at again in a web build." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the reload is restoreAndHealForRetry, which every Retry runs, started by RestoreHealth with the same guards." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no server code." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "the mail itself is unchanged." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "one more reload per new account, of an account that holds a profile and a plan; no new field." }
impact_analysis: >
  One small reload more for each new account. Everybody else sees the looks and the words only.
---

# What a new user meets on every screen

See the front matter and `docs/plans/new-user-walk.md`.

## Breaks

On a copy, over the test files of this change; without a break all are green.

| Broken | Tests red |
|---|---|
| the line also shown on the sign-in step | 1 |
| the line stays when another address is typed (0 at first; the test now goes on to that address) | 1 |
| no "send it again" beside the line | 1 |
| the sign-up form stays | 1 |
| the export written to a file in a browser | 2 |
| an export that fails without a word | 2 |
| chicken for a vegetarian | 1 |
| another number than the food list has | 4 |
| the same foods for everybody | 1 |
| a frame inside the frame of a field with the cursor in it | 1 |
| the default look of the short messages | 1 |
| the handle of a sheet at its left | 2 |
| the health sheet over the whole screen | 1 |
| the days left rounded down | 1 |
| the stats step's buttons at the end of the page | 1 |
| the message counter cleared with nobody signed in | 1 |

After the first plan review (five test files, 69 tests, green without a break; each break turns its own file red):

| Broken | Tests red |
|---|---|
| the first reload waits like a retry | 1 |
| it is not tried again when the app comes back | 2 |
| a tap starts it | 1 |
| it comes again after it ended well | 2 |
| the next account owes it | 1 |
| no reload at the first landing | 1 |
| no reload after the ten-second retry | 1 |
| a reload although the logs are back | 1 |
| the phone's export file stays empty | 1 |
| three eggs with the grams of two | 3 |
| a hint as bright as text | 1 |

After the second plan review:

| Broken | Tests red |
|---|---|
| ten days left of seven | 1 |
| the sheet rounds the days down again | 1 |
| the browser's file without its name | 1 |
| the retry writes for whoever is signed in | 1 |
| the health sheet does not scroll | 1 |

After the code review (four test files, 56 tests, green without a break):

| Broken | Tests red |
|---|---|
| a stopped reload pays the debt of the first one | 1 |
| a failure is said on a page that is gone | 1 |
| the notice of the mail is not read out | 1 |
| the first reload runs for whoever is signed in | 1 |
