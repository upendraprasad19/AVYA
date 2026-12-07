---
bug_id: 5e8b3a
date: 2026-12-07
batch: units-1-3-web-checks (unit 2, OI-654 and OI-655)
status: fixed
blast_radius: account
symptom: >-
  After "log Amul shake" the Coach replied "Queued. Tap APPLY to log it." and showed the Log Meal card. After APPLY the card turned to a green Logged chip but the
  "Queued. Tap APPLY to log it." bubble stayed in the chat, and after sign-out and sign-in the chip was gone and only the old line remained. Separately, the AI
  breakdown card cut the unknown-values caption of a saved food to one line ("Protein, carbs and fat u...").
concept: coach_queued_line_settlement
sot_registry_entry: coach_queued_line_settlement (new); coach_interactions and coach_chat_history_replay re-ranged
writers:
  - { file: lib/features/ai_coach/repositories/coach_interaction_repository.dart, method: "updateInteractionWithResponse (stores the model's reply as is; now also the tool_intents link in the same put)", line: 289 }
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method: "the three reply sites: _registerQueuedIntents before replaceLastMessage", line: 782 }
  - { file: lib/features/ai_coach/services/tool_dispatcher.dart, method: "_stampDispatched (the dispatched marker, only after a success)", line: 248 }
  - { file: lib/features/ai_coach/widgets/tool_confirm_card.dart, method: "_skip (the dismissed marker)", line: 79 }
readers:
  - { file: lib/features/ai_coach/screens/ai_coach/chat_area.dart, method_or_widget: "_buildChatArea ChatBubble text", line: 90 }
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method_or_widget: "ChatHistoryNotifier.build (carries the link onto the AI bubble)", line: 366 }
  - { file: lib/features/nutrition/widgets/ai_breakdown_card.dart, method_or_widget: "_buildItemRow caption (OI-655)", line: 322 }
  - { file: lib/features/ai_coach/widgets/coach_meal_items_view.dart, method_or_widget: "item caption (OI-655)", line: 117 }
hive_key_prefix: tool_intents
hive_key_formula: "coachBox['coach_<ms>']['tool_intents'] = [{id, type}] of the queued, non-auto-run intents of that reply; local only, set or removed by every updateInteractionWithResponse call"
sync_methods: [none changed (the push sends a fixed column subset; a pin test greps that sync_coach.dart never names the key)]
restore_methods: [none changed (a cloud-restored row has no link, by design)]
cloud_table: not_applicable
cloud_columns: []
contract_test_path: test/contracts/coach_tool_intents_link_behavioral_test.dart
ist_handling: not_applicable - no date key is read or written.
provider_invalidations: "None added: chat_area already watches pendingToolIntentsProvider, so a card settling rebuilds the bubble."
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "not applicable: the link and the markers are coachBox rows of the open user session (wrapUserScopedBox); a sign-out wipes them, which is the stated residue."
forbidden_patterns_checked:
  - { pattern: "tool_intents", absent: true, scope: "lib/core/services/sync/sync_coach.dart (never pushed)" }
proposed_fix: >-
  The bubble text is the MODEL's own reply, prescribed by write_claim_prompt.ts and stored verbatim, so nothing stored changes. A local-only link `tool_intents` is
  written in the same put as the reply; the queued cards are registered in provider state BEFORE the bubble is built (round 2 blocker: a bubble built first reads
  every linked card as gone and flashes "Not applied."); `settledReplyText` words the six prescribed sentences from the card's state (a live card keeps the
  sentence; otherwise Applied. / Applied in part. / Dismissed. / Not applied.; no link: That card is no longer open.). The outcome cannot survive a sign-out
  (no cloud record): OI-663 for the founder. OI-655: the caption wraps with no clamp, on the AI card on its own full-width line under the row (the name column
  is squeezed by the macro columns and by text scale), in the coach view the clamp is removed (fixed 38 px columns).
regression_test_planned:
  - test/contracts/queued_line_settlement_rules_test.dart (the words, the normaliser and span mapping, intentFactOf)
  - test/contracts/queued_line_sentences_parity_test.dart (the list equals the server's apply_* and fc2 sentences, the day-swap and the tool-loop fallback)
  - test/contracts/coach_queued_line_settlement_writer_to_reader_test.dart (the whole chain: stored reply and link, build(), settle, restart, sign-out wipe)
  - test/contracts/coach_tool_intents_link_behavioral_test.dart (real Hive: the link in the same call, removed by a later call, kept by an in-place update, carried by build(), absent after a real wipe and cloud restore, never named by the push)
  - test/ai_coach/queued_line_text_test.dart (real notifier and dispatcher: live, Applied., Dismissed., restart, sign-out, Not applied., the switch)
  - test/contracts/coach_queued_reply_order_test.dart (the order at the three sites, counted)
  - test/widgets/unknown_caption_wrap_test.dart (390 px, text scale 1.0 and 1.3: no maxLines, no ellipsis, wraps, the AI card caption wider than the name column)
  MUTATION PROOF (self-attested; runner in the session scratchpad, match count asserted before each run, file restored after): thirteen mutants, all red: the settle returning the text, the live
  check dropped, the normaliser removed, the dispatched marker not read, the unlinked word made Applied., a mix worded Applied., the link key renamed, the stale link not removed, the repository
  forwarder dropping the parameter, build() dropping the link, one site registering after the update, a clamp restored in the coach view, a clamp restored on the AI card. NOT mutated: the AI card caption put
  back inside the row's Expanded column (the width assertion covers it by construction, not run).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "files above; flutter analyze --no-fatal-infos: no warning or error; the ai_coach, widgets and nutrition test folders pass (892 tests)." }
  - { tier: 2, name: hive_local_state, status: fixed_in_this_batch, evidence: "the link test writes and reads real coachBox rows, a real wipe and a cloud-restored row." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "no Edge Function changed; the six sentences are read from write_claim_detector.ts, day_swap_routing.ts and tool-loop.ts by the parity test." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the server never rewrites the reply; the coach's next turn replays the raw ai_response and write_claim_prompt.ts already tells the model recent_actions replaces an earlier Queued line." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No cloud data touched." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
related_bugs:
  - 90a784  # the coach saying "Logged" before anything is saved: the prescribed Queued lines this fix settles
  - 3e7b41  # a chat refresh racing a pending send: the same bubble-ordering class
recurrence: >
  Not a recurrence of a diagnosed bug. Sibling of 90a784 (which created the prescribed "Queued. Tap APPLY" sentences so the coach stops claiming a save that has not happened);
  this closes the other half: the sentence stays true only while the card is live. The same shape in other texts is OI-664.
impact_analysis: >-
  A "Queued. Tap APPLY ..." sentence now reads Applied., Applied in part., Dismissed., Not applied. or That card is no longer open. The coach's own next turn still replays the raw
  stored reply (unchanged). Rows written before this build have no link and read "That card is no longer open." once their card is gone (true in every case). After an app restart or a prune the
  provider state is gone, and the outcome is read from `CoachActionLog` (`storedResultOf`: the last 3 list-applying actions of the last 24 h): a partly applied action still reads
  Applied in part., one that changed nothing reads No changes were made. Past 24 h, or past the third newer action, or for a type the log does not record, no record exists and the
  line reads Applied. (the marker proves it ran); after a sign-out the outcome is unknown and the line says only that the card is gone (OI-663).
  Reaches users with the next APK or web deploy; a device check is owed: say "log amul shake", tap APPLY, read the bubble.
---

# The Coach's "Queued. Tap APPLY" line stayed after APPLY, and the unknown-values caption was clipped (OI-654, OI-655, 5e8b3a)

## Root cause (OI-654)
The line is the model's reply (`write_claim_prompt.ts`), stored verbatim by `updateInteractionWithResponse` and drawn by `chat_area.dart`. The card's state is provider state plus coach-box
markers. Nothing tied the stored reply to the intents it queued, so no reader could know the card was dealt with, and a sign-out wipes the markers and rebuilds the chat from a cloud that
holds no outcome.

## Root cause (OI-655)
The caption sat in the item row's `Expanded` name column with `maxLines: 1` and an ellipsis; the macro columns and text scale squeeze that column, so a 39-character caption was cut.

## DM Sans estimate (the test font is Ahem)
Widget tests render Ahem, so the width pinned there is Ahem's. The real-font figure is an ESTIMATE from a measured advance recorded earlier for this font (the word "unknown" at 12 px is
50.4 px, about 7.2 px a character as an upper bound): the longest caption (39 characters) is at most about 281 px at 12 px, about 365 px at text scale 1.3. The AI card's full-width
line at 390 px is about 330 px (390 minus the page padding and the card's 28 px), so the caption takes one line at 1.0 and at most two lines at 1.3. The coach view's name column is
narrower (fixed 38 px macro columns), so it wraps to two or three lines. Not re-measured from the font file in this batch (no font file is in the tree).

## B-pass fixes (accepted after the fold)

- P2-1: an executed intent that changed nothing (`nothing_changed`) read Applied. A `noChange` fact now words it "No changes were made." (a mix with applied reads Applied in part.).
- P2-2: the partial detail was lost at the 5-minute prune. The settle now reads `CoachActionLog.storedResultOf` when the marker is set and the intent is no longer executed in provider state.
- P3-3: a turn that failed after the cards were registered left orphan cards. The three reply sites now track the ids they registered and `PendingToolIntentsNotifier.retractPending` takes back the ones still pending in the catch.
- P3-4: a space on each side of a stripped character (`Tap ** APPLY`) is one space, as on the server. P3-5: a cheap pre-filter ("apply" must be in the text) runs before the scan, and the kill switch is read only after a match.
- Mutants run (each reddened at least one test): the log argument dropped (2 reddened), `nothingChanged` ignored, `retractPending` without the pending-status filter, the whitespace extension off, one `retractPending` call removed, the log window check removed. Tests: `queued_line_settlement_rules_test.dart` (extended), `coach_queued_line_log_fallback_test.dart` (new, real Hive and the real log writer), `coach_queued_reply_order_test.dart` (retract pin), `pending_tool_intents_provider_test.dart` (retractPending).
