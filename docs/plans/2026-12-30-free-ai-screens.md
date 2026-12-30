# What a free user sees when the AI ends (unit D)

Version 3, after review rounds 1 and 2. Part of `2026-12-30-ai-stops-after-week-four.md` (this file replaces its
D section); needs C1 and the answers of C2. Client only. Inline. Tier M. Inert: `freeAiStateProvider`
answers `open` until the database switch is on. Main (PR 755, 756) is merged in first.

## One question, one offer

`lib/features/ai_coach/services/free_ai_gate.dart`: `bool aiOpenOrOffer(BuildContext, WidgetRef)`.
Not ended: true. Ended: `showPaywallSheet(feature: kAiAfterFreeLabel)` and false. No new PRO key and no
server question: PRO bought elsewhere reaches the phone on resume, and the sheet has its own restore
button. Words in `PurchaseCopy` for both purchase modes, plus the label's case in the sheet's subtitle:
"Your 4 free weeks of AI are over. Workouts, food search and your history stay free."

## Doors, asked before anything starts

| Door | Place |
|---|---|
| Coach: send, prompt chips | `screen.dart` `_sendMessage` |
| Coach: Retry; a suggested action | `chat_area.dart`, `coach_suggested_actions.dart` |
| Food text, its mic, "Estimate with AI" | `passesFoodTextUsageGate` (the one gate of all three) takes the `WidgetRef` and asks BEFORE `usage.canUse`, which is true under the daily cap; its four call sites and test follow |
| Scan, cart | `scan_meal_section.dart`, `cart_auditor_section.dart`: no gate today; asked first in every entry (camera and gallery), before the picker |
| Body fat: the free photo | `_offerFreeBfAssessment` in `edit_profile_screen.dart` asks `aiOpenOrOffer` first, so an ended user who never used the photo is not told "You've used your free photo estimate"; `BodyFatPromptNotifier` counts the free photo as used, so Home offers the tape form |
| Weekly report: the free one | `reports_screen.dart`: ended counts as `first_report_generated`, so the "first report is free" line goes; the button asks `aiOpenOrOffer` in `onFree` before that check, so the sheet has the ended words |

Not doors: a chat photo is PRO already (`_onTapAttach`); `FirstWeekCard` cannot show in week 5; a card
queued in the chat calls no model and expires after an hour.

## The coach tab when ended

The thread stays readable. Prompt chips, the measurement chip and `CoachComposer` give way to
`CoachEndedBar` (own file): "Your 4 free weeks of AI are over. Your old chats stay here." and one button
(`UPGRADE TO PRO`; in a build that sells nothing `PurchaseCopy.seeWhatProIncludes`).

Log Food opens on Search instead of AI when ended.

## The answer of the server

`AiChatResponse.freeAiEnded` = `code == "FREE_AI_ENDED"` (chat and photo, both transports). The reply is
shown as it comes; the fields C2 sends already keep it out of the count and of the replayed history.

One rule for every refusal the server words as an answer (`model_used: "gated"`; today's caps too), diagnose doc
of its own, because both faults exist today:
- after a restore the flags are gone (no column), so `isRestoredHardFailureRow` also says yes to `gated`:
  "the coach is part of PRO now" is never replayed to the model as its own words;
- a refused photo was not read: no "save this photo" question, live and after a rebuild
  (`mediaAnalysisComplete` false when the stored model is `gated`).

Food text, scan, cart and estimate get a 403: `isFreeAiEnded(Object e)` reads the code from a
`FunctionException`'s details (a Map or a String, as `weekly_report_refresh_policy.dart` does), asked
FIRST in each error ladder (a 403 is an expired session to `classifyEstimateError`); the card says the ended
line; no session refresh, no breaker, no count, and one low `logEvent`, not `recordNonFatal`: it is expected.

On either: `FreeAiWindow.serverSaidEnded(owner)`, with the owner captured when the call began:
- another account by now: nothing.
- this phone believes it is PRO: `verifyFromServer(force: true)` first, which corrects a lapsed PRO.
- then "now" is stored as the end when the phone holds a later one or none; the next refresh replaces it.

A phone clock that is days ahead ends the AI early on that phone. Accepted: such a clock already moves
the plan, the streak and every day card.

## Wednesday to Sunday of week 4: one Home card

`FreeAiEndingCard`, own file, in `home_screen.dart` directly before `WeekOfferCard`, only for `endsSoon`
and only while `WeekOfferCard` shows nothing on Home (`weekOfferProvider` null and not
`weekBookedShownProvider(WeekSurface.home)`): "Free AI ends on Sunday." then "You logged {n}
meals with AI in these 4 weeks." then "Workouts, food search and your history stay free.", in Home's
notice box (`HomeNoticeCard`): a tap opens the PRO sheet (before the end it says "end on Sunday"), X closes it for this window (user-scoped key holding the end date).
{n}: `nlog_` entries from `endsAt` - 28 days on whose `source` is `aiText`, `scan`, `cart` or `aiCoachTool` (LOG AGAIN writes `mealRelog`). The
sentence is left out under 3, and when any entry of the window is `cloud_restore` (its source is lost,
the number would be too low).

## Notifications

`PushTapOpener` becomes a `ConsumerStatefulWidget`; `_open`: a push for the coach tab opens Home for an ended
account. That is the check-in after days away and the missed-workout question; protein and plateau are PRO only.

## Rating

With a known end date `ratingAskDue` counts from it: the Monday and the Tuesday of its last week
(`endsAt` - 7 and - 6 days in India). Without one, from the plan's start as today.

## Reviews, 2026-12-30

A payment being confirmed counts as PRO on the phone. The sheet opened from Home's card in the last days is headed
"Free AI ends on Sunday". Every offer after the end asks the server for the date again.

## Words that change with the switch (unit E)

They go in with this change, so that the web app is built once: the founder wants one build at the end. A free
user who can chat is in the free weeks, so "during the first 4 weeks" is what the coach says (`freeTier` in
`captain_manual.ts`). `ProBenefits` drops "not 7" and "not 3 and 1", which is true before and after. The Settings
row and the day counters follow the state by themselves. CLAUDE.md section 2 and the architecture files name the
rule. Between the deploy and the switch the coach's sentence about week 4 is early; both are done in one sitting.

## Tests

- Every door, ended: nothing starts (no picker, mic, call or counter), the sheet opens; open: as today.
- Coach tab: bar for composer and chips, thread there, both purchase modes, 360 x 640 with large text.
- A 200 with the code: shown, `getTodayUserMessageCount` and the limit notifier unmoved, not in
  `recentHistoryExchanges`, state ended; the same row restored from the cloud stays out; no save question
  under a refused photo, live and rebuilt. The 403 at each
  of the four food callers: the words, no refresh, no breaker, no count, state ended.
- `serverSaidEnded`: another account, a lapsed PRO, an earlier end kept; a later null answer deletes it.
- The card: Tuesday, Wednesday, Sunday, Monday; 2 and 3 meals; a restored row; closed; the week offer.
- Push tap (the check-in) ended and open. Rating with an end date after a rebuilt plan.
- Body fat card and weekly report button, ended.
- Each guard broken once.
