---
bug_id: c752d4
date: 2026-12-25
batch: delete-account-with-meals
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  "Delete account" fails for every account that has ever logged a meal: the app shows its general error, delete-account answers 500 auth_delete_failed, the account stays. An account without a meal is deleted.
concept: Account deletion against the triggers of the meal sync (migration 181), OI-752.
sot_registry_entry: nutrition_slot_sync
writers:
  - { file: supabase/migrations/181_nutrition_slot_sync.sql, method: "nutrition_logs_tombstone_trg(): AFTER DELETE on nutrition_logs, reads public.users and writes the marker with the caller's rights", line: 506 }
  - { file: supabase/migrations/181_nutrition_slot_sync.sql, method: "nutrition_log_items_rev_trg(): AFTER INSERT, UPDATE or DELETE on nutrition_log_items, updates nutrition_logs with the caller's rights", line: 476 }
readers:
  - { file: supabase/functions/delete-account/index.ts, method_or_widget: "admin.auth.admin.deleteUser: the sign-in service runs DELETE FROM auth.users as supabase_auth_admin", line: 419 }
hive_key_prefix: not_applicable (server only)
hive_key_formula: "not_applicable (server only)"
sync_methods: []
restore_methods: []
cloud_table: nutrition_logs
cloud_columns: [user_id, date, meal_type, rev, entries]
contract_test_path: test/contracts/account_delete_with_meals_test.dart
related_bugs: [a6c4e2, c7d4f1, 72ea41, b4e2a9, e8a1c3, d5b2f8]
recurrence: >
  A new cause of an old symptom. Account deletion failed four times before, each time inside the function (72ea41 its first version, b4e2a9 a missing column, e8a1c3 the sign-in check, d5b2f8 the log after it). This is the first time the database refuses. The shape is c7d4f1's: what the owner may do says nothing about the role that does it.
ist_handling: not_applicable (no date key changes).
cross_account_guard: "the two functions keep the caller's rights, so no policy is stepped over; the check shows that the other user loses nothing."
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  Neither the owner's rights for the two functions nor table rights for the sign-in service's role (both would work, and give more than one statement needs); no secret and no user's id in the check's output beyond made-up ones; the check refuses any address but this machine.
proposed_fix: >
  Both functions step aside for current_user = 'supabase_auth_admin' before they touch a table; the depth guard, which never fires in a cascade (the depth is 1 there), goes. Two CREATE OR REPLACE FUNCTION. Rejected: owner's rights, rights for the role, deleting the meals in the Edge Function; reasons in docs/plans/delete-account-with-meals.md section 3.
regression_test_planned: >
  scripts/ci/delete_account_check.py in the required CI job on a throwaway Supabase with the live structure: a row in every table that hangs on a user (52, read from the structure), once with every column filled and once with the required ones only, both deleted through the sign-in service; the two triggers for the user and for our server; the owner's deletion. test/contracts/account_delete_with_meals_test.dart pins the newest text of the functions, ci_integration_job_on_pr_test.dart the step. 34 cases, each as it should be: see below.
touched_layers_checked:
  - { tier: 1, name: client_code, status: verified, evidence: "delete_account_screen.dart shows a general error for the 500 and changes nothing locally; no app code is changed. That it reports nothing is OI-753." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "server only; the app clears its boxes after a success alone." }
  - { tier: 3, name: postgres_schema, status: fixed_in_this_batch, evidence: "two function bodies, proven on Postgres 17.6 with the live structure and GoTrue v2.195.0; live since migration 225 (2026-12-26), both bodies read back by md5." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live 2026-12-25: 27 of 67 accounts have a meal; the three refused test accounts deleted themselves after the apply, no row left." }
  - { tier: 5, name: migrations_applied, status: verified, evidence: "live holds 225, its stored text equal to the file (md5)." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "delete-account is unchanged; its order of steps is OI-753." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no job deletes a user." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "unchanged; both functions keep the caller's rights." }
  - { tier: 9, name: storage, status: verified, evidence: "a refused deletion has already erased the user's files: OI-753." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: verified, evidence: "the sign-in service itself, in the version live runs, is part of the check." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "live before: 200 without a meal, 500 with one; the same two answers rebuilt on the throwaway stack, 200 for both with the fix; live after it: 200 for three accounts with meals." }
impact_analysis: >
  Everybody who logged a meal, from 23 November 2026 to the live apply, and only in the moment they want to leave. No data of anybody else was touched. Every account is a test account, the app is in no store.
---

# An account with logged meals could not be deleted

The front matter holds the facts, `docs/plans/delete-account-with-meals.md` the reasons.

**How it was found.** After the live check of the weekly report four test accounts asked the app's own function to delete them. One had no meal and went; three had meals and stayed.

**Why nothing had shown it.** The migration was checked as the owner of the database, who may read and write everything. The one step that would have found it, a throwaway user deleted through the sign-in service, stood in the check's file as a step "by hand", and nobody wrote down that it was done. The guard for the cascade had a comment that sounded right and was never true.

**Breaks, each applied alone on the throwaway stack, checked to have applied, and put back:** the live text; each half of the fix alone; each guard for everybody; each guard for all but the app; the question about a missing user gone; a new table that refuses by a link to the user, and by a link to a template; a trigger that asks for a column which may stay empty; a table in another schema; a trigger on a session of the sign-in service; one for a column that is empty; one for an optional link that is set; a table that goes on naming the user; a partitioned table that refuses; a column that names a user without a link, as an id and as text. Nineteen, all red. Four tables stop the check with what to do: one that takes one row for all users, a closed list of values, no primary key, a link of the user's over two columns. Ten harmless new ones stay green: a parent with a text key, two links that need a person, two people who must differ, a row that stays without a name, a child of such a row, a parent that stays by one link and goes by another, a needed link to an empty list, names that need quotes, a partitioned table, a link over two columns far from any user. The thirty-fourth is the unbroken structure. Ten more in a copy, of the check's own end, of its look at the addresses and of the step that calls it: each makes a test red.

**Live.** Live since 2026-12-26 06:55 IST (migration 225): a meal deleted over the interface left its marker, then three test accounts with meals deleted themselves, 200 each, no row left. Their meals held no single foods, and the one food added by hand was refused for a wrong column name in the script, so the trigger on the foods is proven on the throwaway stack only (the same text, by md5).
