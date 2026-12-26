---
bug_id: 9d2c7f
date: 2026-12-08
batch: queued-line-variant (founder web check of OI-663)
status: fixed
blast_radius: account
symptom: >-
  Founder web check 2026-12-08: "log 200 gms curd and 1.5 scopps whey", APPLY, sign out, sign in. The bubble still read "Queued. Tap APPLY on the card to log the
  curd and whey." A second card ("log mushrooms", dismissed) read "Dismissed." as expected.
concept: coach_queued_line_settlement
sot_registry_entry: coach_queued_line_settlement
writers:
  - { file: lib/features/ai_coach/repositories/coach_interaction_repository.dart, method: "updateInteractionWithResponse (stores the model's reply as is; unchanged)", line: 249 }
readers:
  - { file: lib/features/ai_coach/services/queued_line_settlement.dart, method_or_widget: "findQueuedSpans (the match; now also a sentence that starts with a lead-in)", line: 123 }
  - { file: lib/features/ai_coach/services/queued_line_settlement.dart, method_or_widget: "settledReplyText (unchanged; calls findQueuedSpans)", line: 519 }
  - { file: lib/features/ai_coach/screens/ai_coach/chat_area.dart, method_or_widget: "_buildChatArea ChatBubble text (unchanged)", line: 90 }
hive_key_prefix: tool_intents
hive_key_formula: "unchanged: coachBox['coach_<ms>']['tool_intents'] and the reply text ai_response; this fix changes only how the reply text is matched at render time"
sync_methods: [none changed]
restore_methods: [none changed]
cloud_table: ai_coach_interactions
cloud_columns: [ai_response, tool_calls]
contract_test_path: test/contracts/queued_line_settlement_rules_test.dart
ist_handling: not_applicable - no date key is read or written.
provider_invalidations: "None: the bubble already rebuilds with pendingToolIntentsProvider."
telemetry_op_types:
  success: []
  failure: []
cross_account_guard: "not applicable: a pure text match on a reply of the open user session."
forbidden_patterns_checked:
  - { pattern: "a second copy of the settled words", absent: true, scope: "lib/features/ai_coach (the lead-in rule only adds spans; _settledWord is unchanged)" }
proposed_fix: >-
  The settle (OI-654) matched six exact sentences. The model is told to use them (write_claim_prompt.ts) but sometimes words the sentence itself. findQueuedSpans
  now also matches a sentence that STARTS with a lead-in ("Queued. Tap APPLY", also with ! or , after "Queued") and runs to the FIRST sentence end (a stale tail is
  better than a lost sentence): a . ! ? or the ellipsis, ideographic or Devanagari full stop, with the rest of its run (... !! ?! !?), except a lone . between two digits
  and the !! that opens an accent token; or an emoji or symbol (with all its parts), or a spaced dash; or a line break (\n, \r, U+2028, U+2029); or the end of the text; under 160 normalised characters. A closing bracket or quote after the end is taken only
  when opened inside the span. A lead-in after a letter, a digit, a comma or a semicolon is prose. A prescribed sentence keeps exactly the span it had, and one that starts
  inside a self-worded span joins it. A span that holds an unpaired ** , !! or ++ (the tokens the bubble renders in pairs) takes the one next to it along. Nothing stored
  changes; the words come from the unchanged _settledWord. "Tap APPLY below" is NOT a lead-in (round 1: the prompt uses those words for a reply with no card).
regression_test_planned:
  - test/contracts/queued_line_settlement_rules_test.dart (group "a self-worded queued sentence", 31 tests, and a 60,000-input seeded fuzz: spans ordered, apart, in range; no throw)
  - test/ai_coach/queued_line_text_test.dart (the founder's reproduction through settledReplyText: a restored ref with outcome applied reads Applied.; a live card keeps the sentence)
  MUTATION PROOF (self-attested; the match count asserted before each run, the file restored by cp and compared after): the final code was run against 59 mutants (36 of the end rule, 11 of the emoji, dash and line-break additions of round 4, 10 of the emoji-run rule of round 5, 2 of the keycap and range bound of round 6). Every one reddened at least one
  test except two EQUIVALENT mutants (the third-character clause of the !! opener, which no input can tell apart, and the pair-token ceiling: a span always starts on a letter, so a token can never
  overlap the next span). Five survived the first run and got a test each (the !! opener's space-before and space-after clauses, the digit-after clause of the decimal point, the union for any span,
  the tie order of two spans with one start). Earlier rounds (three versions of the END rule, 33 mutants) found that the abbreviation list, the run-of-one-character rule and the next-word look-ahead each
  let a span run into the next sentence; they are removed, not patched. Mutants that did not compile were redone (a compile error is not a proof).
touched_layers_checked:
  - { tier: 1, name: client_code, status: fixed_in_this_batch, evidence: "queued_line_settlement.dart; flutter analyze --no-fatal-infos clean; the six queued-line and card-outcome test files pass." }
  - { tier: 2, name: hive_local_state, status: verified, evidence: "nothing stored changes; the restored row's tool_intents link with outcome applied is read by the unchanged intentFactOf (queued_line_text_test.dart)." }
  - { tier: 4, name: postgres_data, status: verified, evidence: "live read 2026-12-08 (project dedsavbjuwgarrhphgnl): the founder's row holds outcome applied on its queued element, the mushrooms row holds dismissed; of the 5 rows with a queued tool call, 2 use a prescribed APPLY sentence, 2 are self-worded (both start 'Queued. Tap APPLY'), 1 is the legacy SKIP line." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: verified, evidence: "no Edge Function changed. write_claim_detector.ts still counts only the prescribed sentences (telemetry only, it rewrites nothing)." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the server stores the model's reply as is; the client match is render-time only." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "No cron." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "No policy." }
  - { tier: 9, name: storage_buckets_and_objects, status: not_applicable, evidence: "No storage." }
  - { tier: 10, name: secrets_and_api_keys, status: not_applicable, evidence: "No secret." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "No external service." }
related_bugs:
  - 5e8b3a  # OI-654: the settle and its closed list of six sentences; this is its gap
  - 6c3d9e  # OI-663: the outcome in the cloud; the founder's check of it found this
recurrence: >
  Second instance on the settle of 5e8b3a: that fix assumed the model always uses a prescribed sentence. Its round 1 review found "an incomplete sentence list" and the list was completed,
  but a list of exact sentences cannot cover text the model words itself. Class: a reader keyed on text the model is ASKED to write.
impact_analysis: >-
  A reply whose queued sentence the model worded itself now settles like a prescribed one (Applied., Applied in part., Dismissed., Not applied., No changes were made., That card is no longer
  open.), with or without a sign-out. A reply with no link (rows before OI-654, restored rows before OI-663) reads "That card is no longer open." for that one sentence. Two OI-654 outputs
  change for the better: a prescribed sentence with an unpaired emphasis run ("**Queued.** Tap APPLY to log it.") read "**Applied." and now reads "Applied.". Stated limits: the span ends at the FIRST
  sentence end, so a short stale tail stays after an abbreviation or a closing bracket ("approx. 200 g curd." reads "Applied. 200 g curd.", "e.g. paneer." reads "Applied.g. paneer."); the next sentence is
  never taken; a sentence of 160 characters or more is left as it is; a self-worded sentence that starts with no lead-in ("Tap APPLY below ...", "I've queued ...") is not matched. A text smiley (`:D`) or an unclosed `!!` opener as the terminator lets the span run to the next end (an emoji, a symbol, a spaced dash, a full stop or a line break all end it). Reaches users with the
  next APK or web deploy; the founder repeats the web check.
---

# A queued sentence the Coach worded itself was never settled (9d2c7f)

## Root cause
`findQueuedSpans` matched only the six prescribed sentences of `queuedApplyLines`. The reply here was "Queued. Tap APPLY on the card to log the curd and whey.", which is none of
them, so `settledReplyText` returned the text untouched. The cloud record was right (OI-663 stored `applied`), and the restored link was right; the match never looked at them.

## Fix
A lead-in rule beside the closed list (`queuedApplyLeadIns`, `_variantSentenceEnd`). Round 1 of the plan review added the closers after a full stop, the emphasis widening and the wider sentence-start rule, and removed the lead-in "Tap APPLY below". Round 2 and the B-pass found that the END rule kept opening holes and replaced it with a first-sentence-end rule, restricted the widening to the tokens the bubble renders (`_overUnpairedToken`), and joined a prescribed span that starts inside a self-worded one. Round 4 added emoji, symbol, spaced-dash and every line-break character as ends; round 5 made an emoji a whole run of emoji parts (modifier, flag, variation selector, joiner, keycap mark). Round 3 found the same class again (runs of enders, a look-ahead on the stripped copy) and the END rule was SIMPLIFIED to the first end with its run, no abbreviation list and no look at the next word (`_isDecimalPoint`, `_opensPairToken`). The closed list, the settled words and everything stored are unchanged.

## Not changed, on purpose
The server detector (`write_claim_detector.ts`) still counts only prescribed sentences; it is telemetry and rewrites nothing. The prompt still asks for the prescribed words.
