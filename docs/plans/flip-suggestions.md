# Switch on: the suggestions (flip of `enable_proposals`, `enable_learned_diet_plan`, `enable_learned_volume_step`)

Programme: Captain's Log, wave 2 (`docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS3, AS4b, AS5b, AS5c). Built dark by the plans `athlete-state-as3a-proposals.md`, `-as3b1-decision-log.md`, `-as3b2-pro-key.md`, `-as4b2-usual-foods.md`, `-as4b3-protein-meal.md`, `-as5b2-training-days.md`, `-as5b3-session-length.md`, `-as5c1-swap-card.md`, `-as5c2-volume-step.md`. The ledger's three notes (`docs/ship_dark_pending_review.yaml`) held the deletion lists and the lists for the founder. Status: v3 (after its two reviews, sections 8 and 9). Tier platform (`lib/core/services/sync/**`, `lib/shared/repositories/plan_engine/**`). No migration (218 is live since 2026-12-22) and no deploy: one sentence of the coach's instructions changes in `_shared/captains_log_prompt.ts` (P6), which is live only after the next deploy of `ai-proxy` and read only once the coach's own switch is on. The pull request therefore starts the live test job (two or three runs). Execution: inline, one worktree.

**In one sentence.** Six suggestion cards from the user's own logs become real for PRO, the first one on Home and up to three in the Captain's Log, each with one tap to accept and one to say no; three switches go.

**Goes in only after** all of: the Captain's Log is on (`docs/plans/flip-captains-log.md`: the cards stand on its page, and the way back of a stopped one is there) and the founder has had it on a phone, or has said that the web app does not wait for it (2026-12-25, 15:56 IST; the review record has the words); the founder has said yes to the words, the limits and who gets what (page "Captain's Log Switch-On", decisions 1 and 5, part 3), quoted in the review record; that record says `review_rounds: 2`, `verdict: converged` and `bpass: accepted`, with GitHub's checks green. A merge to `main` puts it live in the web app within minutes.

## 1. What a user sees
| Card | Comes when the logs show | After the tap | After a no |
|---|---|---|---|
| More protein at one meal | 7 full days of food in 28; a meal eaten on at least half of them, with on average 60 % of its share of the protein or less; the average full day under 90 % of the target; the saved plan does not cover it | Diet Plan opens with a new plan; the saved one stays until SAVE | 14 days |
| Diet plans from own foods | 7 days in 28 with food logged item by item; foods eaten on 3 days or more fill 4 places of a plan's day | the same | 14 days |
| Other training days | from week 4 for somebody who trains on other days from the start; about 6 weeks after the change for somebody with a longer log (the days given up count in the 56 days until then); as many days as planned | whole weeks from a named Monday move; later phases use those days | 14 days |
| Shorter workouts | 6 workouts of the phase, 20 to 30 % of the sets not done, most of them at the end | the length in Edit Profile, for the next phase | 28 days |
| One set fewer | 4 days of a muscle in 5 weeks, 30 % of its sets not done, twice the others | from the next phase, 12 weeks | 28 days |
| A lift always swapped out | 3 swap days in 12 weeks, more than twice the done days | picked last from the next phase, for a year | 14 days |

| When | PRO | Free |
|---|---|---|
| Day 1, week 1 | nothing before 7 days of food | nothing |
| Weeks 2 to 3 | the two diet plan cards, for somebody who logs food; shorter workouts or one set fewer, if planned sets are often not done | nothing yet: their cards (the first calorie correction, the way back, the usual training time) have switches of their own and come with later steps, as do the two diet plan cards after the free Progress Review |
| Week 3 on | a lift always swapped out; from about week 4 other training days | nothing yet, as above |
| The day of this merge, with months of logs | up to five are due at once: one a day on Home, three in the log | nothing |

"Don't suggest this" stops a card for good, until TURN ON at the foot of the Captain's Log. Nobody sees a locked card. Home shows one card, below the quick actions, and after an answer no other until the next day; the log shows up to three. What was accepted stays when PRO ends: a free user cannot see or change a training accept, and turns a diet plan accept off on the Diet Plan.

**The lists of the ledger's notes, each on the founder's page (part 3, decisions 1 and 5):** the words, the waits, the bars above, PRO and free, one length for all days, the 1 in 7 who only skip the last lift, the 9 in 10 and 6 in 10 of the sets card.

## 2. Facts (`main` at 6bddf9dd7 with the three switch-ons before this one)
- S1 `ProposalsFlag.enabled` is read in 13 places: the four mounts (Home, the log twice, under a review), the coach's reply and its chat request, the sentence of the free review, the decision log (record; send and read, twice), `chosenTrainingDays`, `putLastExercises`, `acceptedVolumeSteps`, and inside the switches of the calorie cards and the training time. `LearnedDietPlanFlag` in 6, `learnedVolumeStepEnabled` in 1 besides the panel. The panel, in debug builds only, is the one writer.
- S2 Every rule asks PRO first (`_mayAsk`: `availableTo`, then whether the account's rows are on this phone), so a free user's logs are not walked. The stored sessions (swaps, sets left out, when a workout began) come back by a read of their own, once per phone: the cards that count from them alone, shorter workouts, a lift always swapped out and the training time, wait for its end too (`ownSessionsAreBack`; code review, finding 1). One set fewer needs no such wait: a logged day without a stored session already keeps its card away.
- S3 An accept is an event of `user_proposal_decisions` and travels between a user's phones. What it does is read from that log when a plan is built, never copied. PRO is asked again at the tap (`gateAndVerify`), from what the phone knows: `weekly_check` is a local check by design (`app_constants.dart`), because a card costs the server nothing; a no is never gated.
- S4 A debug build raised one test card, "Test suggestion". Every Home of a debug build would now show it.
- S5 The two food cards know only the curated diet plan. `LearnedDietPlanFlag` was off with the legacy generator (`disable_curated_diet_plan`), and so must they be.

## 3. What is changed
**P1** `proposals_flag.dart` and `learned_diet_plan_flag.dart` go, with the getter, key and setter of the volume step, `volumeStepEnabled`, one panel row, three buttons and their methods; the labels of the two switches that stay.
**P2** The mounts, the decision log and the three readers of accepts lose their condition. The food cards, their lines and their effect on a plan ask `DietPlanFlags.curatedEnabled` instead (S5).
**P3** The calorie cards and the training time keep a switch: each its own stored value alone; their second reading (`stored`) goes.
**P4** The test card goes: its rule and its two sentences. Its code stays in the enum, because the table and the store refuse it by name and the tests use it.
**P5** One sentence is reworded, as the founder's page says: "you did 38 of 60 planned sets for shoulders".
**P6 One card a day on Home** (review 1, F3). `answeredAnyOn` (`proposal_engine.dart`): Home's mount (`oneADay: true`) draws nothing on a day the user answered any card, on this phone or another. Without it somebody with a long log is asked five times in a row. Home and the coach read one provider, `homeProposalProvider`: the coach says "The card is on your Home screen", and that must stay true (its own switch is still off). When it is told of none, it now sends the user to the Captain's Log, not to Home, which may show none that day.
**P7 A new phone** (review 1, F2). A next phase that is built right after a restore (`ensureProPhaseAfterRestore`) first waits for the first read of the decisions (`firstReadOfProposalDecisions`, 5 seconds at most, nothing at all once this phone has read them), because accepted days, sets and lifts shape it. Before, the restore sent that read without waiting. The wait stands before the lock of the phase advance (the phase reconciler of the restore screen gives up after two seconds of that lock), Home says during it that the phase is being built (the signal of OI-646; found by `phase_build_running_signal_test.dart`), and an account that changed meanwhile ends it. The restore's own read, usually still on its way, is waited for and not asked for twice. The button of the "Phase complete" card, the one other build that can start in those seconds after a sign-in, waits in the same way.
**Not changed:** a bar, a wait, who gets what, the look of a card, the coach (`enable_coach_athlete_state`) and the Progress Review.

## 4. Tests
`proposals_flag_off_identity_test.dart` becomes `proposal_cards_mounts_test.dart`: where the cards stand (four mounts, Home's place, one a day), nothing drawn while nothing is known, the retired names nowhere in `lib/`, no rule raises the test code (what is drawn, and a source pin). In the other test files the line that switched it on goes and so do the cases of the state without it. Changed besides: six "a throw hides this card only" cases ask that another real card still comes, instead of the test card; two cases of the PRO gate close the boxes, because an empty list no longer comes from the switch; the stored days now lose against an accept. The two food cards and their lines keep a case with the legacy generator.
New: a card answered today (engine and Home, over midnight), the first read (waits, sends nothing later, goes on after its limit), the phase of a new phone on the days accepted on the old one (with the lock free and Home's "being built" up during the wait), a new phone whose rows or whose account changed during the wait (nothing is built), the restore's read already on its way (one request), a phone that has the answers (no second "being built"), the card's button, the coach on a day with an answer, its sentence for that day (Deno).
Mutants on a copy: see section 7.

## 5. Documents
The three ledger entries to `resolved:` with the review record, and the ORDER lines of the four later ones; the design's flag lines; `naming_conventions.md` (three names retired), `sot_registry.yaml`, `blast_radius.yaml`, `athlete-state.md`, `functionality-flow.md`, `business-rules.md`, `subscription.md`, `sync.md`, `plan-engine-detail.md`, `snapshot_contract.yaml`, six CLAUDE.md files, three lines of the board. The phone checks for the next app version: Home with one card and the news line at the largest text size, no second card on the day of an answer, each card once, a no and TURN ON, a second phone.

## 6. Risks and the way back
- **Work on the phone.** Measured 2026-12-24 on the VPS (debug build, median). With PRO, all rules on Home's first look: 20 ms at 90 days of logs, 13 ms at a year, 32 ms at two years; with 36 workouts of twelve weeks stored as the app stores them 11 ms, of which the four training cards 4 ms. After a workout 4 to 8 ms. The very first read in a cold process 326 ms, warm-up of the debug build included. Free: about 1.3 ms. A phone's release build was not measured.
- **Requests.** One read of `user_proposal_decisions` per daily sweep and per restore, for everyone, free too; one send and one read per tap; at launch only while an answer is owed or this phone has never read. Each read takes all of a user's rows: a few a month at one card a day. The first launch after the merge reads once. A next phase built on a phone where that read has never worked asks again, up to 5 seconds each time. A failed read is reported like every failed sync.
- **The start screen's own pass** builds an expired phase too, before the restore. It does not wait: on a phone that was opened before, the answers are there. Only where every earlier read failed is that phase built without them; the next one has them.
- **The other builds** (graduation, the coach's rebuild, a hold week, Edit Profile, Train's repair of a missing plan, a new diet plan) do not wait for the first read of a new phone. Each but the repair needs several taps, by when the read, about a second, is there; offline it is not, and the plan is built without the accepts.
- **What counts as an answer for the day** is any tap but TURN ON: NOT NOW, TURN OFF on the Diet Plan and the way back to the formula hide Home's card until tomorrow too. On a phone whose clock is a day ahead the limit does not hold once the answer is synced.
- **The coach** says "on your Home screen" of the card that stood there when the message was sent. If the user answers another one before the reply, Home shows none that day; the card stands under the reply all the same.
- **Old answers.** The live table holds none (read 2026-12-24, 19:50 IST), so no test account starts with an accept.
- **An accept that changes a plan** counts from the next phase on, but for the training days, which move at once and only whole weeks without a finished day.
- **The way back** is a revert of the one commit, newest switch-on first; there is no switch left to turn (web within minutes, Android with a new version). Answers already given stay in the account and do nothing while the readers are gone: days that moved stay for this phase and the next one is laid out as before.
- **Undoing an accept.** The two diet plan cards have TURN OFF on the Diet Plan, shorter workouts the length in Edit Profile. Training days, one set fewer (12 weeks) and a lift put last (a year) have none, by the founder's decision 16 ("training changes need no revert, existing exercise swap is enough"); the page says so. Edit Profile's reschedule keeps the accepted days: that is their purpose.
- A debug build on which the panel had stored the calorie or the training-time switch now shows that card.
- Two phones of one account: a card answered on one is still up on the other until its next daily sync.

## 7. Mutants
24 breaks on a copy of the tree, each applied alone, the tests of its file run, the file put back. All 24 are caught.

- **Shown in the wrong place or number (0 to 4, 20, 21):** no card on Home, three on Home, none on the Captain's Log, no
  stopped list, the review's cards before the review is done, an unexpected extra card, the free review's line gone.
- **The decision log (5, 6, 23):** the pause of a simulation turned round, a fetch on every push, an answer lost.
- **What an accept does (7 to 11):** training days, lifts put last, one set fewer and the usual foods read nothing, or
  reach a plan of the old diet generator.
- **What the old diet generator hides (12 to 15):** the two lines on the Diet Plan and the two diet cards.
- **The two cards that stay off (16, 17):** each switch reads "on" when nothing is stored.
- **The rest (18, 19, 22):** the shorter-workouts card without its question, a changed sentence, the coach without the card.

Three needed a second look. Break 9 did not compile as first written and was written again. Breaks 12 and 13 were not
caught: no test asked for the two lines on the Diet Plan with the old generator. The new test "both lines after an
accept, neither with the legacy generator" (`protein_meal_in_diet_plan_writer_to_reader_test.dart`) catches both.

After review 1, ten more for P6 and P7: Home without the day's limit (in the widget, on its mount, in the provider), the
limit counting a card turned back on or an answer of any day, the coach told of a card Home does not show, a phase that
does not wait for the first read, a read although this phone has it, a wait without its limit. One was not caught at
first, the phase that does not wait, because the test's cloud answered at once; it now answers 400 ms late.

The related tests then found that the wait stood in the wrong place: inside the lock and without Home's "being built"
(`phase_build_running_signal_test.dart`). It moved before the lock. Four breaks of the new place: no signal, the signal
left up, an account that changed meanwhile, the wait inside the lock again. All four are caught.

After review 2: eight breaks of its answers. The first read: asks for a second one, waits for another user's, skips the one on its way, forgets whose it is. The phase: "being built" goes up on every phone, or no wait at all. The card's button: does not wait, or goes on when the card has gone. The last one was not caught at first, because nobody was signed in in that test; it now asks that nothing is reported. A ninth, Home without the day's limit, was repeated under the new name of the function. All nine are caught.

## 8. Review 1 (one seat without context): needs-changes, 0 P0, 1 P1, 5 P2, 8 P3
| Point | Answer |
|---|---|
| F1 P1 the way back was described wrongly; three accepts cannot be undone | section 6 says what is true; no undo for training changes is the founder's decision 16, now on the page |
| F2 P2 a phase built right after a restore can miss the accepts | P7, with a test on the real phase build |
| F3 P2 nothing paces the cards; the weeks were wrong | P6; the table of section 1 and the page corrected |
| F4 P2 the protein bar was described wrongly | section 1 and the page corrected; the code is unchanged |
| F5 P2 the lines had no case with the legacy generator | added before the review ended (section 7, breaks 12 and 13) |
| F6 P2 what an accept does after PRO ends | it stays (section 1, the page), as decision 14 says of the free review's changes |
| F7 P3 claims about tests | section 4 rewritten; the case of the calorie card asks for another real card; the group title corrected |
| F8 P3 four "dark" in the registry; six CLAUDE.md files, not seven | corrected; the header of the applied migration 218 stays as it was applied |
| F9 P3 requests | section 6 |
| F10 P3 old answers on test accounts | none exists; section 6 |
| F11 P3 no switch left | section 6 |
| F12, F13 P3 two phones; the news line and a card on one Home | true and harmless; both are in the phone checks |
| F14 P3 the free review will open two cards | section 1 |

## 9. Review 2 (another seat without context): needs-changes, 0 P0, 0 P1, 3 P2, 10 P3
| Point | Answer |
|---|---|
| F1 P2 the wait protects one build of seven | the card's button waits too; section 6 names the others and why they do not |
| F2 P2 a CLAUDE.md said the wait stands inside the lock | corrected |
| F3 P2 the restore's own read on its way was not tested | a test with that read under way |
| F4 P3 it asked for a second read | it waits for the one that runs; one request, tested |
| F5 P3 the ensure's condition was not pinned | the test counts how often "being built" goes up |
| F6 P3 a clock a day ahead | section 6 |
| F7 P3 the coach | section 6; COACH-24 corrected; for a free user its sentence says "when there are any" |
| F8 P3 the page said 6 weeks for training days, the plan 4, and the page full days for own foods | both numbers are right, for two kinds of user: the plan and the page now say which; own foods corrected on the page |
| F9 P3 names | in `naming_conventions.md`; the function is `answeredAnyOn` now, because `answeredOn` was the name of something else |
| F10 P3 requests | section 6 and `sync.md` |
| F11, F12 P3 weaker tests | six cases ask for another real card; the stored days that are no choice are asked again without an accept |
| F13 P3 wording | corrected |

## 10. The code review (one seat without context, 2026-12-25): 0 P0, 0 P1, 1 P2, 7 P3; 14 breaks of its own, one not caught
| Point | What was done |
|---|---|
| 1 P2 three cards could count from a part of the stored sessions on a new phone | they wait for the end of that read, and come without another start of the app (S2); a new-phone case for each. For the fourth, one set fewer, the point does not hold: `muscleDoneShort` leaves out a muscle with a logged day that has no stored session |
| 2 P3 PRO "of the server" at the tap | S3 corrected |
| 3 P3 the start screen's own phase build | named in section 6, with the reason |
| 4 P3 a retired name in a CLAUDE.md | corrected |
| 5 P3 an answer dated after today was not pinned | pinned |
| 6 P3 the pin of the test code knew one spelling | it asks for every place that names the code |
| 7 P3 a range in the registry | corrected |
| 8 P3 the record and the ledger | filled in with this review |

Eight breaks of the answers, each applied alone in a copy: each of the three cards without the wait, the wait without its end, a marker of an older shape, the wait without the restore's own guard, an answer of tomorrow taken as today's, the test code named in a rule. All eight are caught (the last one did not compile as first written and was written again).
