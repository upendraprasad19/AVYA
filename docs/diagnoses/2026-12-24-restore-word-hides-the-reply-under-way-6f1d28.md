---
bug_id: 6f1d28
date: 2026-12-24
batch: launch-restore-tick (OI-728; found by its code review, finding 2)
status: fixed
blast_radius: account
related_bugs: [3e7b41, e8a3b1, b29c39]
recurrence: "Yes, the class of 3e7b41 (a refresh of the chat while a reply is under way). That fix made refreshFromHive keep the loading bubble and its callers use it; the listener for the restore signal (e8a3b1, 2026-09-21) invalidates the provider instead and was not among them. Known-good fix applied: the same refreshFromHive."
symptom: |
  Found by reading, then by a red test; never reported. A restore that ends while the coach is still answering makes the chat read Hive again. The dots live only in memory and the row of the question is still pending, so the dots became "This message didn't finish - Tap Retry" until the reply came; the reply then replaced whatever bubble was last. Possible since 2026-09-21 at every start; b29c39 makes one more restore speak, so it is fixed with it.
concept: coach_interactions
sot_registry_entry: coach_interactions
writers:
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "SendMessageNotifier (pending row, in-memory loading bubble, replaceLastMessage on the reply)", line: 875 }
readers:
  - { file: lib/features/ai_coach/screens/ai_coach/screen.dart, method_or_widget: "_onRestoreCompleted: invalidated chatHistoryProvider", line: 203 }
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "ChatHistoryNotifier.build (a pending row reads as didn't finish) and refreshFromHive", line: 422 }
hive_key_prefix: coach_
hive_key_formula: "unchanged"
sync_methods:
  - none changed
restore_methods:
  - none changed (the restore writes coachBox as before)
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/features/ai_coach/coach_chat_restore_invalidation_test.dart
ist_handling:
  - not applicable (no date key)
provider_invalidations:
  - { provider: chatHistoryProvider, invalidated_by: "no longer: refreshFromHive sets its state" }
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "n/a (the rebuild reads the current owner's coachBox as before; an account change rebuilds the provider through authUserIdTokenProvider)"
forbidden_patterns_checked:
  - { pattern: "ref.invalidate(chatHistoryProvider) in _onRestoreCompleted", absent: true, scope: "lib/features/ai_coach/screens/ai_coach/screen.dart" }
proposed_fix: |
  _onRestoreCompleted calls ref.read(chatHistoryProvider.notifier).refreshFromHive() instead of ref.invalidate(chatHistoryProvider). With no reply under way the result is the same list.
regression_test_planned: |
  test/features/ai_coach/coach_chat_restore_invalidation_test.dart: the dots stay, the restored turn shows, no "didn't finish", and the reply takes the place of the dots; a pin that the screen's listener calls refreshFromHive and invalidates nothing. The harness mirrors the listener (the file's header says why the real screen cannot be pumped), so the pin and the test belong together.
mutation_proof: |
  Rule 21, four breaks in a copy, all red: the screen's listener back to invalidate (1, the pin); the harness's listener back to invalidate (1, the new test); the listener without the refresh (2); refreshFromHive without its rule for loading bubbles (1).
impact_analysis: |
  One listener. The header's CLEAR keeps its invalidate (it empties the chat on purpose). Without a reply under way refreshFromHive is state = build(), the same rows as before.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "screen.dart, one statement; 7 tests in the file green, four breaks red; coach_chat_refresh_during_send_test.dart green." }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "The test writes real coach_ rows (one pending, one restored) and reads them through the real provider; no write changed." }
  - { tier: 3, name: "Postgres schema", status: not_applicable, evidence: "Not involved." }
  - { tier: 4, name: "Postgres data", status: not_applicable, evidence: "Not involved." }
  - { tier: 5, name: "Migrations applied", status: not_applicable, evidence: "Not involved." }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "Not involved." }
  - { tier: 7, name: "Cron jobs", status: not_applicable, evidence: "Not involved." }
  - { tier: 8, name: "RLS policies", status: not_applicable, evidence: "Not involved." }
  - { tier: 9, name: "Storage buckets", status: not_applicable, evidence: "Not involved." }
  - { tier: 10, name: "Secrets / API keys", status: not_applicable, evidence: "Not involved." }
  - { tier: 11, name: "External services", status: not_applicable, evidence: "Not involved." }
  - { tier: 12, name: "Client to server contract", status: not_applicable, evidence: "No request changed." }
---

# The restore's word hid the reply under way

The coach's screen reads the chat again when a restore says it is over. It threw the list away and built it from the phone's data, where a question without an answer yet looks like one that failed. It now uses the refresh that knows about answers under way, as every other refresh of the chat does.
