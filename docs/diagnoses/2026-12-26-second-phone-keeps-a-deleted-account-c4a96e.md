---
bug_id: c4a96e
date: 2026-12-26
batch: second-phone-sign-out
tier: l_fix
status: fixed
blast_radius: account
symptom: >
  After an account deletion a second phone goes on showing the data and keeps its files, and so does the phone itself when the app was closed while the server was deleting (OI-763, part 2).
concept: account_deletion_asked_by
sot_registry_entry: account_deletion_asked_by
writers:
  - { file: lib/features/profile/screens/delete_account_screen.dart, method: "_onConfirmDelete (DeletionAsked.remember; forget through stillThere)", line: 107 }
  - { file: lib/core/services/deleted_account_watch.dart, method: "DeletedAccountWatch.attach (forget at a renewed session)", line: 104 }
readers:
  - { file: lib/core/services/deleted_account_watch.dart, method_or_widget: "DeletedAccountWatch._look", line: 143 }
  - { file: lib/features/auth/services/leave_deleted_account.dart, method_or_widget: "leaveDeletedAccount", line: 16 }
hive_key_prefix: "configBox account_deletion_asked_by, disable_deleted_account_watch"
hive_key_formula: "fixed keys; the value is the user id"
sync_methods: []
restore_methods: []
cloud_table: null
cloud_columns: []
contract_test_path: test/contracts/deleted_account_clears_the_other_phone_behavioral_test.dart
related_bugs: [c753b1, c8f1d3, a8d3f5]
recurrence: >
  Not the same bug again. The same fact as c8f1d3: nothing in the native app reacts to the end of a session. c753b1 taught the delete screen to understand `user_not_found`; here the rest of the app learns it. The clearing goes through the gate of a8d3f5.
ist_handling: "none: no day is involved."
cross_account_guard: "leaveDeletedAccount leaves a user who signed in meanwhile alone, and the sign-out's own TeardownGate asks again before each step."
provider_invalidations: "as after every sign-out: the owner of the open boxes changes."
telemetry_op_types: "failure only: deleted_account_watch, deleted_account_watch_attach, deletion_asked_write (recordNonFatal)."
forbidden_patterns_checked: >
  No clearing on `signedOut` alone: a session ended elsewhere must keep unsent data. No second sign-out: AuthNotifier.signOut does it.
proposed_fix: >
  Listen for a refused renewal, ask the sign-in service whose the last token is, clear on user_not_found, or when the token has run out and this phone asked for the deletion itself.
regression_test_planned: >
  test/contracts/deleted_account_clears_the_other_phone_behavioral_test.dart, test/features/profile/account_deletion_test.dart, test/features/profile/delete_account_screen_test.dart
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "a new watch, a new clearing step, three lines in the delete screen, the web reload waits." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "the test looks at the box files on the disk before and after." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "none." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "none." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "none." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "none." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "none." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: verified, evidence: "GoTrue v2.195.0, run locally: a deleted user's renewal is 400 refresh_token_not_found and their token 403 user_not_found; an ended session 400 refresh_token_not_found and 403 session_not_found; a token that ran out 403 bad_jwt." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the same answers, fed to the real sign-in library in the test." }
impact_analysis: >
  Only a phone whose session is refused is touched, and it is cleared only for an account that is gone. An ordinary ended session costs one more question to the sign-in service.
---

# A second phone keeps the data of a deleted account

See the front matter and `docs/plans/second-phone-sign-out.md`.

## Breaks

Seventeen breaks on a copy; without a break the two test files are green (40 tests). One stayed green at first (the clearing after a recovery): the sign-out of that test left the files in place, a real one empties them. It does so now.

| Broken | Tests red |
|---|---|
| the note is enough without an answer | 5 |
| a token that ran out is enough without the note | 2 |
| the note says nothing | 1 |
| an answer that the account is there leaves the note | 2 |
| an ended session is an unknown answer | 1 |
| the switch in the box a sign-out empties | 2 |
| the switch not read again | 1 |
| no limit for the waiting page | 1 |
| cleared after any finished sign-out | 1 |
| cleared after a recovery | 1 |
| a failed web wipe not noted | 1 |
| the failures of an earlier wipe stay | 1 |
| the outcome not passed on | 1 |
| nobody is asked who signed in | 1 |
| no sign-in screen | 1 |
| the own sign-out not looked at | 1 |
| the identity let go under a new user | 1 |

Thirteen more after the second review (three test files, 83 tests; all green without a break):

| Broken | Tests red |
|---|---|
| asked with the token of the sign-in | 1 |
| a renewal forgets whoever asked | 1 |
| a switch that cannot be read is off | 1 |
| the watch runs beside the own deletion | 1 |
| who signed in is not asked again after the opening | 1 |
| cleared although the user is still open | 1 |
| a file that cannot be deleted is not noted | 1 |
| the leftovers of an earlier wipe stay when nobody is open | 1 |
| always said to be cleared | 1 |
| no time to read on the web | 1 |
| the note stays when the sign-in service knows the user | 1 |
| the note stays when the server refused | 1 |
| asked without the last token | 1 |

Sixteen more after the code review (the same three files, 89 tests; all green without a break). "The held look comes a second time" stayed green at first: the start of the next deletion threw it away as well. That second place is gone.

| Broken | Tests red |
|---|---|
| a 401 says that the account is there | 16 |
| the held look is thrown away | 2 |
| looked at although the phone is clear | 1 |
| the held look comes a second time | 3 |
| the watch still stands back after the deletion | 18 |
| the watch runs beside the own deletion | 2 |
| only the last refusal is waited for | 1 |
| a note that cannot be written stops the deletion | 1 |
| an answer for one takes away the note of another | 1 |
| a sign-out that threw is called finished | 1 |
| a reload that fails is not reported | 1 |
| a failed web wipe not noted | 1 |
| a file that cannot be deleted is not noted | 1 |
| the leftovers of an earlier wipe stay | 1 |
| a wipe with nobody open forgets the leftovers | 1 |
| the screen always says the phone is clear | 1 |
