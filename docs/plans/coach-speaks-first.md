# Coach unit 3: the coach speaks first

Founder, 2026-12-31 / 2027-01-01: approved pictures ("one opening message a day, and one after a workout; the app writes them from the user's own log"; Navy words, plain buttons; a missed day is an open order, never a telling-off) and "let's get on with our work, I want to finish this". Parent: `coach-calm-chat.md`. Tier L, account. Inline. **No server change, no migration, no deploy.** Needs unit 2 (`CoachAskButton`, `CoachBubbleFrame`) in main.

## What is said

One pure function decides, `coachOpeningOf(...)` in `services/coach_opening.dart`, from values the provider (`coachOpeningProvider`) takes from the SAME providers and functions Home uses (rule 25). First row that fits:

| When | Words | Buttons |
|---|---|---|
| Home asks or tells something of its own: a phase is being built (`phaseBuildRunningProvider`), `homeTodaySlot` (with Home's three inputs: a row today, `isPhaseExpired()`, `subscriptionInfoProvider`) is not `day`, `weekOfferProvider`, `sickSpanProvider` or `isSickRow`, `welcomeBackProvider`, `firstWeekProvider?.ask`, a workout running or unfinished (`activeWorkoutProvider`, `UnfinishedWorkoutStore.read()` / `missedDay()`), no profile, `<anon>` | nothing | |
| today's row is completed (a `type: logged` row of chat-only logging too: true, although Home draws that day as recovery) | "{Workout} carried out. Well done, {rank}." (true for a day marked done without a logged set too) | `What should I eat now?` (food talk allowed, AI not `ended`) |
| `missedQuestionProvider` with a `target`, not `evening`, while `coach_opening_left_on` is not today | "{Friday}'s {workout} is still on the orders. Carry it out today?" | `Aye, today` · `Not now` |
| today is a workout (`!PlanEngineFlags.isRestDayConsideringLogged(type)`, Home's test), not put away today (days without a gym too: the row holds that workout) | "{Evening}, {rank}. {Workout} is on today's orders. About {45} minutes." | `Start workout` · `Make it 30 min` (over 40 minutes) |
| a PLANNED rest day (`type == 'rest'`), and `completedWorkoutDayCount() > 0`, as Home asks it | "Shore leave today, {rank}." + " Protein stands at 40 of 120 g." (food talk allowed, target over 0) + " {Push} is next, {tomorrow}." | `Log a meal` (with the protein sentence only) |
| any other day without a workout (a gap in the plan, or before the first workout) | `restDayLine(...)` with Home's arguments, its own sentence | |

`{rank}`: `RankService.instance.getCurrentRank().entry.displayName`. Minutes: `homeShownMinutes` with `FinisherShowContextReader.tryRead()`; null = the sentence about the minutes and the 30-minute button go, nothing throws. The next session: `nextSessionProvider`, `whenWords`. Part of day: one function for Home's two providers and this (`< 12`, `< 17`). Protein: `nutritionSummaryProvider`. **Food talk allowed**: `reviewSafetyFlags` of the profile and `deviceWeighIns` is empty (an unknown age or height is a flag: no food talk).

The AI of a free user is over (`FreeAiState.ended`): the opening stands without `What should I eat now?`; there is no text box, and every button that is left works without AI.

Not in the first row, on purpose: a part that hurts or days without a gym. Home offers START on the same screen then, and the row holds what was made for it.

## When it stands

```dart
bool openingStands({
  required List<({DateTime at, bool user, String text})> turns, // newest last; no welcome line, no tile, no loading bubble
  required DateTime now, required DateTime? finishedAt,
}) {
  final recent = turns.where((t) => now.difference(t.at) < const Duration(hours: 72));
  if (recent.any((t) => t.user ? _hurts.hasMatch(t.text) : _sendsToHelp.hasMatch(t.text))) return false;
  final last = turns.isEmpty ? null : turns.last.at;
  if (last == null || istDateStr(last) != istDateStr(now)) return true;
  return finishedAt != null && last.isBefore(finishedAt); // instants
}
```

- Only a workout finished OUTSIDE the chat opens it a second time: `completed_via` `auto` and `tap`, and a day the chat's own workout card marked (told apart from now on: `submitWorkoutDraft`, `conversational_log_handler.dart:651`, passes `completedVia: 'chat_card'`, which only it does; it lands on the schedule row and on `wlog_`; the doc comment of `markCompleted` and the registry list the value; no reader checks the value today). A day done outside and marked again by that card is silent too: rare, and the safe side. So these three, give `finishedAt: null`: the coach has just said it himself.
- `finishedAt`, pure: the LATEST of the times there are, each parsed to an instant: `completed_at_ms` and `completed_at` of the row and of `wlog_<today>` (taking a day back clears only one of the forms); none = no second opening. A `completed_at` without a zone is the device's own time. (`WorkoutWriteService.markCompleted` writes only `completed_at_ms` on the schedule row; round 1, P1.)
- `_sendsToHelp`: doctor, physician, physio..., therapist, counsellor, psychiatrist, psychologist, `14416`, `9152987821`, manas, `112`, डॉक्टर. Whole words. The server adds such a line to an answer about an emergency, a crisis or a health condition it was told of; the prompt asks the model for a doctor in an answer about pain. Measured on the live chats of the last 90 days (2027-01-01, counts only): 1 of 135 replies, 1 of 42 user days. So it does not silence the feature, and it may be wide.
- `_hurts`, the user's words, whole words: pain/pains/painful, hurt/hurts/hurting, injured/injury, sprain/strain (-ed), torn, swollen, sick, ill, unwell, "not feeling well", fever, dizzy, faint (-ed), nausea, vomiting, headache, surgery, operation, pregnant, asthma, diabetes/diabetic, depressed, anxious, dard, chot, moch, bimar/beemar, bukhar, chakkar, and दर्द, चोट, मोच, बीमार, बुखार, चक्कर (no `\b` for these). 0 of 135 in the same measure. "will", "still", "drill", "chote", "painting" do not match: in the tests.
- Both can only make the coach silent. They are not a safety feature of the app, they keep the thread from sounding deaf.
- IST days as on Home. The label "Today" over it is the one the thread already draws, on the device's clock.

So: one opening until the user says something that day, and one more after a workout. Nothing is stored while it stands.

**When the user answers in words the line stays.** Inside `SendMessageNotifier`, after the flag is claimed and the limit is passed, before the user's row is saved (`_sendBody` with no `existingCoachKey`, and `_sendWithMediaBody`): if an opening stands, `addPushNote(id: 'opening_<ms>', text: …)` (a new id each time: after Clear conversation the same day a fixed id would meet its own hidden row and write nothing) and `chatNotifier.addMessage` of the same line, then the turn as today. One place, so every door (composer, chips, next rank, photo) has it, a Retry has not, and a message that is not sent leaves no note. `addPushNote` is on this phone only and is told to the coach at the END of its reply before. For a chat with no reply yet `recentHistoryExchanges` makes up "(I opened your notification.)": with an opening among the notes it says "(I opened the chat.)" instead. A tap on a button stores nothing.

## The screen

- The thread of a new user is not empty: `ChatHistoryNotifier.build` puts the fixed welcome line in it, so `_buildWelcomeView` is not the case here. That line gets a flag (`ChatMessage.isWelcome`), is not drawn while an opening stands, and is no turn.
- `layoutChatRows(..., hasOpening:)` adds `ChatOpeningRow` last, after the cards. "Today" stands over it when the message before is of another day.
- `CoachOpeningBubble`: `CoachBubbleFrame`, the words, `CoachAskButton`s in a `Wrap`, the first one gold. None while a turn is on its way.
- Rebuilt by its providers, and on resume (`ref.invalidate(coachOpeningProvider)` in the screen's existing resume hook). No midnight timer: a send reads the provider again.

## The buttons

- **Start workout:** the body of Home's `_startTodayWorkout` moves to `startTodayWorkout(context, ref)` in `train/services/`; Home keeps its private method as a one-line wrapper (the count of its call sites stays). Three source-grep tests are REPOINTED, never loosened: `day_detail_sheet_start_behavioral_test` (:111-113), `start_button_inventory_test` (:79) and `session_date_and_home_start_behavioral_test` (:207-214) ask the new file for exactly one `beginWorkoutWithReadiness(` and for `workoutDayForDate`, and ask `home_screen.dart` for its call of `startTodayWorkout(`. The inventory gets the new file and the coach's button. `home/.claude/rules/workout.md` follows.
- **Make it 30 min:** first asks `SwapService.shortenDay(date, targetMinutes: 30, write: false)` (new flag: the same function returns, or throws `target_too_low`, before its write). Nothing to drop: a snackbar that it is about 30 minutes already. Too low: a snackbar "The main lifts alone need about N minutes."; else the typed card the coach itself makes, `shorten_workout {minutes: 30, date}` with a fresh `sheet_shorten_<ms>` id, as the swap sheet does. The button is not drawn while such a card waits.
- **Aye, today:** the swap and `store.finish` of `missed_question_card._move` become `moveMissedWorkout(ref, q, target)` (returns done or not); the card keeps its busy flag and words. The chat has a busy flag of its own (`finish` makes the week's record when there is none), and says the same words (`MissedQuestionCopy.moved` / `notMoved`). With an outcome stored Home asks nothing more about that day.
- **Not now** (missed day): `userBox['coach_opening_left_on'] = <IST day>`; for the rest of the day the coach proposes nothing more (only a finished workout still gets its line). Home's question stays: it asks for the reason, this line does not. Next day `missedQuestionProvider` decides again.
- **Log a meal:** `context.go('/nutrition')`. **What should I eat now?:** `_sendMessage` with those words, the door of every chip.

Kept although it could be dropped (round 1, P3-13): the food and 30-minute buttons are in the pictures the founder approved.

## Tests

`test/ai_coach/coach_opening_test.dart`, run under IST and UTC: every row of the table and its order through the pure function, and each provider once on real Hive; any safety flag: no food word and no food button; AI ended; no rank; silence after each server line (read from the server's files), each user word, and back after 72 hours; the words that must not match; same day after a turn: gone; finish later than the last turn, with each of the three time forms: back once; the note stands before the user's message, once, is the end of the previous reply in `recentHistoryExchanges`, "(I opened the chat.)" for an empty chat, none on a Retry or a refused send; 30 minutes: card, nothing written, and the too-low answer; open, send, Clear, open again, send: the note is in the thread and in the history; a day the chat itself marked done: no second opening; watching the provider writes nothing to any box; `Aye, today` moves the day once on a double tap, and Home asks no more (also when another day holds the week); `Not now` leaves the store alone and today's line comes; 320 wide at 2.0. Home's, the missed card's, the swap service's and `start_button` tests stay green. Each new rule broken once; drawn and looked at.

Papers: `.claude/rules/chat.md`, registry (`coach_opening`, `userBox['coach_opening_left_on']` cleared at sign-out with the box), naming, home rules (`notices.md`).

## Changed by the code review (`docs/reviews/a09ffed92-review.md`)

The talk of pain is read from the rows, a cleared thread's too, with words of hurting oneself; nothing is said before `ownLogsBackProvider` is true; the chat screen hands the line it shows to `send`, so a message from Profile keeps none.
