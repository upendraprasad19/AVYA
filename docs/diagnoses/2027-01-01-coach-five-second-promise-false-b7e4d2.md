---
bug_id: b7e4d2
date: 2027-01-01
batch: coach-answer-buttons
status: fixed
blast_radius: account
symptom: |
  The coach's "It logs in 5 seconds" was false in three cases. (1) Two cards that log by themselves (water and weight in one message): SKIP on the first stopped the second too, so the second was never saved. (2) A food or set whose typed card took the tag's place waits for a tap, and the sentence still promised 5 seconds. (3) With "reduce motion" on, the five seconds lasted a quarter of one: no time to say no.
concept: coach_queued_line_settlement
sot_registry_entry: coach_queued_line_settlement
writers:
  - { file: lib/features/ai_coach/widgets/log_confirm_card.dart, method_or_widget: "LogConfirmCardState._onAutoConfirm", line: 68 }
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "PendingLogActionsNotifier.addActions", line: 1745 }
readers:
  - { file: lib/features/ai_coach/screens/ai_coach/chat_area.dart, method_or_widget: "_buildChatArea (one LogConfirmCard per action)", line: 74 }
  - { file: lib/features/ai_coach/services/coach_tag_live.dart, method_or_widget: "coachBubbleText", line: 22 }
hive_key_prefix: none
hive_key_formula: none
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/ai_coach/coach_answer_buttons_test.dart
ist_handling: ["no date rule changed"]
provider_invalidations: []
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "LogConfirmCard built in the chat list without a key", absent: true }
proposed_fix: |
  (1) The chat list built each card without a key. When the first went, the second moved into its place and took over its state, with the stopped countdown. Each card now carries its action's id as key. (2) `coachTagLiveVia` says WHAT keeps a tag sentence open; when it is only the typed card, the sentence says to tap. (3) The countdown keeps its length (`AnimationBehavior.preserve`).
regression_test_planned: |
  test/ai_coach/coach_answer_buttons_test.dart
mutation_proof: |
  Each broken once, 2027-01-01: the key taken off (1 test red), the covered sentence left as it was (1 red), the preserved length taken out (1 red).
impact_analysis: |
  When the first of two cards goes, the second starts its own five seconds again, and shows them.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "test/ai_coach/coach_answer_buttons_test.dart" }
  - { tier: 2, name: "Hive (local state)", status: verified, evidence: "test/ai_coach/log_confirm_card_single_write_test.dart: one row per tap, as before" }
  - { tier: 6, name: "Edge Function code vs deploy", status: not_applicable, evidence: "no server change" }
  - { tier: 12, name: "Client -> server contract", status: verified, evidence: "the sentences the server prescribes are unchanged (queued_line_sentences_parity_test)" }
recurrence: "Not a recurrence. c3e664 words the sentence after the card is settled; this is about the sentence while it is open."
related_bugs: [c3e664, 90a784]
---

# b7e4d2

Found while building the coach's answer buttons, not reported by a user: (2) by reading, (1) and (3) when the new cards began to say "Logging this in N s." and the screen was drawn with one card after another.
