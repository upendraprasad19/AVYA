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

**PR 3 of this batch** (branch `coach-one-rule-b3e`). Section v2: the whole-plan reviews and this section's own
review #1 (1 P0, 11 P1, all taken) are folded in; review #2 runs on this text. Client-only: no Edge Function bytes
change, no deploy.

**Writer / reader.** `lib/features/ai_coach/services/queued_line_settlement.dart` `settledReplyText` renders the
six `queuedApplyLines` as a settled word from the linked card's fact (`intentFactOf`). Not covered:
(a) "Queued. Tap CONFIRM to log it." and (b) "Queued. It logs in 5 seconds unless you tap SKIP."
(`write_claim_detector.ts` `QUEUED_LINES` `confirm` / `skip`, still prescribed by `write_claim_prompt.ts:67,69`;
legacy tag cards: `PendingLogAction` and the workout draft, in memory, removed after they settle, no link to the
reply); (c) "Confirm below and it's done." (`day_swap_routing.ts:51`, served only with the write-claim rule off;
the day-swap card is a typed intent already linked through `tool_intents`); (d) "Tap Complete workout on the tile
below to finish today." (`completion_tile_routing.ts` `COMPLETION_TILE_REPLY_LINE`) and its sibling
`COMPLETION_TILE_FC2_AUTO_TEXT`; the tile's state is `coachBox['completion_prompt_<IST date>']`
(`completion_prompt_store.dart`: `created_at`, restamped by `reshow`, and `resolved_at`), not linked to a reply.
All four are built; none is closed as "not needed" (the cost would be a saved water card still reading "It logs in
5 seconds unless you tap SKIP.").

**Fix.**
1. Families. `QueuedSpan` gains `family` (apply, dayCard, tag, tile; default apply) and `settleQueuedLines`
   settles each span by its OWN family (today one word is applied to all spans, `:440-453`; a reply can hold an
   apply sentence and a tag sentence). Three new exact-needle lists beside `queuedApplyLines`, which stays at six
   (`queued_line_sentences_parity_test.dart:39-40`): `dayCardLines`, `tagLines`, `tileLines`. No lead-in rule for
   the new lists (the apply lead-in `queued. tap apply` is not a prefix of any of them, and the two tile needles end
   differently). The pre-filter `_mayHoldQueuedLine` (`:589`) accepts the single lower-case words `apply`,
   `confirm`, `skip`, `tile`. The kill switch `disable_queued_line_settle` is read after the spans are found
   (`:542`) and so returns the stored text for every family. The file header and the comment at `:34-38` ("tag
   lines are NOT covered") are rewritten.
2. Words. apply and dayCard: the existing words from the linked cards' facts. tag: the existing neutral
   `kQueuedSettledNoCard` ("That card is no longer open.") for every end state (logged, skipped, expired, never
   made, app restarted): an in-memory `Logged.` would turn neutral after a restart, so it is not used. tile: a new
   `That tile is no longer open.` for every end state (the row does not record how it ended, and "no longer open"
   is also true of a tile that was never shown).
3. (c) day swap: `dayCardLines = ["Confirm below and it's done."]`, same facts as APPLY through the existing link.
4. (a)/(b) tag cards. The reply bubble carries no key today (`ai_coach_provider.dart:1139-1146`; the restore path
   `:352-359`), so:
   - `ChatMessage` gains `replyKey` (the turn's Hive key), set at the three live reply sites and in
     `ChatHistoryNotifier.build` (`entry.key`). NOT `coachKey`: `chat_area.dart:150` derives `isSavingMedia` from
     it and would spin on the reply.
   - The cards stay where they are created (moving `addActions` before the two awaits would start the 5 s
     auto-save before the reply is stored and leave cards behind on a throw). Instead a small
     `Notifier<Set<String>>` (`coachTagExpectedProvider`, cleared on an auth change like its neighbours, at most 50
     keys) holds "a card is expected for this reply": the key is added right after `_registerQueuedIntents`, before
     `replaceLastMessage`, only when `aiResponse.actions.isNotEmpty`, and removed in a `finally` after
     `addActions` on every exit. No time grace.
   - `PendingLogAction` gains an optional `replyKey`; `addActions(..., {String? replyKey})` stores it.
     `WorkoutDraft` gains `replyKey` and the notifier a `_heldReplyKey` beside `_heldDraftData`
     (`setDraft(data, {replyKey})`, `:2210`).
   - A tag sentence of reply K is LIVE when: K is expected; or a card in the UNFILTERED
     `pendingLogActionsProvider` (not the filtered list of `chat_area.dart:25-27`) has `replyKey == K` and is
     neither logged nor dismissed; or the workout draft has `replyKey == K` and is not saved (a failed card stays
     on screen with Retry, so it is live); or the held draft's key is K; or any typed card linked to the reply is
     live (`IntentFact.live`: a legacy card suppressed by `TypedLogCoverage` beside a live typed card must not read
     closed). Otherwise it reads the neutral word. Nothing durable is added; after a restart every tag sentence
     reads the neutral word.
   - `settledReplyText` gains ONE optional named argument (the tag fact); `chat_area.dart` computes it from the
     three providers. Its ~12 callers compile unchanged.
5. (d) tile. A pure `tileFactOf(rows, replyAt, now)`: candidates are `completion_prompt_<reply's IST day>` and
   the next day's (a reply at 23:59 whose tile is written after midnight). The reply's tile is a candidate with
   `created_at >= replyAt` (a `reshow` restamps it; an OLD resolved row from earlier that day fails the test and
   cannot flash "no longer open" before the reshow write). Live: such a row, unresolved, dated IST today (the chat
   does not draw an unresolved tile of a past day, `:225-229`). No such row: live for 2 minutes after `replyAt`
   (the tile row is written after the bubble is built; a tile-specific grace, NOT the 1 h `kToolIntentTtl`),
   then the neutral tile word; a row that appears later flips the sentence back on the next rebuild. `replyAt` is
   the bubble's own timestamp (live: the reply time; rebuilt: the turn's key time + 1 s, `:335,:364`; both are
   earlier than the tile write). Stated residue: a reply whose turn wrote no tile keeps its line while a LATER
   reply's tile is open (the tile is then really below); a tile completed from Train refreshes with the next chat
   rebuild, as the tile card itself does.
6. Server: nothing changes. `requestCompletionTile.ts:42` keeps its literal (its header says it imports only zod
   and `types.ts`); a Deno assertion is added that the tool's queued note ends with `COMPLETION_TILE_REPLY_LINE`
   (if none exists), so the second copy cannot drift.
7. Parity (`queued_line_sentences_parity_test.dart`): the regex at `:30` also reads `confirm` / `skip` into
   `tagLines`; the day-swap FIRST literal (the `.replace(` argument, `:44-45` reads only the replacement) equals
   `dayCardLines`; both tile constants equal `tileLines`; "a model reply holding each server sentence is matched"
   runs for every family; the header is corrected.
8. Tests (`queued_line_settlement_rules_test.dart` and a provider-level test): the case at `:81-93` that lists the
   CONFIRM and SKIP sentences as unchanged moves to the tag tests. New: tag live -> logged / skipped -> neutral at
   once (the unfiltered read); first frame with an expected key and no card -> kept; a throwing
   `updateInteractionWithResponse` -> the `finally` closes it; held draft kept, replaced held draft closed; typed
   live + suppressed tag kept, typed settled + no tag card closed; day swap live / applied / dismissed / unlinked;
   tile open, resolved, old resolved row inside and past the 2 minutes, the 23:59 case, an unresolved row of a past
   day, the reshow flip-back; the kill switch per family; a reply with an apply AND a tag sentence.
9. Docs: `lib/features/ai_coach/CLAUDE.md` row `coach_queued_line_settlement`; SoT registry; diagnose doc.

**Build order.** (1) families, lists, pre-filter, words: pure, with the rules and parity tests; (2) day swap, then
the tile; (3) the tag plumbing (`replyKey`, the expected set, `addActions` / `setDraft`, the `finally`s), as its own
commit inside the PR.
**Mutation.** Each family's fact rule inverted; each list emptied; the pre-filter back to `apply` only; the
`finally` removal dropped; the early expected add dropped; `>=` to `>` in the tile rule. Each confirmed applied
(`grep -c`) before the red is read.

## Unit F. OI-604: one set of limits for logging and creating, coach and app

**PR 2 of this batch** (branch `coach-one-rule-b3f`). Section v2: the whole-plan reviews and this section's own
review #1 (6 P1, 4 P2, all taken) are folded in; review #2 runs on this text.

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
   returning a message or null. Weight above 500 is refused for `weight_reps`, `weighted_bodyweight` and a null
   type; reps outside 1..60 for the rep-counting types (`_repsCeilingTypes`) and a null type; sets above 20
   whenever a count is given. `repsAboveCeiling` stays (the edit sheet and its test use it), implemented from the
   same constants.
2. Doors.
   - Train live card: `validateSetInputs` calls the rule in its `weight_reps` / `weighted_bodyweight` cases
     (`SetFailureKind.outOfRange`, the existing "fix weight" label). `addSet` (`train_provider.dart:2332`) stops at
     `kLogSetsMax` rows.
   - The flag-off twin `lib/features/train/screens/active_workout/exercise_card.dart` `_validateSetInputs` (`:938`;
     reachable only with the debug kill switch `enable_log_exercise_button` false) calls the same rule;
     `test/contracts/rep_input_validation_test.dart` gains the weight literal.
   - Edit sheet: `editSheetUpdatesFor` (`edit_workout_log_sheet.dart:1094-1160`) checks weight on a CHANGED box
     only, with a new code beside `kRepsAboveMaxCode`; the aggregate path stays unchecked (the "Total Reps 120"
     case); no set-count check (a stored row above a bound stays editable).
   - Coach Log workout sheet: `isComplete` uses the rule, so confirm is blocked and the reason shown.
   - `_executeLogSet`: the rule with a NULL type before the write (it has only a name; the writer's private
     resolver reads one box, the dispatcher's another, and copying either would be a second rule);
     `ToolExecutionResult.failure(message)`, nothing written. Stated change: a timed exercise sent with reps above
     60 is refused, where the writer used to drop the reps.
   - Tag draft: the submit loop of `submitWorkoutDraft` (`:414-435`) refuses an exercise with a set out of bounds
     as a `failed` index (the existing retry path), and `_badSet` (`workout_log_confirm_card.dart:506`) names the
     first such set ("set N: ..."). `draftEditSavePlan` is unchanged.
   - The writer `logExercise` keeps floors only (restore, edit and heal paths write through it; the cloud allows
     reps to 10000).
3. Server. `_shared/log_set_bounds.ts` exports `logSetBoundsError` (the port, same name); `logSet.ts` imports it
   and applies it in a `superRefine`, so the refusal reaches the model as `invalid_args` with the message
   ("reps must be 1-60 per set", via `tool-loop.ts:553-571`). No logSet description is edited (the weight text
   already says "Cap 500kg"; the reps text is in the frozen goldens). Fixture
   `_shared/testdata/log_set_bounds_fixture.json` (60 / 61 reps, 500 / 500.5 kg, 20 / 21 sets, 0 reps, bodyweight
   weight 0, a null type, a timed type): a Deno test runs it through `logSetTool.schema`, a Dart test through the
   app's `logSetBoundsError`.
4. Names. `lib/core/services/custom_exercise_rules.dart` gains `kCustomNameMax = 60` and a pure
   `customNameError(String)` (blank after `trim()`, or longer than 60), used by
   `WorkoutRepository.createCustomExercise`, `createTemplate` (on the stem) and the create sheet. Server port
   `_shared/custom_name_rules.ts` `customNameError` (over `dartTrim`), imported by BOTH tools (`superRefine` in
   place of `.min(3).max(60)`); the template's two `.trim()` calls become `dartTrim`. Fixture
   `_shared/testdata/custom_name_fixture.json` (1, 2, 60, 61 characters, blank, spaces only, a U+0085 name built
   from a char code, never a literal: §4.9) read by a Deno and a Dart test. `createCustomExercise`'s name
   description "3-60 chars" becomes "1-60 chars" through a `PARITY_TOOL_TEXTS` / `PARITY_TOOL_OLD` pair (frozen
   goldens; row count 26 -> 27). `createCustomExercise_test.ts:43` and `createCustomTemplate_test.ts:60` (a
   2-character name refused) are rewritten to blank names, with 1- and 2-character names accepted.
5. Media sentence. `kDraftLoggingTypes = {weight_reps, bodyweight_reps, timed, cardio}` beside
   `draftExerciseSets` (the four the model is offered; `weighted_bodyweight` saves like `weight_reps` and
   `distance` is not offered). The sentence's "cardio (time/distance)" becomes "cardio (minutes)" behind a new
   builder opt-in passed from the parity text switch (the `waterSizes` pattern; frozen goldens untouched). A
   fixture of the four types; a Deno test that the sentence names each and no other and no "distance"; a Dart
   test of the const.
6. The server's own, each an `own:` row whose reason is written here: `createCustomExercise` categories (eight;
   the app's sheet offers six of them and its writer accepts any: the app refuses nothing the tool sends) and
   logging types (six; the sheet offers four; same); `createCustomTemplate` sets 1..10, exercises 1..15 per day,
   days 1..7, day name 1..40 and a 60-character name stem (ceilings on what a model writes in one call; the
   Template Builder has none, so a person can save 16 exercises or a 61-character name that the coach refuses: a
   stated, founder-visible difference); `shortenWorkout` 10..120 minutes (the app has no screen for it; the
   dispatcher is its only caller). Surfaces named for the registry test: `tool:createCustomExercise`,
   `tool:createCustomTemplate`, `tool:shortenWorkout`.
7. Registry: `tool:logSet` `pinned` (App `log_exercise_logic.dart` `logSetBoundsError`, Port
   `_shared/log_set_bounds.ts` `logSetBoundsError`, the fixture); row 76 becomes names `pinned`
   (`customNameError` both sides, the name fixture), categories `own:`, logging types `own:`; row 78 becomes name
   `pinned` and ceilings `own:`; row 79 `own:`; row 173 `test:` naming `kDraftLoggingTypes`. OI-604 closed in the
   same commit (T7). `lib/features/train/CLAUDE.md:81` updated.

**Old builds.** The tool refuses 61..100 reps at once with the app's message; an old app's own doors keep what
they accepted. **Build order.** (1) the Dart rule, Train live and twin, edit sheet, `addSet`; (2) the server port,
`logSet.ts`, fixture; (3) coach sheet, `_executeLogSet`, draft; (4) names; (5) the media sentence; (6) registry,
docs, OI close. Step 4 is independent and leaves first if this section's review #2 finds new material in it.
**Mutation.** The server's reps max back to 100; the weight check removed from the Dart rule; the draft loop's
check dropped (its own behavioural test: a 600 kg draft is a failed index, nothing written); `dartTrim` back to
`.trim()`; `addSet`'s cap removed.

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
