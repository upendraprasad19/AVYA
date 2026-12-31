---
bug_id: d4b7e9
date: 2026-12-31
batch: push-lands
status: fixed
blast_radius: platform
symptom: |
  A tap on a phone notification opened the top of a screen, or the coach without the message that was tapped. A promotion opened nothing at all.
concept: push_tap_screen
sot_registry_entry: push_tap_screen
writers:
  - { file: supabase/functions/_shared/send_notification.ts, method_or_widget: "sendPushNotificationDetailed", line: 60 }
  - { file: supabase/functions/proactive-coach-promotion/index.ts, method_or_widget: "sendPromotionPush", line: 235 }
readers:
  - { file: lib/core/router/push_tap.dart, method_or_widget: "PushTapOpener._open", line: 131 }
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "ChatHistoryNotifier.build", line: 211 }
hive_key_prefix: push_note_
hive_key_formula: "push_note_<OneSignal notification id> (coachBox)"
sync_methods: []
restore_methods: []
cloud_table: none
cloud_columns: []
contract_test_path: test/contracts/push_note_writer_to_reader_test.dart
ist_handling: ["created_at is a UTC instant, sorted against the chat rows; no date key"]
provider_invalidations: [chatHistoryProvider (refreshFromHive)]
telemetry_op_types:
  success: []
  failure: [push_note_in_chat, celebrated_rank_save]
cross_account_guard: "the words are put only when chat_for is the owner of the open boxes, in one step"
forbidden_patterns_checked:
  - { pattern: "deep_link in a push", absent: true }
proposed_fix: |
  The promotion sent data.deep_link, which nothing reads: it goes through the shared sender now. A push names a place beside its screen, and one for the coach says whose chat it belongs in; the app opens the place and shows the words. An app without the change ignores both fields.
regression_test_planned: |
  test/router/push_tap_lands_test.dart, test/ai_coach/promotion_next_step_test.dart, test/contracts/push_note_writer_to_reader_test.dart, test/router/push_tap_opens_screen_test.dart, supabase/functions/_shared/send_notification_test.ts, supabase/functions/proactive-coach-promotion/index_test.ts, supabase/functions/morning-alert/handler_test.ts
mutation_proof: |
  Eleven breaks, each applied and red: owner check dropped, a spot of another screen, sheet over a sheet, sheet over a dialog, form open ignored, no refresh, words under ai_response, doubled promotion: 1 red each; user turn behind an exchange, history without the note: 3 red each; a second tap restamps the note: green at first, 1 red after the test compared the stored row. The promotion part, eight more, 1 red each: rank not remembered, unknown rank, somebody else's promotion, no celebration when the free AI ended, card stays after a later message, stale rank, numbers not in, restored row drawn twice. After the code review, seven more, 1 red each: celebration in the navigation's own frame, only the equal rank refused, rank only with a note, no owner check, any note hides a restored row, only the newest note told, no limit on the notes.
impact_analysis: |
  Every push for the coach (protein gap, plateau, check-in, workout window, promotion), the Monday weigh-in sent alone, the Sunday brief, the plan that ends. All other pushes send what they sent.
touched_layers_checked:
  - { tier: 1, name: "Client code", status: fixed_in_this_batch, evidence: "the tests above" }
  - { tier: 2, name: "Hive", status: fixed_in_this_batch, evidence: "push_note_writer_to_reader_test.dart" }
  - { tier: 6, name: "Edge Function code vs deploy", status: deferred, evidence: "eight functions wait for the founder's yes; the app works with the old ones" }
  - { tier: 12, name: "Client -> server contract", status: fixed_in_this_batch, evidence: "PushScreen and PushSpot equal the app's maps (push_tap_opens_screen_test.dart)" }
recurrence: "Writer/reader drift: a field sent that no reader knows."
related_bugs: [b6e2d4]
---

# d4b7e9

Plan `docs/plans/push-lands.md`, part 2 of `docs/plans/tap-lands.md`.
