---
bug_id: c5e3a9
date: 2026-12-01
batch: coach-parity-l3d-v
status: fixed
blast_radius: platform
symptom: >
  Found by audit (OI-538, Landing 3d plan defect D4), not reported by a user.
  The chat reply rules written for founder observation 1 (2026-09-18, commit
  b601ad7a: replies of 100 words or fewer, 60 after a photo, one short
  question instead of a checklist of demands, no tool names) never reached
  the model: they sit in captainPrompt("chat")'s suffix, and no production
  code calls captainPrompt; ai-proxy builds its prompt from captainManual()
  alone. Photo replies are made by ai-media-proxy, which never reads the
  manual and asked for "deep, personalised coaching with detailed analysis".
  Both ICBF blocks also told the model to ask a user who said they trained
  "to describe exercises, sets, reps, weights", the very checklist the
  unwired suffix banned.
concept: >
  coach_chat_reply_rules: the reply-length, asking and plain-words rules the
  coach follows on a chat turn (captainPrompt("chat")'s suffix, appended by
  ai-proxy through chatPromptHead) and on a photo or video turn
  (ai-media-proxy's mediaReplyLead), with the ICBF workout ask and the
  createCustomTemplate description agreeing with them.
sot_registry_entry: >
  coach_chat_reply_rules (new in this commit: writers CHAT_SUFFIX_LINES_NEW /
  chatSuffixLines, MEDIA_REPLY_LEAD_NEW, WORKOUT_ASK_NEW; readers ai-proxy's
  promptParts[0] via chatPromptHead and ai-media-proxy's authored prompt).
writers:
  - { file: supabase/functions/_shared/captain_manual.ts, method: "CHAT_SUFFIX_LINES_NEW / chatSuffixLines(parityTextOn) / captainPrompt('chat')", line: 625 }
  - { file: supabase/functions/_shared/media_reply_lead.ts, method: "MEDIA_REPLY_LEAD_NEW / mediaReplyLead(on)", line: 14 }
  - { file: supabase/functions/_shared/write_claim_prompt.ts, method: "WORKOUT_ASK_NEW via the workoutAsk option of icbfLogInstructions / mediaIcbfLogInstructions", line: 80 }
  - { file: supabase/functions/_shared/tools/plan/createCustomTemplate.ts, method: "createCustomTemplateTool.description (one confirming question; tool-text pair createCustomTemplate.askOnce)", line: 88 }
readers:
  - { file: supabase/functions/_shared/ai_proxy_prompt_parts.ts, method: "chatPromptHead(off)", line: 21 }
  - { file: supabase/functions/_shared/ai_proxy_prompt_parts.ts, method: "chatLeadParts({chatSuffixOff, isChatChannel, writeClaimRule, mealItems}): [chatPromptHead(chatSuffixOff || !isChatChannel), icbfLogInstructions(writeClaimRule, {mealItems, workoutAsk: !chatSuffixOff})] (B-pass A1)", line: 36 }
  - { file: supabase/functions/ai-proxy/index.ts, method: "const promptParts = chatLeadParts({...}); only .push( after it and one .join( (pinned)", line: 1117 }
  - { file: supabase/functions/ai-media-proxy/index.ts, method: "the authored prompt's first text mediaReplyLead(!mediaSuffixOff); mediaIcbfLogInstructions(..., workoutAsk: !mediaSuffixOff)", line: 751 }
hive_key_prefix: "none: server texts only"
hive_key_formula: "none"
sync_methods: none
restore_methods: none
cloud_table: none
cloud_columns: none
contract_test_path: supabase/functions/_shared/chat_suffix_test.ts
related_bugs: [e2b7d4, d9d77c, 5b8e3d, c7d4e2]
recurrence: >
  Not a recurrence of a fixed bug: the suffix was written in b601ad7a and
  never wired, so it never worked. Same family as OI-538's other landings
  (e2b7d4, 5b8e3d, c7d4e2): one rule written in two places that disagree
  (here the suffix banned the checklist the ICBF block asked for). d9d77c
  made captain_manual.ts the shared module with captainPrompt(channel) as
  the proactive triggers' entry; the chat channel was added to it later and
  no caller took it. The fix wires the one caller and pins it by source
  (chatPromptHead called once, with the channel term).
ist_handling: >
  Not applicable: texts only.
cross_account_guard: >
  Not applicable: no read or write of user data.
provider_invalidations: >
  None.
telemetry_op_types: >
  ai-proxy's system_prompt_size line gains chat_suffix=<bool>; ai-media-proxy
  logs `[ai-media-proxy] chat_suffix=<bool>` once per request.
forbidden_patterns_checked: >
  Kill switch DISABLE_COACH_CHAT_SUFFIX (exactly "true", read once per
  request in each proxy): OFF = the manual alone for ai-proxy (no suffix),
  the old ICBF workout ask in both blocks (the builders' default, so both
  icbf_blocks_pre_*.json goldens are unchanged) and the old media persona
  pair (golden _shared/testdata/captain_prompt_chat_pre_3d_v.json, captured
  at 704c3cfe). The suffix LINES follow the text switch
  DISABLE_COACH_PARITY_TEXT_RULES: OFF = today's lines byte for byte (the
  same golden). The OFF strings live only in _shared/parity_text_legacy.ts
  (importers pinned; media_reply_lead.ts, ai-proxy and ai-media-proxy join
  the list). No new prompt site: ai-proxy keeps one `let systemPrompt` and
  four `asAuthoredPrompt(` (pinned).
proposed_fix: >
  captainPrompt("chat")'s suffix built from lines (ON: no photo line, "in one
  line unless a block below asks for more", one short question with no
  banned example, the /LOG and /SWAP line narrowed to a whole workout or ONE
  exercise swap whose details are missing, every exact reply line of a block
  below wins); ai-proxy's first prompt part is chatPromptHead(chatSuffixOff
  || !isChatChannel); both ICBF blocks ask once or point to /LOG; a 60-word
  lead for photo and video replies in ai-media-proxy; createCustomTemplate
  asks one confirming question instead of the (a)..(d) list.
regression_test_planned: >
  supabase/functions/_shared/chat_suffix_test.ts (new, 14 at build, 15 after the
  B-pass folds: the four cells
  against the golden and an exact ON literal, the ON suffix sentences, the
  assembled chat prompt for a FREE, an OLD_APP and a PRO caller with the tile
  capability (every quoted line of the blocks below still present, no
  checklist ask anywhere), both ICBF builders with workoutAsk, the media lead
  ON / OFF, createCustomTemplate's description, the wiring in both proxies);
  _shared/captain_manual_chat_test.ts (the suffix slice only: the photo line
  absent, the suffix's own exercise-name line, absent from the other
  channels); _shared/captain_manual_food_type_test.ts and
  test/contracts/coach_write_claim_wiring_test.dart repointed;
  _shared/parity_text_rules_test.ts (14 entries, the importer list, the ON
  golden re-captured with the new pair);
  test/contracts/server_text_snapshot_paths_test.dart (media_reply_lead.ts
  scanned).
touched_layers_checked:
  - { tier: 1, name: client_code, status: not_applicable, evidence: "No lib/ change; the app already shows /LOG and /SWAP (compass_tools_sheet.dart)." }
  - { tier: 2, name: hive_local_state, status: not_applicable, evidence: "No Hive write." }
  - { tier: 3, name: postgres_schema, status: not_applicable, evidence: "No schema change." }
  - { tier: 4, name: postgres_data, status: not_applicable, evidence: "No data change." }
  - { tier: 5, name: migrations_applied, status: not_applicable, evidence: "No migration." }
  - { tier: 6, name: edge_function_code_vs_deploy, status: fixed_in_this_batch, evidence: "ai-proxy and ai-media-proxy deployed after the merge (versions recorded in the B-pass section); weekly-report imports captain_manual.ts but never reads the chat suffix (grep: no captainPrompt call), so it is not redeployed" }
  - { tier: 7, name: cron_jobs, status: not_applicable, evidence: "None." }
  - { tier: 8, name: rls_policies, status: not_applicable, evidence: "None touched." }
  - { tier: 9, name: storage, status: not_applicable, evidence: "None touched." }
  - { tier: 10, name: secrets, status: verified, evidence: "New optional secret DISABLE_COACH_CHAT_SUFFIX; unset = ON; nothing to set." }
  - { tier: 11, name: external_services, status: not_applicable, evidence: "Gemini receives different text only." }
  - { tier: 12, name: client_to_server_contract, status: verified, evidence: "the /LOG and /SWAP names the suffix and the ICBF ask use are the app's Compass tools (compass_tools_sheet.dart:47 is Swap exercise)" }
impact_analysis: >
  Platform tier (Edge Function prompts for every coach user). What a user
  meets on a chat turn: replies of about 100 words unless they asked for a
  plan or a long answer, one short question when something is missing
  instead of a list of demands, no internal tool or field names; after "I
  trained today" with no details, one question or a pointer to /LOG instead
  of "describe exercises, sets, reps, weights"; for a template, one
  confirming question ("Gym, 4 days a week, about an hour?"). On a photo or
  video: 60 words or fewer and at most one question. Pre-launch: every
  account is a testing account. Device checks 6, 8, 9 and 10 of the plan run
  on the next APK; OI-556 removes the switch once they pass.
---

# The coach's chat reply rules never reached the model

Plan: `docs/plans/2026-12-01-coach-parity-l3d.md` (section 3d-v, rounds 3-10); record
`docs/plan-reviews/coach-parity-l3d-v.md`.

## What was measured

- At the base `704c3cfe`, `git grep -n "captainPrompt(" -- supabase/functions` named no caller outside
  `captain_manual.ts` and its tests; ai-proxy's first prompt part was `captainManual()`.
- The golden `_shared/testdata/captain_prompt_chat_pre_3d_v.json` was captured at the base by
  `_shared/testdata/capture_pre_3d_v_golden.ts` with the text switch OFF: the whole chat prompt, its suffix alone (1438
  chars) and ai-media-proxy's persona pair read from the source literals (279 chars). `CHAT_SUFFIX_LINES_OLD.join("")`
  and `MEDIA_REPLY_LEAD_OLD` equal it.
- The plan asked for the ai-proxy line ranges in `docs/sot_registry.yaml` to be recomputed: every ai-proxy entry uses
  `1-9999` or no range (as 3d-iii found), so none needed it. Two `captain_manual.ts` ranges were already stale before
  this piece (they still cited `472-552` / `498-552`, from before 3d-iii added the parity passage); recomputed from their
  anchors (the Unit 2b and Unit 3b-2 comment blocks to the end of `captainManual()`): `504-608` and `527-608`. This
  piece's own edits sit after `captainManual()` and move neither.
- The re-captured ON golden `_shared/testdata/parity_texts_on_3d_iii.json` gained exactly one line (the
  `createCustomTemplate.askOnce` entry): `git diff --stat` 1 insertion.
- The whole `_shared/`, `ai-proxy/`, `ai-media-proxy/` and `weekly-report/` Deno tests and the two Dart contract files
  are green on the build.
- CI's first run on `de6d2564` was red on one test: `test/contracts/ai_proxy_day_injection_test.dart` pinned ai-proxy's
  exact line `import { antiFabricationRule } from "../_shared/ai_proxy_prompt_parts.ts";`, which this piece widened to
  bring `chatPromptHead` too. The pre-push sweep of `test/` grepped the changed call texts but not the import lines
  (CLAUDE.md 4.9, "extracting or moving code breaks source-grep contracts"). Repointed to the import's name list (a
  regex on the braces); a mutant renaming the imported name reddens it. A sweep of `test/` for every other changed
  line (imports, the `promptParts` line, both ICBF calls, the size log, the media persona, the template description,
  the builders' signatures) found no other pin.

## Recorded decisions

- D-1. The suffix is appended for a chat turn only, behind its own switch (the founder's observation 1 is the decision;
  the wiring was what was missing). The (text OFF, suffix ON) cell brings back the old "ALWAYS ask (a)..(d)" description
  beside the new ICBF ask: an accepted rollback cell, not a target.
- D-2. The photo line leaves the chat suffix; the 60-word rule lives in ai-media-proxy's lead (photo turns never read
  the manual). The whole persona pair is replaced, so no "detailed analysis" demand is left beside the cap.
- D-3. Where the suffix's "one line" meets the write-claim block's result report, the block wins ("unless a block below
  asks for more"); every exact reply line or order of a block below wins.
- D-4. weekly-report is not redeployed: it imports `captain_manual.ts` but never calls `captainPrompt`.

## Mutations (rule 21)

Each mutant one exact-substring replacement (anchor count 1), the five Deno files run
(`chat_suffix_test.ts`, `captain_manual_chat_test.ts`, `parity_text_rules_test.ts`, `write_claim_prompt_test.ts`,
`captain_manual_food_type_test.ts`; baseline 69 green), the file restored by copy.

| # | Mutant | Red |
|---|---|---|
| 1 | the exercise-name line deleted from the ON chat suffix | 2 |
| 2 | the exercise-name sentence moved into the morning suffix | 1 |
| 3 | today's checklist line back under ON | 2 |
| 4 | v9's widened "If no tool can do it here" sentence | 2 |
| 5 | today's generic "(a full workout, a swap)" condition | 1 |
| 6 | "has not given the details" dropped | 1 |
| 7 | "unless a block below asks for more" dropped | 1 |
| 8 | the photo line back under ON | 2 |
| 9 | `chatSuffixLines` ignores its argument | 2 |
| 10 | `chatPromptHead` inverted | 6 |
| 11 | ai-proxy calls `chatPromptHead(chatSuffixOff)` without the channel term | 1 |
| 12 | ai-proxy's `workoutAsk` inverted | 1 |
| 13 | ai-proxy's `chat_suffix=` log field dropped | 1 |
| 14 | the ai-proxy ICBF swap skipped (old sentence under ON) | 2 |
| 15 | the media ICBF swap skipped | 1 |
| 16 | `workoutAsk` truthy instead of `=== true` | 3 |
| 17 | the media lead under OFF too | 1 |
| 18 | ai-media-proxy's lead follows the switch inverted | 1 |
| 19 | ai-media-proxy passes no `workoutAsk` | 1 |
| 20 | the switch truthy instead of exactly "true" | 1 |
| 21 | createCustomTemplate's description back to the (a)..(d) list (tool file only) | 2 |
| 22 | one OFF suffix line edited | 1 |

22 of 22 red.

## B-pass folds

Two context-blind Sonnet seats on `31a0f53f` (review `docs/reviews/coach-parity-l3d-v-bpass.md`, closure
`docs/audit/coach-parity-l3d-v-bpass.closure.yaml`): no P0/P1; seven P2 and two P3, all folded.

- A1: the first two prompt parts come from `chatLeadParts` (`_shared/ai_proxy_prompt_parts.ts`), which ai-proxy and the
  tests both call; every mention of `promptParts` in ai-proxy's code is pinned to the declaration, a `.push(` or the one
  `.join(` (an allow-list, so an index write, a `splice` or a reassignment reddens).
- A2: ai-media-proxy reads the switch before the prompt, and only `+` sits between the lead and the image bullets.
- A3: `chatPromptHead`'s doc names both reads of the text switch (ai-proxy's `parityTextOn` and the one inside
  `captainManual()` / `captainPrompt()`; same env per request).
- B1: the `createCustomTemplate` question names the equipment and days per week the snapshot shows and asks the session
  length and focus if the user has not said them (the snapshot carries no session length: `ai_snapshot_builder.dart`
  137-142 equipment, 264 `plan_target`, 1449 `days_per_week`; `session_duration_minutes` is profile-only). B6: all four
  given = no question.
- B2: the REPLY LENGTH rules say a block below that gives an exact reply line or an order (what goes first, what to
  say) wins, so the write-claim block's "queued line(s) FIRST" beats "Numbers first"; one short opener naming the move
  is allowed (the manual's "Name the move you are making").
- B3: the assembled-prompt test names the lines that must win (six queued lines, "Put the queued line(s) FIRST", both
  day-swap lines, the five tile lines) and asserts each BELOW the suffix; it assembles the recent-actions addendum too.
  The earlier check grepped its lines from the prompt it then searched.
- B4: `WORKOUT_ASK_NEW` and `MEDIA_REPLY_LEAD_NEW` pinned as literals.
- B5: the /SWAP clause applies to a swap whose exercise is not named; a substitute request for a named exercise gets a
  proposal; without the tool (a FREE caller has no swapExercise) the suffix points to /LOG or /SWAP.
- The ON golden `parity_texts_on_3d_iii.json` re-captured after the reviewed template wording: one line changed.

Fold mutants (one exact replacement each, the five Deno files, baseline 70 green, restored by copy):

| # | Mutant | Red |
|---|---|---|
| 1 | ai-proxy strips the suffix from `promptParts[0]` before the prompt | 1 |
| 2 | ai-proxy injects the suffix header into the OFF ICBF part | 1 |
| 3 | ai-proxy rebuilds `promptParts` with `splice` | 1 (survived the first index-only pin; the allow-list pin kills it) |
| 4 | ai-media-proxy without its switch read before the prompt | 1 |
| 5 | the "detailed analysis" demand re-added after the media lead | 1 |
| 6 | the workout ask reworded into a checklist | 1 |
| 7 | the media lead asks for a full breakdown | 1 |
| 8 | "queued line(s) FIRST" -> "LAST" (both copies) | 3 |
| 9 | the deference line moved back into ASKING FOR DATA | 2 |
| 10 | the substitute clause dropped | 2 |
| 11 | the no-tool pointer dropped | 2 |
| 12 | the opener allowance dropped | 2 |
| 13 | the template guesses "about an hour" again | 5 |
| 14 | the template asks even when all four are given | 5 |
| 15 | `chatLeadParts`' ask follows the channel too | 1 |
| 16 | `chatLeadParts`' head ignores the channel | 2 |
| 17 | `chatLeadParts` ignores the write-claim rule | 1 |

17 of 17 red. The Dart pins (`coach_write_claim_wiring_test.dart`, `server_text_snapshot_paths_test.dart`,
`ai_proxy_day_injection_test.dart`) are green after the folds.

## Delta seat

A fresh seat on `4aa62e38`: no P0/P1. One P2: the allow-list pin matched `promptParts` plus a 40-character window
with a global regex, so a second mention inside the window (`promptParts.push(promptParts[0] = "x", ...)`) was never
checked; now every mention is found with `matchAll` and checked from its own index, and `/* */` blocks are stripped.
P3s folded: the opener comes "after anything a block below puts first"; the template calls without asking when "the
user has said, or the snapshot shows, all four". Delta mutants (the five Deno files, baseline 70 green): the index
write inside a `.push(` 1 red; a spread copy 1 red; the opener allowance without its order clause 2 red; the
all-four rule back to the user's words only 5 red; an index write inside a block comment stays green (equivalent, by
design). The ON golden re-captured (one line).

