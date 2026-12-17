# Coach one-rule, Batch 3: coach texts, write-tool limits, rank names and age vs the app's rules

Plan v3 (review #1: 10 P1, 5 P2; review #2: 4 P1, 11 P2; all taken). Review #2's verdict on the whole plan was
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

## Unit E. OI-664: the other prescribed lines settle too, or say why not

**Writer / reader.** `lib/features/ai_coach/services/queued_line_settlement.dart` `settledReplyText` renders the
six `queuedApplyLines` as a settled word from the linked card's fact (`intentFactOf`). Not covered:
(a) "Queued. Tap CONFIRM to log it." and (b) "Queued. It logs in 5 seconds unless you tap SKIP."
(`write_claim_detector.ts` `QUEUED_LINES` `confirm` / `skip`; legacy tag cards: `PendingLogAction` and the
workout draft, in memory, removed after they settle, no link to the reply row);
(c) "Confirm below and it's done." (`day_swap_routing.ts:~50`, served only with the write-claim rule off; the
day-swap card is a typed intent already linked through `tool_intents`);
(d) "Tap Complete workout on the tile below to finish today." (`completion_tile_routing.ts:43-44`, hard-copied in
`tools/workout/requestCompletionTile.ts:42`; the tile's state is `coachBox['completion_prompt_<IST date>']` with
`resolved_at`, not linked to a reply) and its sibling `COMPLETION_TILE_FC2_AUTO_TEXT` (`:64`).

**PR 3 of this batch** (branch `coach-one-rule-b3e`), with its own two review rounds on this section. Review #2's
design finding, taken: the fresh window is `kToolIntentTtl`, one hour (`tool_intent.dart:54`,
`queued_line_settlement.dart:546-549`), so grace may cover ONLY "no card or tile row exists yet". A settled,
dismissed or resolved signal flips the sentence at once. Because a settled tag card is removed from the provider,
the notifier keeps an in-memory set of `coachKey`s that have had a card (a tombstone, never stored); the tile's
`resolved_at` is on its row. The path is `lib/features/ai_coach/screens/ai_coach/chat_area.dart`.

**Fix.**
1. Three new lists beside `queuedApplyLines`, which is NOT widened (`queued_line_sentences_parity_test.dart:39-40`
   asserts it equals the server's `apply_*` / `fc2` set): `dayCardLines` (c), `tileLines` (d), `tagLines` (a, b).
   The pre-filter `_mayHoldQueuedLine` is widened to the union of the families' marker words. `settledReplyText`
   gains optional named arguments for the two new fact sources; its callers and the rules test compile unchanged.
2. (c): a linked-card line: same facts and words as the APPLY lines (the day-swap card is a typed intent already
   linked through `tool_intents`).
3. (d): fact from the tile row. Candidate rows: `completion_prompt_<reply's IST day>` and the next day's (a reply
   at 23:59 whose tile is written after midnight). The reply's tile is the candidate whose `created_at` is at or
   after the reply's time (`reshow` restamps it, which keeps this true). Open row found: the sentence stays.
   Otherwise (resolved, none, or its day is past): `That tile is closed.`, except inside the existing fresh-reply
   grace window (`repliedAt`), where the sentence stays. No word about how it ended: the row does not record
   completed versus dismissed, and "none" also covers a tile that was never shown because the day was not part
   logged; both stated in the nested `CLAUDE.md` row. A pure `tileFactOf(rows, repliedAt, now)` holds the rule.
   Server: `requestCompletionTile.ts:42` imports `COMPLETION_TILE_REPLY_LINE` (the second copy goes).
4. (a)/(b): `addActions` (call sites `ai_coach_provider.dart:828,1171,1265`, where `coachKey` is in hand) stores
   the reply's `coachKey` on each `PendingLogAction` and on the workout draft. The sentence stays while an
   unsettled card of that reply exists, read from the UNFILTERED list (`chat_area.dart:25-27` filters dismissed
   cards; the settler watches the raw provider so a settle rebuilds the bubble), or while the reply is inside the
   grace window: the cards are added only after two awaits that follow the reply's first frame
   (`:1150-1171,:1245-1265`). Otherwise `That card is closed.` Nothing durable is added: after a restart the list
   is empty and the sentence reads closed. "Closed" also covers a card that was never made (a water tag above 5000
   ml, a draft covered by a typed `log_set`). Why no outcome word: a tag card leaves no record tied to the reply,
   and adding one means a new stored field on every legacy log; stated in the diagnose doc and the nested
   `CLAUDE.md` row.
5. Parity: the parity test additionally reads `confirm` / `skip` from `QUEUED_LINES`, the no-rule day-swap sentence
   (`day_swap_routing.ts:51`), and both tile texts, and asserts each equals its own Dart list. A Deno test asserts
   `requestCompletionTile.ts` holds no second literal.
6. Behavioural tests in `queued_line_settlement_rules_test.dart`: per family, live -> kept; settled -> replaced;
   fresh reply with no card yet -> kept; the 23:59 tile case; kill switch `disable_queued_line_settle` -> stored
   text. The stored text is never rewritten.
7. Docs: `lib/features/ai_coach/CLAUDE.md` row `coach_queued_line_settlement`; SoT registry entry updated.

**Old builds.** Client-only except the de-duplicated server constant (same bytes).
**Mutation.** Each family's fact rule inverted in turn; each list emptied in turn; the pre-filter restored to
"apply" only: the (c)/(d)/(a) tests redden respectively.

## Unit F. OI-604: one set of limits for logging and creating, coach and app

**PR 2 of this batch** (branch `coach-one-rule-b3f`). The text below is v2 plus review #2's findings, which this
section's own review rounds start from:
- The tag draft is parsed in `ai_coach_provider.dart:2366-2399` and saved by `draftExerciseSets`
  (`conversational_log_handler.dart:268-286`); `draftEditSavePlan` runs only on an edit. The bound goes in the
  card's `_badSet` (`workout_log_confirm_card.dart:500`, shown as "set N: ...") and in `submitWorkoutDraft`.
- `exercise_card.dart:938-975` `_validateSetInputs` is the flag-off twin of `validateSetInputs`, its messages
  pinned verbatim by a parity test (`log_exercise_logic.dart:88`): it gets the same bound, with
  `rep_input_validation_test.dart`.
- Where 500 kg applies per type: `weight_reps` (lifted weight) and `weighted_bodyweight` (added load); never
  `distance` / `cardio` / `timed`. `_executeLogSet` has only the exercise name: it resolves the logging type from
  the library the way the writer does.
- `kDraftLoggingTypes` sits beside `draftExerciseSets`; it saves weight_reps, bodyweight_reps, weighted_bodyweight,
  timed and cardio (a non-cardio `distance` set loses its distance), so the media sentence names those five.
- Name bounds have no app symbol (inline in `workout_repository.dart:1357-1365,1713-1725`): add a Dart const and a
  pure name check the repository calls. Registry row 76 splits into names, categories, logging types; the two
  logging types the create sheet does not offer get an `own:` reason like the categories.
- Parity row count: +2 (`logSet` reps, `createCustomExercise` name) on top of PR 1's 26.

**Writer / reader (measured).** `logSet.ts:8-14`: weight 0..500, reps 1..100, sets 1..20. App: reps 1..60 on
Train (`log_exercise_logic.dart:85-86,110`, `kLogRepsMax`) and in the edit sheet on a changed box; no weight
bound; no set-count bound; the coach's Log workout sheet (`log_workout_sheet.dart:49`) checks only that reps parse;
the dispatcher `_executeLogSet` (`tool_dispatcher.dart:377-390`) checks only nulls. So the coach accepts 61..100
reps that Train refuses, and refuses 501 kg that Train accepts. `createCustomExercise.ts:5`: name min 3 (app: 1
after trim; max 60 both). `createCustomTemplate.ts:35`: name min 3 (app 1), `:54,:59` JS `.trim()` where the app
uses Dart `trim()` (they differ on U+0085; `dartTrim` is exported from `_shared/exercise_cues.ts:44`). Media
prompt (`write_claim_prompt.ts:185-186`) names 4 logging types of the app's 6. `shortenWorkout.ts:6`: 10..120
minutes (app: no bound).

**Fix (recommended option for the numbers).**
1. App rule: `lib/features/train/services/log_exercise_logic.dart` gains `kLogWeightMaxKg = 500` and
   `kLogSetsMax = 20` beside `kLogRepsMax = 60`, and one pure check `logSetBoundsError({weightKg, reps, sets,
   loggingType})` returning a message or null. Used by: `validateSetInputs` (Train: weight above 500 refused, same
   style as the reps ceiling), the edit sheet (on a changed box only, like reps today: a stored row above the
   bound stays editable), the coach's Log workout sheet (reps 1..60, weight, sets), and `_executeLogSet` before it
   writes (a refused intent fails with the message; nothing is written), and the legacy `confirm_workout_log`
   draft's save (`draftEditSavePlan`, the media tag path: the board item's `fn:ai-media-proxy` surface). The
   writer keeps its own floor checks. Nothing existing reddens: no test logs 61..100 reps or above 500 kg through
   these paths (review #1; `edit_log_number_boxes_behavioral_test.dart` already pins reps above 60 refused).
2. Server: `_shared/log_set_bounds.ts` (`LOG_REPS_MIN/MAX`, `LOG_WEIGHT_MAX_KG`, `LOG_SETS_MAX`); `logSet.ts`
   builds its zod schema from them (reps max 100 -> 60). The model is told: the reps description becomes
   "Repetitions per set (1-60)." through a `PARITY_TOOL_TEXTS` / `PARITY_TOOL_OLD` row (descriptions are
   golden-pinned; `zodToGemini` emits no min / max, so the bound alone is invisible to the model and the goldens). Fixture `log_set_bounds_fixture.json` with boundary cases
   (60 ok, 61 refused, 500 ok, 500.5 refused, 20 / 21 sets, 0 reps, bodyweight weight 0); Deno test runs the
   schema, Dart test runs `logSetBoundsError`.
3. Names: both tools replace `z.string().min(3).max(60)` with a refine on the `dartTrim`med value: length 1..60
   (a bare `.min(1)` would accept whitespace). `createCustomExercise`'s name description says "3-60 chars" and is
   in the frozen goldens: it becomes "1-60 chars" through a parity row pair. The template's two `.trim()` calls
   become `dartTrim`. Build step: read `TemplateNames` to confirm the app's 60 cap is on the stem, not on
   `<name> - <dayName>`, and port whichever it is. The existing `custom_exercise_bounds_parity_test.dart` and its
   fixture gain name min / max and a U+0085 case (built from a char code, never a literal: §4.9); a template-name
   fixture case is read by a Deno test and a Dart test of `createTemplate`'s own check.
4. Logging types in the media prompt (`write_claim_prompt.ts:143,186` name 4; `createCustomExercise`'s enum
   already holds 6 and is not changed). The sentence must name exactly what the `confirm_workout_log` draft can
   save. Build step: read the draft path (`workout_log_confirm_card.dart:516-570`, `draftEditSavePlan`) and write
   its handled types as one public Dart const set there (`kDraftLoggingTypes`). If it handles the four named, the
   sentence is already right and the row becomes `test:` (a fixture of the set, a Deno test that the sentence
   names each and no other, a Dart test of the const). If it handles more, the sentence names them behind the
   `waterSizes`-style opt-in of Unit A. Never name a type the draft cannot save.
5. Kept as the server's own, with the reason written in each registry row (`own:`): `createCustomExercise`
   categories (the tool offers the library's eight; the app's sheet offers six of them and the writer accepts any:
   nothing the app refuses), `createCustomTemplate` sets 1..10 / exercises 1..15 per day / days 1..7 and
   `shortenWorkout` 10..120 minutes (ceilings on what a model may write in one call; the app's screens have no
   such ceiling because a person adds rows one at a time). Review should challenge any of these that a user could
   hit as "the coach refused what the app let me do" in normal use.
6. Any media prompt text change rides the Unit A opt-in (frozen goldens untouched).
7. Docs: `lib/features/train/CLAUDE.md:81` (bounds row), registry rows 75, 76, 78, 79, 173.

**Old builds.** Server stricter on reps at once (61..100 refused by the tool with the app's message); an old app's
coach sheet still accepts what it accepted. **Mutation.** `LOG_REPS_MAX` 60 -> 100; `kLogWeightMaxKg` removed
from `logSetBoundsError`; `dartTrim` -> `.trim()`: each reddens its fixture case.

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
