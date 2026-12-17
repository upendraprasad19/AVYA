# Coach one-rule, Batch 3: coach texts, write-tool limits, rank names and age vs the app's rules

Plan v4 (review #1: 10 P1, 5 P2; review #2: 4 P1, 11 P2; all taken; Units F and E each rewritten after their own
section review #1). Review #2's verdict on the whole plan was
"not converged": its design findings were in Unit F (where the bounds go on the draft path and the flag-off twin
validator) and Unit E (the grace rule). Per §4.12.1 the unit is split and the converged piece ships first:
**PR 1 = Units D, C, A, B, G** (review #2's findings on these are a status label and source pins, no design
change); **PR 2 = Unit F**; **PR 3 = Unit E**. F and E each get their own two review rounds on their section
(as revised below) before they are built, and their own plan-review record.

Branch `coach-one-rule-b3`. Rule: root `CLAUDE.md` §4.4 rule 25. Board items: OI-591, OI-593, OI-601, OI-604,
OI-615, OI-664, OI-692 (all re-read against `main` at `f7ed5bec6` on 2026-12-17 by three read-only seats: each still
true; line numbers below are that tree's).

Execution mode: **inline** (one session, one worktree). Tier: **L** (Edge Functions and the AI prompt). Seven items,
so a closure ledger `docs/audit/coach-one-rule-batch3.closure.yaml` (Gate 40) and one diagnose doc per item.

Bug history (§4.1.5): `docs/diagnoses/INDEX.md` searched for water size, queued line, rank label, age, logMealByText
description, vision budget. No earlier fix of the same defect; each is the rule-25 class (a second copy of an app
rule on the server), not a recurrence of one bug. OI-664 is the stated remainder of OI-654 (diagnose cited in its
doc's `related_bugs`).

Founder choices. Two items carry a product choice, asked in chat on 2026-12-17; the plan builds the recommended
option, and each is one constant or one sentence to change if the founder answers otherwise before merge:
- OI-593: the coach states the app's split (free 3 scans + 1 cart check a day, PRO 10 + 10).
- OI-604: one set of logging limits everywhere (reps 1 to 60, weight up to 500 kg, 20 sets per log).

Deploys after merge (no schema change, no migration): `ai-proxy`, `ai-media-proxy`, `proactive-coach-promotion`,
`evaluate-rank-promotions`, plus any other function whose import closure holds a changed `_shared/` file with a
behaviour change (found at deploy time). App halves ship with the next APK; each unit says what an old build sees.

## Unit A. OI-591: the coach's water sizes are the app's

**Writer / reader.** The app's quick-add sizes are inline literals in
`lib/features/home/widgets/water_quick_sheet.dart:177-205` (SMALL GLASS 150, GLASS 250, BOTTLE 500, LARGE 750) and
`lib/features/nutrition/widgets/hydration_card.dart:122,124` (+250, +500). The server's copy is the literal
`Water: 2 glasses=500ml, 1 bottle=750ml, 1 cup=250ml, 1 litre=1000ml.` at
`supabase/functions/_shared/write_claim_prompt.ts:133` (ai-proxy, `icbfLogInstructions`) and `:177` (ai-media-proxy,
`mediaIcbfLogInstructions`). "A bottle" logs 750 ml from the coach and 500 ml from the app's BOTTLE button.

**Fix.**
1. App: new `lib/core/constants/water_sizes.dart`: `kWaterQuickSizes`, an ordered const list of `(key, label, ml)`:
   `small_glass` / SMALL GLASS / 150, `glass` / GLASS / 250, `bottle` / BOTTLE / 500, `large` / LARGE / 750. The
   quick sheet builds its four buttons from the list; the hydration card's two buttons read the `glass` and `bottle`
   entries; `nutrition_provider.dart:428` `increment()` reads `glass`. No visible change. Before editing: `grep -rn`
   `test/` for the old literals (`_addWater(150`, `'+ 250ML'`) and repoint any source pin.
2. Server: new `_shared/water_sizes.ts`: `WATER_QUICK_SIZES` (same keys and ml) and `waterSizesLine()` returning
   `Water: 1 small glass=150ml, 1 glass=250ml, 1 bottle=500ml, 1 large bottle=750ml, 1 cup=250ml, 1 litre=1000ml.`
   The four named sizes come from the table; `cup` (the model's word for a glass, same 250) and `litre` (a unit)
   are stated in the registry row as words the app has no button for.
3. `write_claim_prompt.ts`: both builders gain the opt-in `opts.waterSizes?: boolean`, the same pattern as
   `mealItems` / `workoutAsk` (undefined = today's bytes, so no frozen-golden assertion changes:
   `write_claim_prompt_test.ts:98-101,212-221` call the builders with no such option). With it true the block holds
   `waterSizesLine()`; the old literal stays in place for the off path. Callers: ai-proxy passes its per-request
   `parityTextOn` (`ai-proxy/index.ts:1044`) through a new optional field of `chatLeadParts`
   (`ai_proxy_prompt_parts.ts:34`); ai-media-proxy reads `isParityTextRulesDisabled()`
   (`_shared/parity_text_legacy.ts:19`) once beside `ruleOn` (`ai-media-proxy/index.ts:738`) and passes its
   negation at `:760`. So the new line is live by default and `DISABLE_COACH_PARITY_TEXT_RULES=true` restores the
   old bytes.
4. Fixture `_shared/testdata/water_sizes_fixture.json` (`sizes: [{key, ml}]`). Deno test
   `_shared/water_sizes_test.ts`: the table equals the fixture; the line holds each `<n>ml` beside its word; both
   prompt builders with `{waterSizes: true}` contain the line and not `1 bottle=750ml`, and without the option are
   byte-equal to today (the frozen goldens already assert that). Dart test
   `test/contracts/water_sizes_parity_test.dart`: `kWaterQuickSizes` equals the fixture, and a widget pump of the
   quick sheet finds each label and adds its ml (the buttons use the table, not a literal).
5. `hydration_card_layout_test.dart:22` greps the card for `'+ 250ML'`: repointed to the table-built label.
   `nutrition_provider.dart:432` `decrement()` reads the same `glass` entry as `increment()`.
6. Source pins of the two call sites, repointed with the new argument: `chat_suffix_test.ts:328` (the exact
   `chatLeadParts({...})` call text in `ai-proxy/index.ts`) and
   `test/contracts/coach_write_claim_wiring_test.dart:131` (the exact `mediaIcbfLogInstructions(ruleOn, {...})`
   text). Both then PROVE production passes `waterSizes` (`chat_suffix_test.ts:118-123` calls `chatLeadParts`
   without the field and so never could).
7. Registry rows `fn:ai-proxy` / `fn:ai-media-proxy` water sizes: `test:` naming App `kWaterQuickSizes` and Port
   `WATER_QUICK_SIZES` (not `pinned`: the registry test's T3b needs a file in the function's own directory to
   import the Port, and both functions reach it through `write_claim_prompt.ts`). T4 needs one test file holding
   both words: the Dart parity test also reads `supabase/functions/_shared/water_sizes.ts` and checks the
   `WATER_QUICK_SIZES` table text against the fixture.

**Old builds.** Server-only for the user-visible defect; the app change is a refactor.
**Mutation.** `bottle` ml 500 -> 750 in the TS table: Deno fixture test reddens. A literal restored in the quick
sheet: the widget test's table check reddens only if the value differs, so also mutate the Dart table (750) and see
the fixture test redden.

## Unit B. OI-593: the coach states the scan and cart allowances the app shows

**Writer / reader.** The app shows and enforces per feature: `lib/core/constants/app_constants.dart`
`freeScanMealPerDay = 3`, `proScanMealPerDay = 10`, `freeCartAuditorPerDay = 1`, `proCartAuditorPerDay = 10` (shown
in `subscription_section.dart:183-217`, `scan_meal_section.dart:101`). The server enforces ONE combined counter
(`enforce_vision_analysis_daily_limit`, migration 153: free 4, PRO 20) and the manual says so:
`captain_manual.ts:334` "Scan-meal and Cart Auditor share ONE daily budget: free 4/day combined, PRO 20/day
combined". A free user told "4 a day combined" is stopped by the app at the 3rd scan's successor.

**Fix (recommended option).**
1. `_shared/ai_limits.ts`: four new constants `FREE_SCAN_MEAL_DAILY`, `PRO_SCAN_MEAL_DAILY`,
   `FREE_CART_AUDITOR_DAILY`, `PRO_CART_AUDITOR_DAILY` (3, 10, 1, 10), with a comment that the trigger enforces
   their sums.
2. Manual: the template at `captain_manual.ts:334` becomes `- ${PARITY_MANUAL_NEW.voice} AI-personalized...`.
   The existing `voice` pair is EDITED, not a new pair (`withParityManualOff` is `split(new).join(old)`,
   `captain_manual.ts:703-704`: `new` must occur once in the ON manual and `old` never):
   NEW.voice = `Meal scans: free 3/day, PRO 10/day. Cart Auditor checks: free 1/day, PRO 10/day\n- Morning brief`
   (numbers interpolated from the four constants); OLD.voice = `Scan-meal and Cart Auditor share ONE daily budget:
   free ${FREE_VISION_DAILY_CAP}/day combined, PRO ${PRO_VISION_DAILY_CAP}/day combined\n- Voice notes to coach\n-
   Morning brief` (`parity_text_legacy.ts` already imports `ai_limits.ts`). The OFF manual is byte-identical (the
   frozen `captain_prompt_chat_pre_3d_v.json` / `parity_texts_pre_3d_iii.json` stay green unedited). Pair count stays
   17. `parity_texts_on_3d_iii.json` re-captured (`manual_new.voice`). `_shared/captain_manual_limits_test.ts:23-26`
   (asserts the ON manual holds the `combined` sentence) repointed to the new line.
3. `test/contracts/ai_message_limit_parity_test.dart`: the four TS constants equal the four Dart constants, and
   free + free and pro + pro equal the vision caps exactly (today `>=`). The Deno assertion is the repointed
   `captain_manual_limits_test.ts` (ON manual holds the new line and not `combined`).
4. Registry row for the manual's budget: `test:` (the Dart parity test; manual prose is never `pinned`); its
   States text names `supabase/functions/_shared/ai_limits.ts`, which the test already quotes (T4). The combined server counter stays (`own:` on the trigger row:
   the server's counter is a ceiling equal to the app's sum; decided here).

**Old builds.** Text only.
**Mutation.** `FREE_SCAN_MEAL_DAILY` 3 -> 4: the Dart parity test reddens.

## Unit C. OI-601: `logMealByText` no longer describes a timer or a tool that is "coming later"

**Writer / reader.** `tools/nutrition/logMealByText.ts:105`: "Always trivial-class — the user gets a 5-second
auto-confirm card ... (that's suggestMeal, coming later in Phase C)". The app's tool card needs APPLY for every
class (`tool_confirm_card.dart:41-44`), and `suggestMeal` is registered (`tools/registry.ts:22,54`).
`applyWriteClaimDescriptions` (`write_claim_prompt.ts:289-345`) already swaps the card sentence when the
write-claim or meal-items rule is on; the `suggestMeal` clause is never rewritten, and the base text is pinned by
the frozen goldens `tool_declarations_pre_3d_i.json` / `parity_texts_pre_3d_iii.json`.

**Fix.** The frozen `parity_texts_pre_3d_iii.json` holds the `coming later` clause in all four write-claim /
meal-items states and `parity_text_rules_test.ts:185` compares `applyParityDeclarations(declsFor(wc, mi), false)`
to it, so a swap inside `applyWriteClaimDescriptions` would redden it (review #1). The clause goes through the
parity layer instead:
1. Base text `logMealByText.ts:105`: the clause becomes `(the suggestMeal tool answers that, when it is
   offered)`: `suggestMeal` is PRO-tier (`suggestMeal.ts:735`) and absent from a free user's declarations. `PARITY_TOOL_TEXTS` gains a
   row (tool `logMealByText`, path `description`, `new` = that clause) and `PARITY_TOOL_OLD` its old text, so the
   parity switch off serves the frozen bytes. `parity_text_rules_test.ts:243` ("no entry names a tool
   `applyWriteClaimDescriptions` rewrites") is narrowed: a `logMealByText` row is allowed only when neither its `new`
   nor its `old` text contains, or is contained in, `MEAL_OLD_CARD` / `MEAL_OLD_LOG` / their NEW twins (the two
   layers never touch one span), and the write-claim-on declaration still holds `MEAL_NEW_CARD`. The row count
   assertion (`parity_text_rules_test.ts:225`, 25 today) moves to 26 in PR 1; `parity_texts_on_3d_iii.json` re-captured.
   `write_claim_prompt_test.ts:170-171` (base still holds `MEAL_OLD_CARD` / `MEAL_OLD_LOG`) stays true.
2. The card sentence ("5-second auto-confirm card") stays the write-claim layer's job, already swapped whenever
   the write-claim or meal-items rule is on. It is served only with BOTH `DISABLE_WRITE_CLAIM_RULE` and
   `DISABLE_COACH_MEAL_ITEMS_RULE` set: the emergency-off record, stated in the registry row, not changed.
3. Sweep test (Deno, no `index.ts` boot; the builder at `parity_text_rules_test.ts:174-176` plus
   `applyParityDeclarations(.., true)`, mirroring `tool-loop.ts:370`): with all rules on, no served tool
   description or parameter description holds `auto-confirm`, `5-second`, `5 seconds`, `coming later`, `Phase C`,
   `Phase D`.
4. Registry row `tool:logMealByText` description: `test:` (the sweep test, which holds the quoted path
   `supabase/functions/_shared/tools/nutrition/logMealByText.ts` for T4; coach prose is never `pinned`).

**Old builds.** Text only. **Mutation.** Base clause restored: the sweep and the parity row's once-only check redden.

## Unit D. OI-615: one list of rank names on the server

**Writer / reader.** App: `kRankLadder` `displayName` (`rank_ladder_data.dart`). Server: three copies:
`_shared/rank_engine.ts` `LADDER[].displayName` (the port), `_shared/ceremony_text.ts:30-42` `RANK_DISPLAY`
(used by `evaluate-rank-promotions/index.ts:462`), `proactive-coach-promotion/congrats.ts:7-18` `RANK_LABELS`
(used at `:68`). All equal today; nothing holds them equal.

**Fix.**
1. `rank_engine.ts`: `export function rankDisplayName(code: string): string`: the ladder entry's `displayName`,
   the code itself for an unknown code (today's behaviour of both copies).
2. `ceremony_text.ts`: `RANK_DISPLAY` deleted; `rankDisplayFor` returns `rankDisplayName(code)`. `congrats.ts`:
   `RANK_LABELS` deleted; imports and calls `rankDisplayName`.
3. Fixture: `rank_ladder_fixture.json` entries gain `display_name`. `rank_rules_test.ts` asserts
   `rankDisplayName(code)` per entry and the unknown-code fallback; `server_rank_rules_parity_test.dart` asserts
   `kRankLadder` `displayName` per entry.
4. `test/contracts/proactive_coach_promotion_test.dart:234-258` (source-grep of five `code: "Label"` pairs in
   `congrats.ts`) repointed: `congrats.ts` imports `rankDisplayName`, holds no `RANK_LABELS`, and the five labels
   are asserted through the fixture. `index_test.ts` "ZZZ" and `ceremony_text_test.ts` stay green unedited; the test's ghost-code checks stay.
   Other readers of `rankDisplayFor` (`captain_manual.ts:133,222`, `getPromotionStatus.ts:262,275,287`) are
   unchanged; `rank_engine.ts` imports nothing, so no cycle.
5. Registry rows: congrats `pinned` with Port `rank_engine.ts` `rankDisplayName` (`congrats.ts` imports it
   directly). Ceremony (`fn:evaluate-rank-promotions`): Port `_shared/ceremony_text.ts` `rankDisplayFor` (what
   its `index.ts` imports; T3b), with `ceremony_text_test.ts` reading `rank_ladder_fixture.json` per entry.

**Mutation.** One `displayName` changed in `rank_engine.ts`: Deno fixture test reddens; one in the fixture: Dart
test reddens.

## Unit E. OI-664: the other prescribed lines settle too

**PR 3 of this batch** (branch `coach-one-rule-b3e`). Section v3: the whole-plan reviews, this section's review #1
(1 P0, 11 P1, all taken) and review #2 (verdict converged; 4 P1 and 3 P2, all taken below) are folded in.
Client-only: no Edge Function bytes change, no deploy.

**Writer / reader.** `lib/features/ai_coach/services/queued_line_settlement.dart` `settledReplyText` renders the
six `queuedApplyLines` as a settled word from the linked card's fact (`intentFactOf`). Not covered:
(a) "Queued. Tap CONFIRM to log it." and (b) "Queued. It logs in 5 seconds unless you tap SKIP."
(`write_claim_detector.ts:94-102` `QUEUED_LINES` `confirm` / `skip`, still prescribed by
`write_claim_prompt.ts:67,69`; legacy tag cards: `PendingLogAction` and the workout draft, in memory, removed
after they settle, no link to the reply); (c) "Confirm below and it's done." (`day_swap_routing.ts:57-58`, served
only with the write-claim rule switched off: with the rule on, the default, the server replaces it with "Tap APPLY
below to swap them.", already one of the six; the day-swap card is a typed intent linked through `tool_intents`);
(d) "Tap Complete workout on the tile below to finish today." (`completion_tile_routing.ts`
`COMPLETION_TILE_REPLY_LINE`) and its sibling `COMPLETION_TILE_FC2_AUTO_TEXT`; the tile's state is
`coachBox['completion_prompt_<IST date>']` (`completion_prompt_store.dart`: `created_at`, always UTC, restamped by
`reshow`, and `resolved_at`), not linked to a reply. All four are built; none is closed as "not needed".

**Fix.**
1. Families. `QueuedSpan` gains `family` (apply, tag, tile; default apply) and `settleQueuedLines` settles each
   span by its OWN family (today `_settledWord`, `:337`, is one word for all spans; a reply can hold an apply
   sentence and a tag sentence). Its signature changes to take one fact per family; the fuzz test (`:732`) and the
   `state:` calls of the rules test are repointed in the same commit. The merge loop (`:172-180`) widens a
   prescribed span across a following one only within ONE family. New exact-needle lists beside
   `queuedApplyLines`, which stays at six (`queued_line_sentences_parity_test.dart:39-40`): `tagLines`,
   `tileLines`, and `applyExtraLines` (see 3). No lead-in rule for the new lists; the 160-character bound applies
   to lead-in variants only. The pre-filter `_mayHoldQueuedLine` (`:589`) accepts the lower-case words `apply`,
   `confirm`, `skip`, `tile` (one extra scan per bubble; byte-identical output when nothing matches). The kill
   switch `disable_queued_line_settle` is read after the spans are found (`:542`) and returns the stored text for
   every family. The file header and the comment at `:34-38` are rewritten.
2. Words and states. apply: the existing words from the linked cards' facts, including the `unbackedFresh` and
   unlinked states, which apply to the APPLY family ONLY: `settledReplyText` (`:~545`) today returns the
   "I couldn't queue that" word for every span when `refs.isEmpty` on a fresh reply, and almost every tag or tile
   reply has no refs. tag: the existing neutral `kQueuedSettledNoCard` ("That card is no longer open.") for every
   end state (logged, skipped, expired, never made, app restarted). tile: a new `That tile is no longer open.` for
   every end state.
3. (c) day swap: no family of its own. `applyExtraLines = ["Confirm below and it's done."]` is matched as an
   apply-family needle and settles from the same linked facts as APPLY. Reason for not more: the sentence reaches
   a user only with the server's write-claim rule switched off.
4. (a)/(b) tag cards. The reply bubble carries no key today (`ai_coach_provider.dart:1139-1146`; restore
   `:352-359`), so:
   - `ChatMessage` gains optional `replyKey` (the turn's Hive key, a String), set at the three live reply sites
     (`:826`, `:1171`, `:1265` regions) and in `ChatHistoryNotifier.build` (`entry.key`), and copied in
     `copyWithMediaState` (`:144`). NOT `coachKey`: `chat_area.dart:150` derives `isSavingMedia` from it.
   - The cards stay where they are created. A small `Notifier<Set<String>>` (`coachTagExpectedProvider`, emits a
     NEW set on every change, cleared on an auth change, at most 50 keys) holds "a card is expected for this
     reply": the key is added right after `_registerQueuedIntents`, before `replaceLastMessage`, only when
     `aiResponse.actions.isNotEmpty`, and removed in a `finally` that wraps the region from that add to after
     `addIntents`. The auth re-send inside the catch (`:1245-1265`) has its OWN try/finally for its own add and
     remove (a double remove of the same key is harmless). No time grace.
   - `PendingLogAction` gains a non-final `replyKey`, assigned in `addActions(..., {String? replyKey})` right after
     `_parse` (no constructor edits). `WorkoutDraft` gains `replyKey` AND `heldReplyKey` as STATE fields
     (constructor, `_parseDraft`, every field of the hand-written `copyWith`, `:2118-2145`): the notifier keeps
     `_heldReplyKey` beside `_heldDraftData` (set and overwritten together at `:2219`, reset in `build()` `:2174`),
     `_emit` (`:2190`) writes `heldReplyKey: _heldReplyKey` the way it derives `hasHeldDraft`, and
     `_applyHeldOrClear` (`:2323`) passes the held key into the new draft. `setDraft(data, {replyKey})`.
   - `addActions` also records, in a second small set (`coachTagCoveredProvider`, same cap and clearing), the reply
     keys for which it dropped an action because a typed card covers it (`:1760`, `:1772`).
   - A tag sentence of reply K is LIVE when: K is expected; or a card in the UNFILTERED
     `pendingLogActionsProvider` has `replyKey == K`, is neither logged nor dismissed, and is not a stale food card
     (`isStaleFood`); or the workout draft has `replyKey == K` and is not saved (a failed card with Retry is live);
     or the draft's `heldReplyKey` is K; or K is in the covered set AND a typed card linked to the reply is live
     (`IntentFact.live`). Otherwise the neutral word. Nothing durable is added: after a restart, and for a restored
     cloud reply, every tag sentence reads the neutral word. Stated residue: a food card that goes stale flips its
     sentence at the next rebuild, not on the hour (no timer).
   - `settledReplyText` gains ONE optional named argument (the tag fact); `chat_area.dart` (which already watches
     both card providers unfiltered, `:25-29`) computes it and adds watches of the two new sets.
5. (d) tile. `settledReplyText` already takes a `clock` and reads `coachBox`; it reads the two candidate rows and
   calls a pure `tileFactOf(rows, replyAt, now, todayIst)` (`now` and `todayIst` come from the ONE clock seam).
   Candidates: `completion_prompt_<reply's IST day>` and the next day's. The reply's tile is a candidate with
   `created_at >= replyAt` (instant comparison, zone-safe). `replyAt` is the TURN time: live, the bubble's reply
   time; rebuilt, the turn key's `created_at` WITHOUT the +1 s sort offset (`:364`), carried as a separate
   `ChatMessage.turnAt` so the margin does not rest on the model call taking longer than a second. Live: such a
   row, unresolved, dated IST today. No such row: live for 2 minutes after `replyAt` (a tile-specific grace, NOT
   the 1 h `kToolIntentTtl`), then the neutral tile word; a row that appears later flips the sentence back on the
   next rebuild. Stated residue: no timer, so the 2-minute flip shows at the next rebuild; a reply whose own
   request showed no tile reads "no longer open" while an OLDER unresolved tile (`created_at < replyAt`) is on
   screen; a tile completed from Train refreshes with the next chat rebuild, as the tile card does.
6. Server: nothing changes and no Deno test is added: `requestCompletionTile_test.ts:53` already asserts the
   tool's note equals `COMPLETION_TILE_QUEUED_NOTE`, which embeds `COMPLETION_TILE_REPLY_LINE`.
7. Parity (`queued_line_sentences_parity_test.dart`): the regex at `:30` also reads `confirm` / `skip`; test 1
   partitions the detector's sentences BY ENTRY NAME (`apply_*` and `fc2` equal `queuedApplyLines`; `confirm` and
   `skip` equal `tagLines`); the day-swap literal is read with a regex anchored on `.replace(\s*"` (the same words
   appear in the backtick block at `:51`) and equals `applyExtraLines`; both tile constants
   (`NAME\s*=\s*"([^"]*)"`) equal `tileLines`; "a model reply holding each server sentence is matched" runs for
   every family; the header is corrected.
8. Tests (`queued_line_settlement_rules_test.dart` and provider-level tests based on
   `coach_queued_reply_order_test.dart`): the case at `:81-93` moves to the tag tests. New, tag: live -> logged /
   skipped -> neutral at once; first frame with an expected key and no card -> kept; a throwing
   `updateInteractionWithResponse` -> the `finally` closes it; a throw in the auth re-send after its add; the
   media-path key; the draft keeps `replyKey` across `beginSubmit`, a failed submit and `updateSet`; held draft
   kept, replaced held draft closed; covered tag + typed live kept; NOT covered + typed live + water logged ->
   closed; typed settled + no tag card closed; a fresh tag-only reply with EMPTY refs reads the tag word, never
   the unbacked word; a rebuilt bubble (`ChatHistoryNotifier.build`) carries `replyKey` and reads neutral; a
   restored cloud reply reads neutral; the expected set is cleared on an auth change; a stale food card reads
   closed. Tile: open, resolved, old resolved row inside and past the 2 minutes, `created_at == replyAt`, the 23:59
   case, an unresolved row of a past day, the reshow flip-back. Mixed: apply + tag, tile + apply, tag + tile in one
   reply. Day swap: live / applied / dismissed / unlinked. The kill switch per family; plain prose holding
   "skip", "confirm" or "tile" is returned unchanged.
9. Docs: `lib/features/ai_coach/CLAUDE.md` row `coach_queued_line_settlement`; SoT registry; diagnose doc.

**Build order.** (1) families, lists, pre-filter, words, the apply-only unbacked rule: pure, with the rules and
parity tests; (2) the day-swap needle, then the tile; (3) the tag plumbing (`replyKey`, the two sets,
`addActions` / `setDraft`, the `finally`s), as its own commit inside the PR.
**Mutation.** Each family's fact rule inverted; each list emptied; the pre-filter back to `apply` only; the
`finally` removal dropped; the early expected add dropped; `>=` to `>` in the tile rule; `replyKey` dropped from
the draft's `copyWith`; the unbacked state applied to the tag family. Each confirmed applied (`grep -c`) before
the red is read.

## Unit F. OI-604: one set of limits for logging and creating, coach and app

**Two PRs** (section v4). Reviews #1 (6 P1, 4 P2), #2 (3 P1, 6 P2) and #3 (4 P1, 3 P2) are all folded in. Rounds
#2 and #3 found nothing material in the Train doors, the edit sheet or the server tool, and new design points each
time in the coach doors and the names, so the unit is split (root CLAUDE.md §4.12.1):
- **PR 2a** (branch `coach-one-rule-b3f`): step 1, the Train, twin, edit-sheet and `addSet` doors of step 2, step 3
  and the `tool:logSet` registry row. Converged (two rounds with no P0/P1 on this scope). OI-604 stays OPEN.
- **PR 2b** (branch `coach-one-rule-b3f2`): the coach doors of step 2 (Log workout sheet, `_executeLogSet`, tag
  draft), steps 4 to 6, the remaining registry rows, and the OI-604 close. Review #4 on that scope: converged (no P0/P1; its P2 points
  are written in below). Between the two PRs the server tool already refuses 61..100 reps and the coach sheet does not yet: the
  sheet's capture goes straight to the dispatcher, not through the server tool, so nothing is confirmed and then
  refused.

**Writer / reader (measured).** `logSet.ts:8-14`: weight 0..500, reps 1..100, sets 1..20. App: reps 1..60 on
Train (`lib/features/train/services/log_exercise_logic.dart` `kLogRepsMax`, `repsAboveCeiling`, for the
rep-counting types `_repsCeilingTypes`) and in the edit sheet on a changed box; no weight bound; no set-count
bound; the coach's Log workout sheet (`log_workout_sheet.dart:~49` `isComplete`) checks only that the boxes parse;
`_executeLogSet` (`tool_dispatcher.dart:377-390`) checks only nulls; the tag draft (`ai_coach_provider.dart`
`_parseExercise`, `conversational_log_handler.dart` `draftExerciseSets` / `submitWorkoutDraft`) has no bound. So
the coach accepts 61..100 reps that Train refuses and refuses 501 kg that Train accepts. Names:
`createCustomExercise.ts:5` and `createCustomTemplate.ts:35` need 3..60 raw characters; the app needs 1..60 after
`trim()` (`workout_repository.dart:1357-1365`, the sheet's `maxLength: 60`; a template's 60 is on the stem,
`createTemplate` `:1713-1725`). `createCustomTemplate.ts:54,:59` use JS `.trim()` where the app uses Dart `trim()`.
The media prompt's sentence (`write_claim_prompt.ts:154,:198`) says "cardio (time/distance)" but the tag draft
saves no distance for any type.

**Founder choice (asked 2026-12-17, built as recommended):** reps 1..60, weight up to 500 kg, at most 20 sets.

**Fix.**
1. App rule. `log_exercise_logic.dart`: `kLogWeightMaxKg = 500`, `kLogSetsMax = 20` beside `kLogRepsMax`, a
   message constant `kWeightTooHighMessage` beside `kRepsTooHighMessage` (which is NOT reworded: it is pinned
   verbatim), and one pure `logSetBoundsError({double? weightKg, int? reps, int? sets, String? loggingType})`
   returning a message or null. A null argument is not checked. Weight above 500 (or negative) is refused for
   `weight_reps`, `weighted_bodyweight` and a null type; reps outside 1..60 for the rep-counting types
   (`_repsCeilingTypes`) and a null type; sets above 20 whenever a count is given. Any other type string (timed,
   cardio, distance, or a string the model invented) gets no weight or reps check: the writer clears those fields
   (`fieldsClearedFor`). `bodyweight_reps` with weight 0 passes; a `weighted_bodyweight` added load has no lower
   bound today and gets none. `repsAboveCeiling` stays, implemented from the same constants.
2. Doors.
   - Train live card: `validateSetInputs` calls the rule in its `weight_reps` / `weighted_bodyweight` cases
     (`SetFailureKind.outOfRange`, the existing `WardroomCopy.activeBlockedFixWeight` label). `addSet`
     (`train_provider.dart:2332`) stops at `kLogSetsMax` rows AND its two plus buttons
     (`exercise_card.dart:1432,1672`) are disabled at that count (no silent no-op).
   - The flag-off twin `lib/features/train/screens/active_workout/exercise_card.dart` `_validateSetInputs` (`:938`)
     calls the same rule; the new weight line stays inside the 2500-character window that
     `test/contracts/rep_input_validation_test.dart` greps (3+ `_validateRepsBound(` and `return
     kRepsTooHighMessage;` unchanged).
   - Edit sheet: `editSheetUpdatesFor` (`edit_workout_log_sheet.dart:1094-1160`) checks weight on a CHANGED box
     only, with a new code beside `kRepsAboveMaxCode`, mapped in `set_log_copy.dart` (`:68`, `:95`) through a new
     OPTIONAL `weightTooHighMessage` parameter (existing callers and tests that pass only `repsTooHighMessage`
     compile unchanged); the aggregate path stays unchecked; no set-count check.
   - Coach Log workout sheet (`log_workout_sheet.dart` `isComplete`) and `_executeLogSet`
     (`tool_dispatcher.dart:377-390`) BOTH call the rule with a NULL type, so the sheet can never confirm what the
     dispatcher then refuses; both pass `sets` too (the sheet's box allows up to 99). The sheet SHOWS the rule's
     message of the first failing row as one line above the LOG WORKOUT button (today `isComplete`, `:41`, is a
     bare bool and the button is just disabled, `:~199`); a test asserts the line is visible. It comes from a sibling getter
     `boundsError` on `_ExerciseCapture`, which is null while any of the three boxes is empty or unparsable (the
     guard `isComplete` uses: an empty box is incomplete, not out of range), and the line names the exercise. A
     row whose plan prefill is already out of range (a reps text such as "60-90" prefills 75) shows the line on
     open; a sheet test covers it. The dispatcher has
     only a name (the writer's resolver reads one box, the
     dispatcher's another; copying either would be a second rule); it returns
     `ToolExecutionResult.failure(message)`, nothing written. Stated changes: (i) a timed exercise sent by the
     coach tool with reps above 60 is refused, where the writer used to drop the reps; (ii) the coach sheet
     refuses reps outside 1..60, weight above 500 and more than 20 sets for every row; a timed row's reps box,
     which the sheet already requires and the writer ignores, is held to 1..60 as well (reps 0 used to be sent).
   - Tag draft: `submitWorkoutDraft` (`:414-435`) runs the rule over the OUTPUT of `draftExerciseSets(exercise)`
     (the sets that carry something; blank `DraftSet()` rows are dropped first, as
     `zero_set_completion_behavioral_test.dart:65` requires), and UPPER
     bounds only: `reps` AND `weightKg` are each passed only when `> 0` (a weight-only set, `DraftSet(weightKg:
     40)`, is still written as today; a negative weight stays with the writer's floors and the existing `_badSet`
     text, which `workout_log_confirm_card_saved_signal_test.dart:531` pins as `set 1: 8 @ -5.0kg`), plus the
     count of those sets against 20. The type passed is the exercise's `loggingType` only when it is `timed` or
     `cardio`, else NULL (`_parseExercise`, `ai_coach_provider.dart:2369`, takes the model's string raw: an
     invented type such as "strength" must not skip the bounds). A set out of bounds makes the
     exercise a `failed` index (the existing path: no writer call, not retried automatically; each CONFIRM
     refuses again until the user edits the set in the pencil sheet). `_badSet`
     (`workout_log_confirm_card.dart:506`, which today `continue`s on any good set) gains a NEW branch BEFORE that `continue`. It and the submit loop
     both call ONE pure helper `draftBoundsError(exercise)` beside `draftExerciseSets` (the argument rule above
     lives there once); the branch appends its message to "set N: ..." and, since `_badSet` feeds `_summary`
     (`:542`), the card shows it before any CONFIRM (a card test covers it); N stays the index in `exercise.sets` (the rows the user sees, blanks included). More than 20
     sets has no single set to name and gets its own line with the rule's message. `draftEditSavePlan` is unchanged.
   - The writer `logExercise` keeps floors only (restore, edit and heal paths write through it).
3. Server. `_shared/log_set_bounds.ts` exports `logSetBoundsError` (the port, same name); `logSet.ts` imports it
   and applies it in an object-level `superRefine`, with the field-level `.max(100)` / `.max(500)` / `.max(20)`
   REMOVED (int, min and nonnegative stay), so the port is the only upper bound and one message reaches the model
   as `invalid_args` (`tool-loop.ts:553-571`). `zodToGemini.ts:54` and `null_as_absent.ts:34` unwrap `ZodEffects`
   and field `.min/.max` are not emitted, so the declaration and the frozen goldens are byte-identical. The server
   never knows the type: it always runs the null-type rule. No logSet description is edited. Fixture
   `_shared/testdata/log_set_bounds_fixture.json` (60 / 61 reps, 500 / 500.5 kg, 20 / 21 sets, null type with reps
   0, negative weight, bodyweight weight 0, reps 60 on `weighted_bodyweight`, a timed type with reps 90): a Deno
   test runs the null-type cases through `logSetTool.schema` and every case through the port; a Dart test runs
   every case through the app's `logSetBoundsError`.
4. Names. `lib/core/services/custom_exercise_rules.dart` gains `kCustomNameMax = 60` and a pure
   `customNameError(String raw, {required String what})` ("Exercise" / "Template": today's two wordings are kept;
   blank after `trim()`, or TRIMMED length above 60; Dart and JS both count UTF-16 units), used by
   `WorkoutRepository.createCustomExercise`, `createTemplate` (on the stem; its only caller is the coach's
   dispatcher), the create sheet, AND the Template Builder: `template_builder_screen.dart` `_saveTemplate` (`:383`,
   today `isEmpty` only) calls it and shows its message, and the name field gets `maxLength: 60` (a "0/60"
   counter appears). The builder also EDITS templates, and a coach-made row is stored as `<stem> - <day name>`
   (day name up to 40), so a stored name can exceed 60: the LENGTH check applies only to a create, or to an edit
   whose trimmed name differs from the TRIMMED `_originalName` (`:55-56`, stored raw; the builder shows the full
   stored name, so the comparison is on the same string; the precedent is `TemplateNames.blocksSave`, "an
   edit that keeps its name always saves"); the field's `maxLength: 60` is set only when the screen opens with no
   name or a name of at most 60 (Flutter would cut a longer initial name on the first keystroke). `maxLength`
   counts characters as shown while the rule counts UTF-16 units, so an emoji name can read under 60 and still be
   refused with the message. The blank check stays unconditional. So the app and the
   coach refuse the same NEW names. Stated changes: the builder no longer saves a new 61-character name; its blank
   message changes from 'Please enter a template name' (`:388`) to "Template name cannot be empty.". The port
   imports `dartTrim` from the module that defines it (`exercise_cues.ts`). Server port
   `_shared/custom_name_rules.ts` `customNameError` (over `dartTrim`), imported by BOTH tools (a field-level
   `superRefine` in place of `.min(3).max(60)`); the template's two `.trim()` calls become `dartTrim`. Fixture
   `_shared/testdata/custom_name_fixture.json` (1, 2, 60, 61 characters, 60 plus surrounding spaces, blank,
   spaces only, a U+0085 name built from a char code, never a literal: §4.9) read by one Deno and one Dart test.
   The `.describe` text of `createCustomExercise`'s `name` keeps "3-60 chars" in source and is swapped to
   "1-60 chars" only through a `PARITY_TOOL_TEXTS` / `PARITY_TOOL_OLD` pair (count 26 -> 27,
   `parity_text_rules_test.ts:227`); with the switch OFF the text says 3 while the rule accepts 1 (stated).
   `createCustomExercise_test.ts:43` and `createCustomTemplate_test.ts:60` (a 2-character name refused) are
   rewritten to blank names, with 1- and 2-character names accepted.
5. Media sentence. Both ICBF builders reuse the ONE existing opt-in (`opts.waterSizes`, whose doc comment becomes
   "the parity-text opt-in"; both production sites already pass the switch, so the source pins
   `water_sizes_test.ts:64` and `coach_write_claim_wiring_test.dart:134` are untouched). With it on, "cardio
   (time/distance)" becomes "cardio (minutes)" and the example on the line above (`:153`, `:197`) loses
   `,"distance_km":5`; each swap is an `*_OLD` / `*_NEW` constant pair beside `WATER_LINE_OLD`, and the tests
   assert each old string occurs exactly once in the base text (the swap helper is silent on a miss) (the draft saves minutes only). `water_sizes_test.ts:43` is split: the water swap, and the
   sentence swap. `kDraftLoggingTypes = {weight_reps, bodyweight_reps, timed, cardio}` beside `draftExerciseSets`
   has no production reader; it exists for the Dart test. A fixture of the four types; a Deno test that the ON
   sentence names each, no other, and no "distance"; a Dart test of the const against the same fixture.
6. The server's own, each an `own:` row citing this file with the reason written here. `createCustomExercise`
   categories (eight; the app's sheet `_categories` offers six and its writer accepts any, so the app refuses
   nothing the tool sends) and logging types (six; the writer accepts any). `createCustomTemplate` sets 1..10,
   exercises 1..15 per day, days 1..7 and day name 1..40: numbers only the server states, ceilings on what a model
   writes in one call; the Template Builder has no such ceiling. (The template NAME is not here: it is `pinned`,
   step 4.) `shortenWorkout` 10..120 minutes: the app's `/SHORTEN` chip is only a prompt and the dispatcher is the
   tool's sole caller.
7. Registry, all in the commit that closes OI-604 (T7): `tool:logSet` `pinned` (App
   `lib/features/train/services/log_exercise_logic.dart` `logSetBoundsError`, Port
   `supabase/functions/_shared/log_set_bounds.ts` `logSetBoundsError`, the fixture); one name row per tool,
   `pinned` (App `lib/core/services/custom_exercise_rules.dart` `customNameError`, Port
   `supabase/functions/_shared/custom_name_rules.ts` `customNameError`, the name fixture); the `own:` rows of step
   6 with `-` in App / Port / Fixture; `fn:ai-media-proxy` (row 173) `test:` citing the DART test, App
   `lib/features/ai_coach/services/conversational_log_handler.dart` `kDraftLoggingTypes`, Port `-`, Fixture the
   four-types JSON (a two-sided fixture must be some row's Fixture, T6). `lib/features/train/CLAUDE.md:81`
   updated; the closing commit also corrects the OI's own "Also (number-field 3c-1)" paragraph as it moves to
   `closed_issues.md`. Each name field keeps its `.describe` (applied on the inner string).

**Old builds.** The tool refuses 61..100 reps at once with the app's message; an old app's own doors keep what
they accepted. **Build order.** PR 2a: (1) the Dart rule, Train live and twin, edit sheet, `addSet` and its
buttons; (2) the server port, `logSet.ts`, fixture, the `tool:logSet` row. PR 2b: (3) coach sheet,
`_executeLogSet`, draft; (4) names incl. the builder; (5) the media sentence; (6) the other rows, docs, OI close. Fixtures and both symbol exports exist before step 6.
**Tests added beyond the fixtures.** Sheet: reps 61 and weight 501 disable confirm, reps 60 does not. Draft: a
600 kg set is a failed index with nothing written; the user edits it to 60 and the retry saves; a blank row plus
a good set still saves; a weight-only set still saves. Draft: an exercise typed "strength" with 600 kg is a failed index; a set of
8 at -5 kg keeps today's text. Builder: a new 61-character name is refused with the message; an edit of a stored
70-character name saves unchanged. `logSet_test.ts` is checked for any case at reps 61..100 expecting acceptance.
Plus buttons disabled at 20 rows.
**Mutation.** The server's port bound back to 100 reps; the weight check removed from the Dart rule; the draft
loop's check dropped; the draft fed `exercise.sets` instead of `draftExerciseSets`; the sheet given the row's
type instead of null; the builder's check removed; `dartTrim` back to `.trim()`; `addSet`'s cap removed.

## Unit G. OI-692: the app computes an age one way

**Writer / reader.** `ageYearsOn` (`lib/core/utils/diet_supplements_rule.dart:39-52`: strict date, birthday-aware,
null when negative or >= 120). Other computations: `ai_snapshot_builder.dart:832-842` `_calculateAge` (0 for a
missing dob, no plausibility; lands in `snapshot.profile.age`, read by `captain_manual.ts:436,671`),
`stat_snapshot_service.dart:413-423` `_ageFromDob` (cloud `user_stat_snapshots.age_years`),
`user_repository.dart:1205`, `profile_target_recompute.dart:119`, `nutrition_targets_resolver.dart:84`,
`plan_screen.dart:693`, `onboarding_provider.dart:462,864` (BMR / targets; fall back to 25).

**Fix.**
1. `ageYearsOn` moves to `lib/core/utils/age_years.dart`, re-exported from `diet_supplements_rule.dart` (its
   importers and the by-symbol SoT cite keep working). No fallback helper: each site keeps its own guard.
2. Snapshot: `'age': ?ageYearsOn(dob, <the IST date of nowWall()>)` (the other sites keep their own clock) (absent when unreadable; `captain_manual.ts:436,671` already
   read "absent = off"; no test expects `age: 0`). `docs/snapshot_contract.yaml:77` marks it optional. Stat
   snapshot (`stat_snapshot_service.dart:213,275,330`): `_ageFromDob` deleted, `ageYearsOn` used (null stays null;
   an implausible age is now null in the cloud column).
3. The six target computations replace ONLY the arithmetic with `ageYearsOn`, each keeping its present rule for
   "no usable age", measured by review #1:
   `lib/shared/repositories/user_repository.dart:1196-1210` and `lib/core/utils/nutrition_targets_resolver.dart:74-87`:
   null or <= 0 gives 25; `lib/features/onboarding/providers/onboarding_provider.dart:462,864`: null gives 25, 0
   stays 0; `lib/features/profile/services/profile_target_recompute.dart:112-122`: null or <= 0 returns null (the
   recompute is skipped); `lib/features/onboarding/screens/plan_screen.dart:686-697`: `widget.data['age']` when
   the dob is null, else 30; its `DateTime` dob branch (`:687-690`) is converted to `yyyy-MM-dd` before the call
   (or deleted if the build proves it dead: `:565` writes a String), and the shape is in the table test. The only behaviour change: a dob giving >= 120 years, or a shape the strict regex
   refuses, now takes the site's "no usable age" path. The shapes the app writes (`yyyy-MM-dd`,
   `toIso8601String()` with or without `Z`) all pass the regex (`diet_supplements_rule.dart:32`). A table test
   runs every site's rule over: those shapes, a dob under a year old (age 0), a future dob, a 130-year dob, null,
   and garbage, with today's result as the expected value except the two stated changes.
4. Tests: `test/contracts/age_years_one_rule_test.dart`: a source check, comments stripped (`body_composition_stats.dart:4` quotes the old
   arithmetic in a comment), that no file under `lib/` except `age_years.dart` holds `.year - ` beside a dob (the date-picker bounds in `age_floor.dart`, `identity_screen`,
   `edit_profile_screen`, and `plan_screen.dart:512` build a date FROM an age and are listed by name); a
   behavioural test that the built snapshot's `profile.age` equals `ageYearsOn` for a table of dobs and is absent
   for a missing one; `server_text_snapshot_paths_test.dart` kept green (its fixture has a dob).
5. Registry row `fn:ai-proxy` age: `test:` naming App `lib/core/utils/age_years.dart` `ageYearsOn` (the
   behavioural test holds that word). No server port: the server states no age of its
   own.

**Old builds.** App-only; ships with the next APK. **Mutation.** `_calculateAge` restored at the snapshot: source
check and the absent-age case redden.

## Cross-cutting

- PR 1: D, C, A, B, then G; a unit's tests are green before the next starts. PR 2: F. PR 3: E. Each PR runs the
  full pipeline (CI, B-pass, record, deploy); the closure ledger is written when the seventh item is terminal.
- Per unit: diagnose doc (`docs/diagnoses/2026-12-17-<slug>-c3e<oi>.md`, ids grepped for collisions first),
  registry row and OI closure in the same commit (registry test T7), SoT cites remapped after the last edit.
- Kill switches: text changes ride the existing parity switch; E rides `disable_queued_line_settle`; F's app
  bounds and G have no switch (input validation and a refactor; not payment / sync / auth / prompt paths).
- Gate loop before each review dispatch: `flutter analyze --no-fatal-infos`, `deno check` of every touched
  function and test, the pre-commit gates, then CI through `land_pr.sh <pr> --ci-only`.
- B-pass by an independent seat before each merge; plan-review records `docs/plan-reviews/coach-one-rule-b3.md`,
  `coach-one-rule-b3f.md`, `coach-one-rule-b3e.md`.
- Size: see the header. Three PRs, one batch; nothing leaves the batch.
