---
bug_id: d1b6e9
date: 2027-01-01
batch: coach-look
status: fixed
blast_radius: account
symptom: |
  A coach chat with a long history opened above its newest message, and a new message could leave it there.
concept: coach_interactions
sot_registry_entry: coach_interactions
writers:
  - { file: lib/features/ai_coach/screens/ai_coach/screen.dart, method_or_widget: "_jumpToBottom", line: 267 }
  - { file: lib/features/ai_coach/screens/ai_coach/screen.dart, method_or_widget: "_scrollToBottom", line: 242 }
readers:
  - { file: lib/features/ai_coach/screens/ai_coach/chat_area.dart, method_or_widget: "_buildChatArea (ListView.builder)", line: 54 }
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
cross_account_guard: "unchanged"
forbidden_patterns_checked:
  - { pattern: "one jump to an estimated maxScrollExtent", absent: true }
proposed_fix: |
  `maxScrollExtent` of a lazily built list is a guess from the rows laid out so far. The jump is repeated on the next frame until nothing is left (12 times at most). The eased scroll ends with the same step, only when it arrived.
regression_test_planned: |
  test/ai_coach/coach_look_test.dart
mutation_proof: |
  The repeat taken out, 2027-01-01: 1 test red.
impact_analysis: |
  Measured with 400 rows of two heights: one jump stopped 815 px short, on the old list and on the new one. With the repeat: 0.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "test/ai_coach/coach_look_test.dart: 600 turns, at the end" }
  - { tier: 2, name: "Hive (local state)", status: not_applicable, evidence: "display only" }
recurrence: "Related to 2026-05-10-coach-scroll-init: that fix added the jump, and a short history hid that one is not enough."
related_bugs: []
---

# d1b6e9

Found by the test of the new coach look, not reported by a user.
