# Coach unit 2: answers as buttons in the chat

Founder, 2027-01-01: approved pictures (artifact AgM2gyn3cn6CEgSgM1iRGe: proposals are chat messages with "Aye, swap it" and "Not now") and said "let's get on with our work". Parent: `coach-calm-chat.md`. Tier L, account. Execution mode: inline. **No server change, no migration, no deploy, nothing new stored.**

## The idea

The server goes on writing "Queued. Tap APPLY to log it.", and the app goes on settling that sentence AFTER the tap ("Applied."), unchanged. New is one pure step at the very end of `coachBubbleText`: the NAME of a button in a coach's sentence becomes the name the button has now. Nothing else in the sentence is touched, so no advice in it can be lost (review round 1, P1-1: an earlier draft replaced the whole live sentence, and with it a doctor's line the model had put into it). Old replies, older apps, the replayed history and the server's claim detector stay as they are.

One rule carries everything: **every yes button begins with "Aye", every no button is "Not now"** (the one exception: the workout draft, see 5). Then any sentence that names a button can be made true by words alone.

## What changes

1. **New `services/coach_ask.dart`** (pure): `coachAskOf(type)` gives the question and the yes words; no is `kCoachNo = 'Not now'`.

| Intent type | Question | Yes |
|---|---|---|
| `log_set`, `log_meal_by_text` | Log it? | Aye, log it |
| `swap_exercise` | Swap it? | Aye, swap it |
| `swap_workout_days` | Swap them? | Aye, swap them |
| `shorten_workout` | Shorten it? | Aye, shorten it |
| `create_custom_exercise` | Add this exercise? | Aye, add it |
| the 7 `destructive` types | Shall I make this change? You see all of it first. | Aye, show me |
| anything else | Shall I? | Aye, do it |

   On the sheet itself (today "Confirm" / "Cancel"): injury "Aye, change it", `reschedule_week` "Aye, move them", hotel "Aye, use it", `regenerate_plan_block` "Aye, rebuild it", `switch_goal` "Aye, change it", `create_custom_template` "Aye, save it", `schedule_template` "Aye, schedule it"; no: "Not now".

2. **New `widgets/coach_ask_bubble.dart`**: the coach's own bubble (fill `cardTop`, corners 2/6, left, the width rule of `ChatBubble`, which moves to one shared function), a child, the question, and the two buttons in a `Wrap` (yes: gold, no: outline; at least 44 dp through `ConstrainedBox`, never a fixed height: `fixed_height_button_guard_test`; large text puts them under each other). `busy` shows the spinner in yes and turns both off, as today. Buttons are real buttons for a screen reader.

3. **`ToolConfirmCard`** draws its content in it: no icon, no capitals title. Content, previews, `_confirm`, `_retry` and the order of writes stay. **The destructive tile** (`destructive_intent.dart`) likewise; yes opens the same sheet; its line "Tap APPLY to review and confirm changes." goes. **`ToolConfirmSheet`**: button words only. **One "no" for all three doors:** today only `ToolConfirmCard._skip` stores the dismissed marker; the tile and the sheet call the bare `reject`. The marker moves INTO `PendingToolIntentsNotifier.reject`: written when the intent's status is pending, confirming or failed (as `_skip` does today, also for a card past its hour; never for an executing one: the filter would hide its failure), synchronously before the status changes, in a try/catch (tests call `reject` without Hive); the action log and the outbox stay under `isActionable`. `_skip` loses its own put. So after a restart a refused plan change also reads "Dismissed." and not "Not applied.". Behaviour change, wanted.

4. **After the tap, one quiet line** in place of the coloured boxes: a check and `executedLine` (the line exists); "Applied in part: ..." keeps its amber and its 30 minutes; not now: "Left as it was."; expired: "Too old now. Ask me again." (the same words in `ToolConfirmCard` and in `IntentTerminalPill`, which today say "Skipped: TITLE" and "Dismissed: preview"; `_titleForType` and `_iconForType` go); failed keeps its red text and Retry. `filterVisibleIntents`, the TTLs and `IntentTerminalPill.shows` stay.

5. **The two older cards**: `LogConfirmCard` (water, weight, sleep, measurement: saves by itself after 5 s) gets the bubble. It saves by itself, so it ASKS nothing: the line reads "Logging this in N s", the buttons "Aye, log it now" and "Not now"; the tap and the timer go through the same one-write guard as today; the food card does not save by itself, so it asks "Log it?" with "Aye, log it" and "Not now", its keys (`coach_food_card_confirm`, `coach_food_card_skip`) kept; past its hour: "Too old now. Ask me again." with "Not now" alone. `WorkoutLogConfirmCard`: same bubble, "CONFIRM · LOG WORKOUT" becomes "Aye, log it"; its "DISCARD" becomes "Discard", NOT "Not now": it throws away sets the user may have edited. Its second question, the tap guards, the held card stay. `wardroom_copy.dart`: the two lines "tap CONFIRM to retry" say "tap Aye to try again"; "Confirm or discard this one first." says "Log or discard this one first."; the semantics labels follow the button words.

6. **`coachButtonWords(text)`**, pure, in `coach_ask.dart`, called last in `coachBubbleText`, for coach messages only, also with the settle switch off. The stored text and the replayed history stay raw. A word is renamed ONLY inside a tap phrase, never because of other words in its sentence (round 2, P1: "Do NOT SKIP your warm-up, use a light weight." must stay as it is):

```dart
const _mark = '["\'“”‘’*_`]*';
const _caps = r'APPLY(?:\s+or\s+|\s*/\s*)CONFIRM|APPLY|CONFIRM|SKIP|DISMISS|DISCARD';
const _on = '\\s+(?:on\\s+)?(?:the\\s+)?$_mark';
// 1. capitals, after any tap verb: "Tap APPLY", "hit the **SKIP**"
final _capsAfterVerb = RegExp('\\b((?:[Tt]ap(?:s|ped|ping)?|[Pp]ress(?:es|ed|ing)?'
    '|[Hh]it(?:s|ting)?|[Cc]lick(?:s|ed|ing)?|[Cc]hoos(?:e|ing)'
    '|[Ss]elect(?:s|ed|ing)?)$_on)($_caps)\\b');
// 2. "Tap Apply", "tap confirm to ...": only tap and press, and only when the
// name ends the phrase ("Select skip rope", "click apply sunscreen" stay)
final _wordAfterTap = RegExp('\\b((?:[Tt]ap(?:s|ped|ping)?|[Pp]ress(?:es|ed|ing)?)$_on)'
    '([Aa]pply|[Cc]onfirm|[Ss]kip|[Dd]ismiss|[Dd]iscard)'
    '(?=$_mark(?:[.,;:!?)]|\\s*\$|\\s+(?:to|or|and|below|above|now|again|button)\\b))');
// 3. "the APPLY button", "APPLY dabao", "APPLY par tap karo"
final _capsFirst = RegExp('\\b($_caps)($_mark\\s+'
    '(?:button|dab\\w*|(?:par|pe|ko)\\s+(?:tap|click|press|dab)\\w*)\\b)');
```

   `apply`, `confirm`, `apply or confirm` become "Aye"; `skip`, `dismiss` "Not now"; `discard` "Discard". In the callback a match followed by a space and two capitals is left alone ("tap CONFIRM SIGN OUT", "tap APPLY CODE"). Marks round the word stay.
   "Queued." goes only right before the two sentences it introduces: `Queued[.!,]\s+(?=[Tt]ap )` and `Queued[.!,]\s+(?=It logs)`, and the "t" becomes "T". "**Queued.** Tap ..." keeps its word: still true. No regex lookbehind (Safari). Running it twice changes nothing.

7. **A sentence that is false today:** when a tag was dropped because a typed card covers it (`coachTagCoveredProvider`), the reply still says "It logs in 5 seconds unless you tap SKIP.", but that card waits for a tap. `coachTagLiveFor` is split: `coachTagLiveVia(...)` returns `expected | action | draft | covered | none` in today's order (so a real 5-second card of the same reply wins), `coachTagLiveFor` is `!= none`. In `coachBubbleText`, in this order: (a) `settledReplyText` as today; (b) only when via is `covered`: each tag span that holds the 5-second sentence becomes "Queued. Tap CONFIRM to log it." (found with `findQueuedSpans`, so markdown forms too); (c) `coachButtonWords`. Diagnose-doc.

Cards the app's own sheets make (`log_workout_sheet`, `swap_exercise_coach_sheet`) come as the same bubble at the end of the list, as their cards do today.

Not in this unit: `CompletionPromptCard` ("Complete workout" / "Log more"), the suggestion card of AS6b, `coach_suggested_actions.dart` (no signed-in user reaches it), the coach's opening line (unit 3).

## Nothing may get lost

| Today | After | Proof |
|---|---|---|
| APPLY writes once; a failure shows its reason and Retry | same methods | `tool_confirm_card_day_swap_test`, `coach_everyday_names_behavioral_test`, `dismiss_card_terminal_state_test` |
| DISMISS stores the marker, records the outcome | both, now from all three doors | `coach_card_outcome_writer_to_reader_test` and a new test that TAPS each door (`dismiss_card_terminal_state_test` writes the marker itself and proves nothing: rewritten) |
| meal rows, swap target "not in your library", day-swap allowance, log-set day note | same content in the bubble | their own tests |
| the 5-second save, its cancel, one write | same controller | `log_confirm_card_single_write_test` |
| workout draft: edit, bounds, held card guard, partly saved, discard the rest | same state, new skin | `workout_log_confirm_card_saved_signal_test`, `coach_draft_bounds_behavioral_test` |
| the sheet's previews and its announcement of gaps | same | `tool_confirm_sheet_injury_line_test`, `intent_outcome_surfaces_test` |
| card order under its reply; scroll only for a new card | untouched | `chat_row_layout_test` |
| server sentences known to the app | untouched | `queued_line_sentences_parity_test` |

## Tests

New `test/ai_coach/coach_answer_buttons_test.dart`:
- Words: the card types are read from the `switch (intent.type)` of `ToolDispatcher.dispatch` alone (not its other switches), without the auto-run `request_completion_tile`; each has words of its own, yes begins with "Aye". Each type's family (question or "show me") is pinned to `confirmationClass` in `supabase/functions/_shared/tools/**`, so a class that changes on the server is red here.
- `coachButtonWords`: every prescribed sentence (the app's lists), each verb form, lower / Title / upper case, markdown, quotes, one-sided `**`, two Hinglish lines; unchanged: "Do NOT SKIP your warm-up, use a light weight.", "Never SKIP breakfast on a hit day.", "Choose a weight, then APPLY the same load next week.", "Use your food log to CONFIRM it.", "Do not skip cardio.", "Select skip rope or jumping", "click apply sunscreen", "Please hit skip if you are tired", "I tap confirm on my doctor visit", every settled word; a self-worded sentence with a doctor's clause keeps the clause word for word; "tap APPLY CODE" stays; a user's message stays; running it twice changes nothing more.
- The real screen with one live card of each kind: both buttons, yes writes once, no stores the marker and the outcome, from the card, the tile and the sheet (and a test on the real notifier alone); the covered 5-second sentence, and the same reply with a real water card beside it; 320 wide at 1.3 and 2.0 with the four-column meal rows, no overflow; 44 dp.
Tests that tap or read the old words follow: `tool_confirm_card_day_swap_test`, `coach_everyday_names_behavioral_test`, `coach_swap_card_target_name_test`, `coach_meal_items_card_behavioral_test`, `zero_set_completion_behavioral_test`, `log_confirm_card_single_write_test`, `workout_log_confirm_card_saved_signal_test`, `coach_draft_bounds_behavioral_test`, `tool_confirm_sheet_injury_line_test`, `intent_outcome_surfaces_test`, `coach_tag_tile_lines_behavioral_test`, `chat_row_layout_test`, the `chat_bubble_*` tests (shared width), `queued_line_text_test`, `coach_queued_reply_order_test`, `integration_test/coach_tools_smoke_test`. The rules tests of `settleQueuedLines` stay untouched and green: that function does not change. Each new rule is broken once. Real screens drawn with the app's fonts and looked at.

Unchanged on purpose: a typed card past its hour keeps its buttons until the sweep and then says why it cannot run; a settled line goes with `prune`, five minutes after the reply.

Papers: `.claude/rules/cards.md`, `meals.md`, `workouts.md`, registry ranges, `naming_conventions.md`.
