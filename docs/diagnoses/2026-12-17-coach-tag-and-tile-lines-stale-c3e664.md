---
bug_id: c3e664
date: 2026-12-17
batch: coach-one-rule-b3e
tier: l_fix
status: fixed
blast_radius: platform
symptom: >
  A coach reply kept its prescribed sentence for ever after the card it points at was dealt with: Queued. Tap CONFIRM to log it. and Queued. It logs in 5 seconds unless you tap SKIP. (the legacy tag cards), Confirm below and it's done. (the day swap, served with the write-claim rule off) and Tap Complete workout on the tile below to finish today. (the completion tile). A saved water card still read as waiting for a tap.
concept: Rule 25 (coach and app use one rule), OI-664. Prescribed reply sentences outside the six APPLY lines were never settled.
sot_registry_entry: coach_queued_line_settlement
writers:
  - { file: lib/features/ai_coach/providers/ai_coach_provider.dart, method: "the three reply sites: ChatMessage.replyKey on the bubble, _expectTagCards before it, _tagCardsSettled in the finally of both send methods; addActions(replyKey:) stamps each card and the draft", line: 609 }
  - { file: lib/core/services/completion_prompt_store.dart, method: "CompletionPromptStore.write / resolve (the tile row; unchanged)", line: 41 }
readers:
  - { file: lib/features/ai_coach/services/queued_line_settlement.dart, method_or_widget: "settledReplyText / settleQueuedLines (per family) / tileLiveOf", line: 544 }
  - { file: lib/features/ai_coach/services/coach_tag_live.dart, method_or_widget: "coachTagLiveFor", line: 21 }
  - { file: lib/features/ai_coach/screens/ai_coach/chat_area.dart, method_or_widget: "_buildChatArea: ChatBubble(text: settledReplyText(..., tagLive:, turnAt:))", line: 119 }
hive_key_prefix: completion_prompt_
hive_key_formula: "coachBox completion_prompt_<IST yyyy-MM-dd> (read only here); the tag cards and the two key sets are in memory"
sync_methods: [none]
restore_methods: [none]
cloud_table: none
cloud_columns: [none]
contract_test_path: test/ai_coach/coach_tag_tile_lines_behavioral_test.dart
related_bugs: [5e8b3a, 9d2c7f, a4d6f1]
recurrence: >
  Same class as OI-654 (diagnose 5e8b3a: a prescribed sentence that outlives its card) and its follow-ups 9d2c7f (self-worded sentences) and a4d6f1 (a fresh reply with no card); this closes the three remaining sentence families that OI-654 named and left out. Memory feedback_reader_keyed_on_model_worded_text applies: the lists are closed and held to the server by a parity test that fails on a server sentence with no client list. Not a regression of an earlier fix (docs/diagnoses searched 2026-12-17).
ist_handling: the tile row key is the IST day of the turn (istDateStr) and the next day; created_at is UTC and compared by instant, so the device zone does not matter (tested with a zoned stamp).
cross_account_guard: not_applicable (pure rule or prompt text; no per-user write path changes).
provider_invalidations: none.
telemetry_op_types: none.
forbidden_patterns_checked: >
  The stored reply text is never rewritten. A reply with no tag or tile sentence is returned byte for byte (the pre-filter gained three words; plain prose holding skip, confirm or tile is tested unchanged). The unbacked word (I couldn't queue that) stays the apply family's alone: a fresh tag or tile reply links no typed card by design. The tag cards are created after two awaits, so the reply's key is marked expected before the bubble is built and removed in the finally of both send methods (no time grace); a throw after the bubble and a failed auth re-send are tested. A live typed card keeps a tag sentence only when addActions dropped the tag for that card (the covered set): a logged water line beside an unrelated live typed card closes at once. The workout draft keeps its key across copyWith, and the held draft's key is emitted as state. The tile rule takes the turn time without the +1 s sort offset of a rebuilt bubble. No server change: the tile tool's note already embeds the constant (requestCompletionTile_test.ts).
proposed_fix: >
  QueuedSpan gains a family; settleQueuedLines words each span from its own family's fact; three new exact lists (tagLines, tileLines, applyExtraLines); a pure tileLiveOf; ChatMessage.replyKey and turnAt; a reply key on each tag card and on the draft; two small key sets (expected, covered); coachTagLiveFor in services/coach_tag_live.dart; chat_area.dart passes the tag fact and the turn time.
regression_test_planned: >
  test/contracts/queued_line_families_rules_test.dart (pure: families, words, mixed replies, tileLiveOf incl. created_at equal to the turn time, the 23:59 case, an old resolved row, the grace); test/ai_coach/coach_tag_tile_lines_behavioral_test.dart (the real send methods, real providers, real Hive: card live, logged, skipped; the first frame; no card made; the throw; the auth re-send; the photo path; the draft and the held draft; covered and not covered; a restart; the key sets; the tile open, resolved, reshown; the kill switch); test/contracts/queued_line_sentences_parity_test.dart (every server sentence has a client list). MUTATION PROOF (self-attested): 27 mutants, each applied once with its match count confirmed, run, restored, none a compile error, each red: the tag fact inverted (7 tests red), the tile fact inverted (4), the tag list not matched (5), the tile list not matched (5), the day-swap sentence not matched (2), a tag sentence reworded in the Dart list (2, the parity test), a tile sentence reworded (1, the parity test), the pre-filter back to apply only (8), the unbacked word applied to the tag family (2, the pure rules test; the behavioural test does not reach it because settledReplyText builds the unbacked state only for an apply sentence), the tile rule's at-or-after turned into after (1), the tile grace removed (2), the tile rule ignoring the turn time (1), the finally removal dropped in both send methods (9), the early expected add dropped (2), a card's key not set (4), the bubble's key not set at the two live sites (7) and at the auth re-send (2), the rebuilt bubble's key not set (1), the draft's key dropped by copyWith (2), the held key not emitted (1), the covered note dropped (1), the covered check dropped so any live typed card keeps a tag line (1), a dismissed card counted as open (1), a stale food card counted as open (1), a saved draft counted as open (1; survived the first run, a test of every draft status was added, then red), the chat area dropping the tag fact (1, a source pin), the key set not cleared on an auth change (1). Two guards have no mutant because no input reaches them: the same-family condition of the span merge (no two lists overlap) and the apply-only building of the unbacked state (the per-family wording already ignores it for other families). B-PASS d4bdf2a91 FOLD (review docs/reviews/d4bdf2a91-review.md, no P0/P1): the bubble's text is now ONE pure function, coachBubbleText (services/coach_tag_live.dart), called by chat_area.dart and by the behavioural tests, with one clock (the nowWall seam) for the tag and tile families; four tests added (the next-day tile row for a reply just before IST midnight, a promoted held card keeps its reply key, a user message is never reworded, the clock seam). Seven more mutants, each applied once (match count 1), run and restored, each red: the next-day candidate removed (1), the promoted card's key dropped (1), the turn time dropped (1), the clock dropped (5), the tag fact dropped (6), a user message settled (1). Stated behaviour (finding 3): after a LATER reply re-shows the tile, an earlier reply's tile sentence reads as written again, which is true (an open tile is below it) and closes with the tile.
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "queued_line_settlement.dart, coach_tag_live.dart, ai_coach_provider.dart, chat_area.dart; analyze clean on lib/features/ai_coach." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "read only: the tile row through CompletionPromptStore's own key; real-Hive test writes, resolves and reshows it. Nothing new is stored." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "no column or table changes." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "no data is migrated or rewritten." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "no migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: not_applicable, evidence: "no Edge Function bytes change." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "no cron job reads this." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "no table access changes." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "no storage involved." }
  - { tier: 10, name: secrets, status: not_applicable, evidence: "no secret involved." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "no external service call changes." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the client's sentence lists are read against write_claim_detector.ts, day_swap_routing.ts and completion_tile_routing.ts by the parity test." }
impact_analysis: >
  A coach reply that said Queued. It logs in 5 seconds unless you tap SKIP. keeps that line only while its card is open, then reads That card is no longer open.; a tile line reads That tile is no longer open. once the tile is completed or gone. Client-only; ships with the next app build.
---

# Coach tag-card, day-swap and tile sentences settle with their card (OI-664)

See the front matter.
