---
bug_id: b7d1f4
date: 2026-12-25
batch: flip-coach-reads-log (code review, P3-7)
status: fixed
tier: full
blast_radius: account
symptom: |
  A coach message fails because the sign-in has expired; the app refreshes it and sends the message once more. If another account signs in on the phone within that time (at most 75 seconds), the second send carries the first user's words and chat history with the second user's context, signed as the second user. Found by reading, shown by a test; not seen live.
concept: coach_captains_log
sot_registry_entry: coach_captains_log
writers:
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "SendMessageNotifier._sendKeyed (message, history, whose turn it is)", line: 1243 }
readers:
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "SendMessageNotifier._sendKeyed (the re-send after the refresh builds its context again)", line: 1360 }
hive_key_prefix: "coach_ (unchanged)"
hive_key_formula: "coach_<ms> (unchanged)"
sync_methods: [unchanged]
restore_methods: [unchanged]
cloud_table: ai_coach_interactions
cloud_columns: [user_message]
contract_test_path: test/contracts/coach_captains_log_behavioral_test.dart
ist_handling: ["none"]
provider_invalidations: ["none"]
telemetry_op_types:
  success: []
  failure: [ai_coach_send_message_apology_shown]
cross_account_guard: "this fix: the owner of the open boxes at the start of the turn is compared with the owner after the refresh"
forbidden_patterns_checked:
  - { pattern: "a second send without a look at whose boxes are open", absent: true }
proposed_fix: |
  The turn remembers the owner of the open boxes when it starts. After the refresh, with another owner, nothing is sent again and the turn ends like one whose refresh failed.
regression_test_planned: |
  test/contracts/coach_captains_log_behavioral_test.dart, "another account signed in while the session was refreshed: nothing is sent again". Without the comparison it fails: a second call goes out.
impact_analysis: |
  The same user's re-send is unchanged (three tests of it stay green). The way was there before the coach read the log; the log and the suggestion would have been in the second context too.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "one comparison; the test named above, red without it." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "the test opens the second user's boxes with HiveUserSession.openForUser." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "none." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "none." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "none." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "none." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "none." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "none." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "none." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "none." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "none." }
  - { tier: 12, name: "Client -> server contract", status: verified, evidence: "the request of the same user is the one of before." }
recurrence: "The class 'work that was started for one account ends under another'; no diagnose doc names this place."
related_bugs: []
---

# b7d1f4: a coach message sent again under another account

## What happened
The second send after a refreshed sign-in builds the context again, for whoever's boxes are open then, but takes the message and the history from the turn that began. Between the two an account can change.

## The fix
The turn keeps whose boxes were open when it began. If that has changed after the refresh, it does not send again.
