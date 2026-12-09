---
bug_id: a4d6f1
date: 2026-12-09
batch: pills-inline-honest-queue (founder web checks of 2026-12-09)
status: fixed
tier: m_fix
blast_radius: account
symptom: >-
  Founder web check 2026-12-09 (app.icanbefitter.com). (1) "log 1 egg" twice got "That card is no longer open." at once, with no card: the live row held the
  prescribed sentence "Queued. Tap APPLY to log it." and NO tool call (one model call, 9 output tokens, `[write-claim-detect] queued_lines [apply_log] typed_log 0`);
  the Coach said "queued" and made no card; after "Clear conversation" the same message worked. The app then worded a card that never existed as "no longer open".
  (2) After "log 1 egg" (Applied.) and "log 1 marigold biscuit" (Dismissed.) the egg's green "Logged" pill was drawn BELOW the biscuit exchange, next to the biscuit's
  "Skipped: LOG MEAL" pill, and read as if the biscuit was logged.
concept: coach_queued_line_settlement
sot_registry_entry: coach_queued_line_settlement
writers:
  - { file: supabase/functions/_shared/tool-loop.ts, method: "the model answered with the prescribed sentence and no functionCall (not changed here; server retry is a separate, owed unit)", line: 1 }
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method: "the reply sites build ChatMessage(toolIntents: ToolIntentRef.queuedOf(...)) after _registerQueuedIntents (unchanged)", line: 1 }
readers:
  - { file: lib/features/ai_coach/screens/ai_coach/chat_area.dart, method_or_widget: "_buildChatArea: the list was messages, then legacy cards, draft, then EVERY intent card/pill; now layoutChatRows", line: 41 }
  - { file: lib/features/ai_coach/services/chat_row_layout.dart, method_or_widget: "layoutChatRows (new: a card under the reply that links it)", line: 48 }
  - { file: lib/features/ai_coach/services/queued_line_settlement.dart, method_or_widget: "settledReplyText (a fresh unlinked reply reads the honest line)", line: 533 }
hive_key_prefix: tool_intents
hive_key_formula: "unchanged: coachBox['coach_<ms>']['tool_intents']; the placement reads ChatMessage.toolIntents, the honest line reads ChatMessage.timestamp"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: ai_coach_interactions
cloud_columns: [ai_response, tool_calls]
contract_test_path: test/contracts/chat_row_layout_test.dart
ist_handling: not_applicable - the freshness test compares two instants (reply stamp and now), no date key.
provider_invalidations: "None: chat_area already watches pendingToolIntentsProvider and the chat history."
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "not applicable: a render-time order and a text rule on the open user session's rows."
forbidden_patterns_checked:
  - { pattern: "a second copy of the settled words", absent: true, scope: "lib/features/ai_coach (the honest line is one new constant beside the others; _settledWord picks it first)" }
proposed_fix: >-
  (1) Placement: `layoutChatRows` orders the list: each typed card or result pill directly under the reply whose `toolIntents` link it (the last such reply
  owns an id linked twice); a card no reply links, the legacy instant-log cards and the workout draft stay after the messages in their old order. The pill's
  visibility window (filterVisibleIntents) is unchanged: only WHERE it is drawn. (2) Honest line: a reply that holds a "Queued. Tap APPLY" sentence, links no
  card, and is younger than a card can live (`kToolIntentTtl`, one hour, never in the future) reads "I couldn't queue that. Please say it again." (the model said
  queued and made no card); an older or undated one keeps "That card is no longer open." (a stale row). A linked reply is unchanged. Nothing stored changes.
  (3) Scroll: a card is mid-list now, so a status change (APPLY, Skip) must not scroll the chat to the bottom: the screen scrolls on a new card only (`toolIntentChangeScrolls`).
  NOT in this unit (owed, the founder chose to see whether it recurs after a cleared conversation): a server retry that forces the card when the model says
  "Queued" with no tool call, and the history-copying cause below.
regression_test_planned:
  - test/contracts/chat_row_layout_test.dart (the founder's order through layoutChatRows, a live card under its reply, two cards, the tail order, an id linked twice, empty; source pins on chat_area)
  - test/ai_coach/queued_line_text_test.dart (group "a Queued reply that made no card": fresh, the 59 minute and exact-hour boundaries, future and no stamp, a linked reply, a self-worded sentence, the literal copy, the kill switch)
  MUTATION PROOF (self-attested; match count asserted before each run, files restored by cp and compared): 22 mutants (12 + 10 after the plan review: the scroll rule, the one-pass grouping, the freshness bounds; one equivalent, an empty intent id), each reddened at least one test: the intent rows dropped from the message loop, the FIRST linking
  message owning an id, orphans dropped, `placed` not tracked, the tail order swapped (legacy and draft), the honest line not picked first, the freshness bound `<=` instead of `<`, the future-stamp check removed,
  freshness always true, an unlinked reply always the neutral line, always the honest line, and the honest line's copy changed to the neutral one (the first run missed it: a literal-copy test was added).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "chat_area.dart, chat_row_layout.dart (new), queued_line_settlement.dart; flutter analyze clean; test/ai_coach, test/widgets and the queued-line contract files pass (930 tests)." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "nothing stored changes; the placement reads ChatMessage.toolIntents (coachBox tool_intents) as written by OI-654." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live read 2026-12-09 (project dedsavbjuwgarrhphgnl): both 'log 1 egg' rows (10:27, 10:31 IST) hold ai_response 'Queued. Tap APPLY to log it.' and tool_calls NULL; of the 10 rows in the table's history that hold a "Queued. Tap APPLY" sentence, 3 have no tool call: these two and one on 2026-11-20 (a dinner plan ending "Queued. Tap APPLY on each card to log these meals"), so the failure is not new, only more frequent today (2 of the 4 queued replies of 2026-12-09, before and after a cleared conversation 1 worked). Edge logs: one Gemini call each, out=9 tokens, write-claim-detect queued_lines [apply_log], typed_log 0." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "no Edge Function changed; ai-proxy v138 (deployed 2026-12-08) is live and its detector only logs." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the server stores the model's text as is; the app decides placement and wording at render time." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
related_bugs:
  - 5e8b3a  # OI-654: the settle whose neutral line this refines
  - 9d2c7f  # self-worded sentences, found by the same founder checks
  - 90a784  # the coach saying queued/logged with nothing behind it: the server half of this symptom
recurrence: >
  Part (1) is a first instance (the list order was never tied to a reply). Part (2) is the same class as 90a784 (the Coach says something that nothing backs): 90a784 taught the
  prompt and added a log-only detector, and the founder rejected a server-side rewrite then because the server could not know which cards were on screen. Here the server DOES know (zero cards
  in the turn), so a server retry is the owed next step; this unit only makes the app honest.
impact_analysis: >-
  A card and its result pill now sit under their own reply in every chat, live or settled. A fresh "Queued" reply with no card now says it could not queue; a stale one still says "no longer open". Likely cause of
  the missing card, stated as a hypothesis not a proof (one test, n=1): the app sends the last 8 exchanges as plain text, so the model sees several "log X -> Queued. Tap APPLY to log it." pairs and may copy the
  text without calling the tool; "Clear conversation" made the next "log 1 egg" work. Reaches users with the next web deploy or APK; the founder repeats the check.
---

# A card's pill drawn under a later message, and "no longer open" for a card that was never made (a4d6f1)

## Root cause
(1) `_buildChatArea` returned `messages` first and then all legacy cards, the draft and every visible intent, so a pill belonging to an earlier reply was drawn after newer bubbles.
(2) `settledReplyText` treated every reply with no link as a stale row ("no longer open"); a reply the model wrote as "Queued" without making a card looks the same locally.

## Fix
`layoutChatRows` (pure, tested) and a freshness rule in `settledReplyText`. See the proposed fix.

## Not changed, on purpose
The server (no retry yet), the history sent to the model, the pill window, the stored text.
