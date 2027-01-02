# Switch on: the calorie cards (flip of `enable_burn_correction`)

Programme: Captain's Log, wave 2 (`docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS4a). Built dark by `athlete-state-as4a4-burn-cards.md` (N2, N5) and `athlete-state-as4a5-ask-to-log.md` (N6); the reading by `-as4a1-daily-burn.md`, the stored correction by `-as4a3-burn-correction-input.md`. The ledger's note (`docs/ship_dark_pending_review.yaml`) held the deletion list and what the founder must confirm. Status: v4 (both reviews and the code review answered, sections 8 to 10). Tier platform (`lib/core/utils/burn_correction_rule.dart`, one reader more; the rest is account). App only: no migration (222 is live since 2026-12-24) and no deploy. Execution: inline, one worktree.

**In one sentence.** Whoever logs food and weight gets one card when their logs say clearly that their calorie target stands on the wrong burn; the first change is free, USE THE FORMULA in the Captain's Log takes it back at any time, and no card takes the target further than 10 % from the formula (one FULL change from the formula already goes that far) until the founder has seen the card on a phone.

**Goes in only after** all of:
1. the suggestions are on (`docs/plans/flip-suggestions.md`: the card stands on their mounts). The page's order, that a wave starts after the one before was seen on a phone, does not hold for the web app any more (the founder, 2026-12-25, 15:56 IST; the record has the words). With them pull request 643 and its column (migration 223) are live, because the first switch-on needs both: without it the reading on a second device can reach back into an older goal;
2. the check of OI-281 on two devices, the phone and the web app, each started cold. The founder has one Android version at the end, so it is made here first: the app's own code as a phone (its storage stays between the starts) and in Chrome as the web app, signed in to one account of a throwaway copy of the project on our own machine, and what is compared is what the card reads. By hand on the real phone it comes with that version, and OI-281 stays open until then: a meal deleted on one stays deleted on the other; a meal logged on one stands on the other exactly once, both ways; after a fresh sign-in on a second device each of the last 8 weeks shows the same food days and the same calories as on the first. The two sums of each week, the devices and the day are written into the record of condition 4, and OI-281 gets the same line; without it this does not go in (made on 2026-12-25, right in every step). A meal that comes back makes this target too high, one that is missing makes it too low, and the second is the worse mistake for a card that asks somebody to eat less;
3. the founder's yes to the words and to decisions 3, 4 and 5 of the page "Captain's Log Switch-On", quoted in the record: who is never asked to eat less, and that the way-back card can be switched off by them too; 10 % in all until they have seen the card, with what the simulation says about cuts nobody needed; the first correction free, once, also after USE THE FORMULA; and no card from the weight alone, without a food log (the design's N1 and the N5 of the same kind). The page also shows the words of every card and of the dialog behind USE THE FORMULA. The stored outcome of a card (criterion 7 of the design) is left out by us: nothing reads it;
4. the record says `review_rounds: 2`, `verdict: converged`, `bpass: accepted`, with GitHub's checks green.
A merge to `main` puts it live in the web app within minutes.

## 1. What a user sees
| Card | Comes when | After the tap | Comes back |
|---|---|---|---|
| A target from your logs (N2) | the weight does not go as planned AND the logs of 4 to 8 weeks say clearly that it holds on another number | the target changes everywhere; carbs and fat follow; a saved diet plan stays | 28 days after the last change or answer |
| Back toward the formula (N5) | the logs now say so, or the user is under 18, underweight or cutting toward an underweight target | the same | 14 days after a change of the target, 28 after an answer |
| Log three days a week (N6) | the weight does not move toward the goal and the food log is too thin to say why | nothing changes; the Captain's Log counts the days | 14 days |

| When | Free | PRO |
|---|---|---|
| Day 1 to week 3 | nothing: 14 good food days, 8 weigh-in days and a trend are needed first | the same |
| Week 4 on | the ask to log, for somebody whose weight stands still and whose food log is thin, while their free change is unused | the same, always |
| Week 4 to 8 | the first change, free, once: of the people whose formula is off by 15 % or more about half have a card by week 6 (simulation of AS4a-4) | the same |
| Later | the way back toward the formula, always; no second change | a further change after 28 days, up to 10 % from the formula in all |

Every card that lowers the target says "Not for pregnancy or breastfeeding, or if a doctor set your food." USE THE FORMULA in the Captain's Log (Profile, Reports) takes any change back, for everyone; it asks once more first, with both numbers. For a free user the change stays used, and nothing on the card says so: "Your first one is free" is all it says. "Don't suggest this" on the way-back card ends that card too, also for somebody underweight; they keep USE THE FORMULA. A target that stands at the least the app plans gets no card that lowers it: in the simulation no woman of 45 to 57 kg at a desk job ever got one.

## 2. Facts (the tree with the suggestions on)
- S1 `BurnCorrectionFlag.enabled` is read in 2 places: `burnCandidateProvider` (no card, and no log read for one) and `dailyBurnProvider` (the 28-day window beside the longer one). The debug panel is its one writer.
- S2 Not behind it, on `main` today: a stored correction counts in every target, syncs, and has its line with USE THE FORMULA.
- S3 One card moves at most 10 % (`kBurnStepMaxPct`). All together were bounded at 20 (`kBurnCorrectionMaxPct`), the bound of readers, of the push and of the database's CHECK.
- S4 The share IN FORCE can lie further out than the percent stored (new training days change the formula under a learned burn), up to 20 %.
- S5 `docs/plans/athlete-state-as4a4-sim.py` did not run beside the committed `athlete-state-as4a1-sim.py`: that file was an older version without the window argument. Its fixture (`cases`) does not use it, so no test saw it.

## 3. What is changed
**P1** `burn_correction_flag.dart` goes, with the panel's button and method and the two conditions of S1.
**P2** `kBurnProposalMaxPct = 10`: how far all CARDS together go. The bound of readers and of the database stays 20, so nothing stored is refused, and the step to 20 later is this one number. A target that stands further out already (S4) is held where it is; the bound alone never pulls it back, only the logs do.
**P3** The simulation file of AS4a-1 is the version the numbers of AS4a-4 were made with (S5): the window argument, and one line that leaves out a reading whose error is more than a third of the burn, as the app does. The older table in `athlete-state-as4a1-daily-burn.md` was made without that line and stays as history. The file of AS4a-4 takes the limit for all cards as an argument.
**P4 No work for a card that cannot come** (review 1). Whoever cannot get another change (a free user whose one change is used) and who has no correction stored can get none of the three cards; their logs are not read for one (`hasBurnCorrection`, through the one reader of the pair). Without this their food history was built again after every meal while Home is open.
**Not changed:** when a card comes, whom it is for, its words, its rests, the one free change.

**What 10 instead of 20 costs, and what it holds back** (the simulation of AS4a-4, 60 users a row, 26 weeks, every card accepted; the distance of the target from the burn in the logs from week 8 on, and the lowest correction anybody ends with):
| Person | Formula alone | Cards up to 20 % | Cards up to 10 % |
|---|---|---|---|
| logs 5 days, weighs 3 | 12 % | 7 %, lowest -20 | 8 %, lowest -10 |
| logs 4 days, weighs 2 | 12 % | 6 %, -20 | 8 %, -10 |
| formula 20 % too high | 28 % | 13 %, -20 | 18 %, -10 |
| moves 15 % less from day 60 | 23 % | 13 %, -20 | 16 %, -10 |
| formula right | 2 % | 2 %, -10 | 2 %, -10 |
| **logs less and less, formula right** | 18 % | 12 %, -19 | 13 %, -10 |
| **starts low carb on day 40 (2.5 kg of water go)** | 12 % | 8 %, -20 | 9 %, -10 |
| **writes down 60 % of what they eat** | 41 % | 41 %, -10 | 41 %, -10 |
| **leaves the big days out, formula right** | 1 % | 1 %, -10 | 1 %, -10 |

The rows in bold are the ones where the logs mislead. A mean hides who is cut for nothing, so the same runs as heads, 60 a row, after 26 weeks with a limit of 10:

| Person | Got a card | End 8 to 10 % under the formula | Were moved back to it |
|---|---|---|---|
| formula right, food logged exactly | 18 | 10 | 7 |
| **logs less and less, formula right** | 52 | 49 | 2 |
| **starts low carb on day 40** | 38 | 35 | 3 |
| **leaves the big days out, formula right** | 7 | 7 | 0 |
| logs 5 days, weighs 3 (the usual person) | 37 | 36 | 1 |
| formula 20 % too high | 59 | 59 | 0 |

So a cut that nobody needed does happen: to 1 in 6 people whose formula is exactly right, by the swings of the scale, and to 5 in 6 of those who write down less and less. For most of them 10 % is not a brake but where they end: with a limit of 20 only 4 of the 60 who log less and less end further out. For a burn of 2,300 kcal it is 230 kcal a day. The founder decides on this with decision 4; the page says it in the same numbers.
From the formula one FULL change is the whole 10 %; only GENTLE and later FULL is a staircase. Somebody who has reached the limit and whose logs still say more gets no further card and no word about it; the Captain's Log keeps showing what the logs say.

## 4. Tests
`calorie_card_behavioral_test.dart`: the switch's cases go; the card comes with an empty `configBox`; the steps end at 10. `burn_proposal_test.dart`: a second step ends a tenth from the formula, both ways; whoever stands further out is held, and moved back only by the logs, by no more than they say; the later bound still gives the earlier answers; the 400 cases of the simulation run with it; asked as the app asks, without naming the limit, the answer ends at 10. New after review 1: the free change used and taken back, no card, no ask, and the logs are not read for one, and PRO brings the card. New after review 2: the same person, and a correction arrives from another phone: the logs are read again with nothing else to wake the card; whoever stands 15 % over the formula is held there by logs that say more, and moved back only by logs that say less. `signed_out_provider_rebuild_behavioral_test.dart`: the line that switched it on.
Mutants on a copy: see section 7.

## 5. Documents
The ledger entry to `resolved:`; `athlete-state.md`, `functionality-flow.md` (PROF-25), `business-rules.md`, `naming_conventions.md` (two names retired, one new), the design's two flag lines, `sot_registry.yaml`, `lib/features/profile/CLAUDE.md`, the line of the board. The coach's sentence about `profile.tdee` is written into the ledger's entry of the coach's switch as a condition; `coach-one-rule.md` says the same. The step to 20 after the founder's look at the card is OI-749. The phone checks for the next app version: the card on a small phone at the largest text size, FULL, GENTLE, USE THE FORMULA, and Nutrition, My Targets and the coach on the same number after each.

## 6. Risks and the way back
- **Work on the phone.** While Home is open, each meal, glass of water, weigh-in and saved workout, and the change of day, builds the food history again and works the burn out: some 10 to 20 times on a day with full logs. Measured 2026-12-24 on the VPS (debug build, median of 9): the card alone 5 to 8 ms at 90 days of logs, 14 at a year, 23 at two; most of it is the food history, which Nutrition's History shares (2 to 4 ms on top of it). The look at the last four weeks beside a longer window runs wherever the burn is read: also on the Captain's Log, and also for a free user whose change is used, for whom no card is worked out. A phone's release build was not measured: the phone check of this wave does it, with a year of logs.
- **A log that is wrong.** Who writes down less than they eat gets a lower target than they need. The bars of AS4a-4 (whole weekends, a usual day not under the least the app plans, the last four weeks must agree) hold the worst of it back, 10 % holds the rest, and USE THE FORMULA takes it back. The table above counts whom they do not hold back.
- **Pregnancy, illness, eating trouble** are not known to the app: the note on the card is what it can do.
- **What the coach calls it.** `profile.tdee`, which the coach reads, is the corrected burn after an accept. The one sentence about it (`_shared/captains_log_prompt.ts`, "the formula's estimate") is sent only together with the Captain's Log, which no app sends yet. The coach's server half corrects it (`docs/plans/flip-coach-server.md`, merged on 2026-12-25, its deploy still to come), and the ledger's entry of the coach's switch says since this landing that it must be deployed first.
- **The way back** is a revert of the one commit; there is no switch left. The web app has it within minutes, a phone with its next version. A correction already accepted stays in force and keeps its line with USE THE FORMULA. If the cards themselves were wrong, the repair is USE THE FORMULA on each account that has a correction (`burn_correction_pct <> 0` in `user_profile` names them; the decision log also names those who took theirs back already). Every account is a testing account until the store launch. A write on the server alone does not hold: a phone sends its own percent with every profile change and takes the server's over only at a start, and the calories and macros beside it would keep the cut numbers. After the launch the repair would have to be a change of the app.
- **A phone on an older build** beside the web app sends the formula's target without the correction beside it. The founder's phone gets the same build before a card is accepted on either.
- **Somebody who has had trouble with eating** gets the same card as everybody: the app does not ask, and the note names pregnancy, breastfeeding and a doctor's plan. The founder reads the note on the page.
- **The words of the FULL card** can stand just over the logs' own number: somebody whose logs say 25 % less gets a target 10 % under the formula, which is little less than what they eat already. That is the limit at work, not a fault.
- A free user whose first change is used sees no more N2, and no word that PRO would bring another: no locked card is shown anywhere.

## 7. Mutants
18 breaks on a copy of the tree, each applied alone, the tests of its file run, the file put back. All 18 are caught.

- **How far a change may go (0 to 5):** 20 percent instead of 10 (the rule's own test and the card's), a stored correction
  that lies further out forgotten, or taken as the narrower of the two, one side of the range left at 20.
- **Who is asked (6, 7):** the way back to the formula only for PRO, or without its question.
- **What reaches the list (8):** the calorie card left out.
- **What stands behind the number (9, 10):** the last four weeks never worked out, or worked out for a reading that has no number.

- **After review 1 (11 to 14):** the limit left at 20 when nobody names it, the new guard gone, the same guard for PRO too, the guard also for somebody with a correction in force.

- **After review 2 (15 to 17):** the guard reading the profile once instead of following it, the hold above the formula left at 10, the guard the wrong way round.

Break 10 was not caught at first: nothing a user sees depends on it, because a reading without a number raises no card
before the four weeks are looked at. The case "food on Sundays alone" now asks for it.

## 8. Review 1 (one independent seat, 2026-12-24): what was done with each point
No P0, no P1, 5 P2, 7 P3. **Taken:** what the coach calls the burn (F1, by the coach's own landing); the four things the old ledger note asked of the founder, and the check of OI-281 in both directions (F2); the guard and the honest count of the work (F3); the rows where the limit protects (F4); what a revert does not reach (F5); the extra line of the simulation and its argument (F6); the sentences that still said dark (F8); the case that asks as the app does (F9); the phone on the older build (F11).
**Not taken, with the reason:** the share in force is still rounded to a whole percent before it is compared (F7): the half percent it can be off is less than the 50 kcal a card must move, for every burn a person can have; "over the last 8 weeks" can reach back before the last change (F10b), and the last four weeks alone have to say the same before a card comes; no word for somebody who has reached the limit (F12), because the next step of theirs would be the step to 20, which the founder has not decided; the sentence about hidden burn that is hard to read (F10a) is one the founder reads on the page.

## 9. Review 2 (another seat, 2026-12-24): what was done with each point
No P0, no P1, 4 P2, 8 P3; the code sound, eight breaks of its own, two of them green (and one that changes nothing). **Taken:** the repair in section 6, which would not have repaired anything (G1); the coach's sentence, now a condition in the ledger (G2); what the founder's page did not carry yet (G3); the count of people instead of a mean, on the page too (G4); two tests (G5, G6); the one reader of the pair, and its line in the registry (G7); the reasons in section 8 that did not hold (G8); the words "one tap" (G9); what the check of OI-281 compares and where it is written down (G10); migration 223 as a condition (G11); four sentences elsewhere that became false (G12).
**Not taken:** "Over the last 8 weeks" can still reach back before the last change (G8, second half): the logs of the last four weeks must say the same as the long window before a lowering card comes, and all cards together stay within 10 %.

## 10. The code review (one seat without context, 2026-12-25): 0 P0, 0 P1, 1 P2, 8 P3; 14 breaks of its own, three not caught
The code was found sound; no line of the rule changed. **Taken:** the check of OI-281 and the review itself in the record (the P2); a test for a target that stands between two whole percents further out than 10, for Gentle above the formula, for a reading that rests on the last four weeks alone, and for `hasBurnCorrection`; the simulation holds somebody who stands further out, as the app does; seven sentences in the documents, among them "at most 10 %", which is not true for somebody who stood further out before.
Eight breaks for these, six red. **The two that stay green change nothing a user can meet:** the hold rounded up or down by one percent. One percent of the formula is under the 50 kcal a card must move, so no card comes either way, for everybody who burns less than 5,000 kcal a day.
