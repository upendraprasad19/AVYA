---
bug_id: c753b1
date: 2026-12-26
batch: delete-account-refusal-heard
tier: l_fix
status: fixed
blast_radius: catastrophic
symptom: >
  An account deletion that the database refuses leaves a user without files and subscription, with a sentence that names no address, and leaves us without any sign of it.
concept: What happens after an account deletion that was refused, or whose answer was lost, OI-753 and OI-431.
sot_registry_entry: account_delete_refused
writers:
  - { file: supabase/functions/delete-account/index.ts, method: "the handler: a refusal was a log line and the answer 500; now the watch of refused.ts writes the alert", line: 433 }
readers:
  - { file: lib/features/profile/screens/delete_account_screen.dart, method_or_widget: "_onConfirmDelete: was one general sentence and no report; now runAccountDeletion of services/account_deletion.dart", line: 102 }
hive_key_prefix: not_applicable (no box is read or written)
hive_key_formula: "not_applicable"
sync_methods: []
restore_methods: []
cloud_table: alerts
cloud_columns: [source, severity, summary, suggested_action, context_json]
contract_test_path: test/features/profile/account_deletion_test.dart
related_bugs: [c752d4, 72ea41, c4f1a7, f2c8d5]
recurrence: >
  The class "a failure nobody is told of". c4f1a7 was the same screen: a 401 read as the general sentence.
ist_handling: not_applicable (no date key).
cross_account_guard: "the alert names the caller's own id, taken from their checked token."
provider_invalidations: none.
telemetry_op_types: [delete_account_failed, delete_account_cleanup_failed]
forbidden_patterns_checked: >
  The alert holds the error's short code, never its message; the app's report holds the function's answer (a code and a request number). No address of a user, no token.
proposed_fix: >
  Server: a watch from the user's confirmation until the account is gone, which writes one critical alert for a refusal, a fault, or a deletion that does not end; an error of the last step is checked with the sign-in service first. App: the course of a deletion in a file of its own; a case and a sentence for each kind of failure; the sign-in service is asked when the answer says nothing; each step on the device on its own. The order of the server's steps stays, for the reason in docs/plans/delete-account-refusal-heard.md section 3.
regression_test_planned: >
  supabase/functions/delete-account/refused_test.ts and test/features/profile/account_deletion_test.dart (behaviour), test/features/profile/delete_account_screen_test.dart (what the screen hands in). Breaks: see the end of this file.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "delete_account_screen.dart, services/account_deletion.dart." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "still cleared only when the account is gone; a box that could not be cleared was never noticed (clearAllData returns it, the screen did not look) and has its own sentence now." }
  - { tier: 3, name: postgres_schema, status: verified, evidence: "alerts has every column that is written (migration 076)." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live 2026-12-25: account_deletion_log holds the deletions that succeeded and none of the refused ones." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "none." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "code only; the live version stays until its own deploy with the founder's go." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "none." }
  - { tier: 8, name: rls_policies, status: verified, evidence: "the alert is written with the server's key, like the one of the Play part." }
  - { tier: 9, name: storage, status: verified, evidence: "the purge stays before the deletion; reason in the plan." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "none." }
  - { tier: 11, name: external_services, status: verified, evidence: "Razorpay, Play and OneSignal steps are unchanged." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the answers and their codes are unchanged. The real function was run on this machine against PostgREST, GoTrue and Postgres: plain, refused twice, answer dropped, alerts down (plan section 4)." }
impact_analysis: >
  Every refused deletion since the function exists. The refusals of OI-752 were only possible to miss because of this.
---

# A refused account deletion was silent

See the front matter and `docs/plans/delete-account-refusal-heard.md`. Found with OI-752: three test accounts were refused, and the only trace was the answer in our own terminal.

**Breaks, on the code as it is now, each applied alone in a copy, checked to have applied, and put back: 94, all caught.** Server, 59: the look for an earlier alert without its source, its user, its state or its 24 hours, one that throws, one that is believed without an answer or never; what the alert holds, piece by piece; its weight, and the lighter one of a repeat; a hanging write called sent; twice for a request; a report that throws; the clock's 140 seconds, left running, or stopped without the state; an alert that comes late, waited for and settled; what is left behind after a deletion that went through; the three answers to "where is the user", and which refusals count as an answer; an error without a value; and in the function the watch not started right, not fed, not ended, the last step's throw not caught. App, 35: each case and each sentence's case; the sign-in service believed too much or too little; its ten seconds; an empty error; what is reported and what not; the steps that release the phone, left out, too late, stopping the others, or without their five seconds; what the screen does with each answer.

On the way two stayed green and got a better test: the clock left running (the test asks for Deno's leak check now), and the late alert that was settled before it was written (the stand-in's own assertion was swallowed by the code's catch; the test looks at it from outside now).

The last review asked that a user who is still there counts as refused only after an answer of the sign-in service itself. The first form of that rule went by the error's name and passed its unit test; the real function, run on this machine, then called a real refusal a fault: the installed client gives every status from 500 up the same name. The rule goes by the status now, and the test holds the error as the client gives it.

The first review broke five things nobody noticed (the reporter's own arguments, the screen's branch after the deletion, its seconds, a named error in a good answer). That is why the reporter and the course of the app stand in files that a test runs.
