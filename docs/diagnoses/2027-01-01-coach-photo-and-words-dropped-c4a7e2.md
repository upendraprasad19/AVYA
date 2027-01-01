---
bug_id: c4a7e2
date: 2027-01-01
batch: coach-look
status: fixed
blast_radius: account
symptom: |
  A photo whose upload ended while the coach was answering was never sent, and the words typed with it were gone: no bubble, no message. Words sent with Enter during a Retry or a photo turn went the same way.
concept: coach_interactions
sot_registry_entry: coach_interactions
writers:
  - { file: lib/features/ai_coach/screens/ai_coach/media_picker.dart, method_or_widget: "_doPickImage", line: 169 }
  - { file: lib/features/ai_coach/screens/ai_coach/screen.dart, method_or_widget: "_doSend", line: 304 }
readers:
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "SendMessageNotifier.sendWithMedia", line: 828 }
hive_key_prefix: coach_
hive_key_formula: "coach_<ms>"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/ai_coach/coach_look_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "the photo is sent only while the account that uploaded it is signed in"
forbidden_patterns_checked:
  - { pattern: "clearing the field before the send was accepted", absent: true }
proposed_fix: |
  `send` and `sendWithMedia` return at once while a turn holds the flag. The callers cleared the field first. `_doSend` now asks the same flag before it clears; a ready photo waits for the turn to end (`waitForCoachTurn`) and is then sent with no await between.
regression_test_planned: |
  test/ai_coach/coach_look_test.dart
mutation_proof: |
  Each broken once, 2027-01-01: the flag guard in `_doSend` taken out (1 test red), the field cleared always (1 red), `stillHere` not asked first (1 red). In `test/ai_coach/coach_photo_waits_test.dart`, the whole path over a loopback Storage: the screen's upload flag, the one in `_doSend`, the account check, the one-photo rule and the wait, each 1 red.
impact_analysis: |
  A photo ready during a reply is sent after it. After three minutes, or on another account, it is not sent.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "test/ai_coach/coach_look_test.dart" }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "the row is written by the same provider code as before" }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "no server change" }
  - { tier: 12, name: "Client -> server contract", status: verified, evidence: "the calls are unchanged" }
recurrence: "Not a recurrence: the earlier double-send fix (3e7b41) made the flag; these callers never asked it."
related_bugs: [3e7b41]
---

# c4a7e2

Found while planning the new look of the coach chat, not reported by a user. The same batch lets one type while a reply is under way, which would have made it common.
