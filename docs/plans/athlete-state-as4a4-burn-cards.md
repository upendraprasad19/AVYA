# AS4a-4: the calorie card (N2), the card back (N5), and the way back to the formula (dark)

Date: 2026-12-24 (v3, after three independent reviews). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS4a items (4) to (9) and (12), §4 rows N2 and N5, §6. Built on AS4a-1 (the reading), AS4a-2 and AS4a-3 (the stored correction and its one setter), which merge first. Behind `enable_burn_correction`, which needs `enable_proposals` and `enable_goal_change_stamp` (all default OFF). Execution: inline, one worktree. Tier: `account` (`docs/blast_radius.yaml`: profile services and providers), so record and B-pass. No migration, no sync file, no Edge Function.
**Not in this unit:** N6 (ask for more logging), which is AS4a-5; every card from the WEIGHT ALONE (N1, and N5 for someone who stopped logging: a 28-day trend right after a change is mostly water, and N1's own 28 days are too short by simulation), which the plan of AS4a-5 cuts and the founder is asked to drop; and the outcome event at day 28, which nothing reads and the founder is asked to drop too (which must read `payload.back`: a way back voids the accept before it). **Dropped after review C: UNDO THE LAST CHANGE.** USE THE FORMULA restores everything in one tap, and N5 steps back by itself.

**One sentence.** When the user's own logs say, clearly enough, that their weight does not go as planned because it holds on another number than their target assumes, one card offers the target that fits, one tap sets it, and one tap takes it back.

## What exists (read on the AS4a-3 tree, 2026-12-24)
- `dailyBurnProvider`: this week's reading (`kcal`, `errorKcal` = one standard error, `kcalAsLogged`, `windowDays`, `asOfKey`, a state) for an adult with a height whose newest weight is not under a body mass index of 18.5, or who wants to gain (`burnShownFromKg`).
- `UserProfileNotifier.setBurnCorrection(pct, {basis, expected, stillOwner})` writes `burnCorrectionPatch`; the same pure function gives a card its numbers. It answers `unchanged` before it looks at `expected`, so a tap whose record failed can be repeated. Nothing calls the setter yet.
- `openProposals` / `heldBack`, `raisable`, `ProposalCards.onDecide` (PRO gate, then the write, then the record), `_ownLogsAreBack`, `ProposalDecisionStore` (synced, `pulled`).
- Every stored calorie target comes from `targetsFor` (the coach's goal switch too, `tool_dispatcher.dart:1625-1634`): there is no hand-set target to protect. A stored one can lie a little off today's number (the 2 kg weight band, a second phone); a card starts from what is stored and ends on what the formula gives.

## D1. The rule (pure, `lib/features/profile/services/burn_proposal.dart`, `burnProposalOf`)
In: the profile, this week's reading, the 28-day window of the same day, the newest weight, the least the app plans, now. Out: the change or null. A reading with a number that is none, a target of a wrong type or a missing answer give no card. An answer of a wrong type (a height as text) stops the whole target derivation today, for every screen; here the provider catches it, reports `burn_candidate` and shows no card.

`f` = the formula's burn, `b` = the burn the target stands on, `c = b/f - 1`; all for the weight the stored targets stand on, as `burnCorrectionPatch` uses.
1. **How far.** `x` = the milder of `kcal` and `kcalAsLogged` (nearer to `b`; `b` between them: no card); the card's sentence names this one. `d = x/f - 1 - c`, `s = errorKcal/f`. Clear when `|d| >= max(0.05, z * s)`; `z` 1.7, and 2.5 for a raise that ends above the formula (the water a new diet loses reads as a high burn).
2. **The weight says so.** The weekly change of the window that answered (`DailyBurn.kgPerWeek`, new) against the one the target plans, `p = (dailyCalories - b) * 7 / kcalPerKgBodyWeight`: less only over `p + 0.1` kg a week, more only under `p - 0.1` (`kForecastFloorKgPerWeek`). Decision 20 stands: the pace never changes, and whoever's weight goes as planned or faster is not told to eat less.
3. **The last four weeks do not object** (AS4a-1 asked this of us). `DailyBurnView.lastWeeks` (new): the 28-day window of the same day when a longer one answered. Moving too fast: no card. A number that is not at least 5% of `f` on the card's side of `b`: no card. No number: no objection. Not asked of a raise back toward the formula.
4. **Less only on whole logs.** No card that lowers when weekend days were logged less than half as often as the others (`DailyBurn.weekendsThin`, new: who leaves the big days out reads as burning little), or when the usual logged day (`kcalAsLogged` plus the weight change in kcal) is under the least the app plans: who logs 1,150 is not asked for 1,200.
5. **How much.** `d * 0.01 / (0.01 + s^2)`: the less sure, the smaller. At most 10 points a card and ±20 in all, whole percent.
6. **The way back is N5**: `d` toward the formula from a correction in force. It never passes 0, has no Gentle, is open to everyone.
7. **Worth it**: 50 kcal or more off the stored target, in the card's direction. At the least the app plans a cut changes nothing: no card.
8. **Gentle**: half the step in whole percent, for N2 where Full moves 100 kcal or more. After "too much" the next N2 offers that half alone.
9. **Who may be asked to eat less** (`lessCaloriesFromKg`, `calorie_safety.dart`): an adult with a readable date of birth and a height, whose NEWEST weight is at a body mass index of 18.5 or more, whatever the goal; and for a goal to lose, no target weight under 18.5. Whoever is not, or has no known weight, but stands on a correction under the formula, gets N5 to 0 at once, with or without a reading. A "stop" on N5 holds for this card too: it is listed under the stopped suggestions with TURN ON, and the line below keeps its way back.

The numbers 1.7, 2.5, 0.05, 10 and 0.1 were chosen on the simulation below, not derived. Thresholds and their sources (OQ-L3b, the founder confirms before the flip): 18.5 is WHO's line for underweight in adults; the adult age of 18 is the app's own choice, as the formula and the index are for adults; the least the app plans (1,200 and 1,500) and the 1% a week bound are unchanged and stand in `calculateTargets`.

## D2. What it does for whom
`docs/plans/athlete-state-as4a4-sim.py`: N users a row, 26 weeks, every card accepted in full, the rules above but 9 and Gentle. "Right" is the burn in the user's own LOGGED calories, because the target is held against the log.

100 users a row. "First card by": the share of all users, and of those whose formula is off by 15% or more, in week 4 / 6 / 8 / 12 / 26. "Distance": how far the target's burn lies from the right one from week 8 on, with the formula alone and with the cards. "Turned round": users with a second correction in the other direction.

| Person | First card by, all | Off by 15%+ | Cards a user, turned round | First card the wrong way | Distance, formula and cards | Correction at the end: middle, lowest, highest |
|---|---|---|---|---|---|---|
| logs 7, weighs 7 | 8/19/31/39/53% | 23/53/70/83/93% of 30 | 0.7, 2% | 0 of 53 | 13%, 7% | -8, -20, +10% |
| logs 5, weighs 3 | 9/19/29/45/64% | 23/47/70/90/97% of 30 | 0.9, 1% | 0 of 64 | 12%, 6% | -10, -20, +10% |
| with a cycle | 13/24/33/41/58% | 22/50/75/84/91% of 32 | 0.7, 1% | 0 of 58 | 12%, 7% | -9, -20, +10% |
| logs 4, weighs 2 | 3/14/30/50/69% | 7/27/57/87/93% of 30 | 1.0, 6% | 1 of 69 | 12%, 6% | -10, -20, +10% |
| logs 3, weighs 1 | 0/3/9/28/57% | 0/10/17/50/87% of 30 | 0.7, 1% | 0 of 57 | 12%, 9% | -9, -20, +10% |
| logs everything | 4/12/26/45/57% | 17/67/83/92/100% of 12 | 0.9, 14% | 1 of 57 | 8%, 4% | +0, -20, +20% |
| fastest pace | 5/9/16/32/51% | 13/20/40/57/73% of 30 | 0.6, 1% | 0 of 51 | 13%, 9% | -4, -20, +10% |
| slow pace | 9/26/33/48/73% | 20/57/67/90/100% of 30 | 1.0, 3% | 1 of 73 | 12%, 6% | -10, -20, +10% |
| maintains, +20% weekends | 18/40/54/70/80% | 40/73/93/97/100% of 30 | 1.2, 4% | 1 of 80 | 11%, 4% | -10, -20, +10% |
| gains | 18/37/52/61/75% | 37/67/83/90/100% of 30 | 1.0, 1% | 3 of 75 | 11%, 5% | -10, -20, +10% |
| one day in three half logged | 3/7/14/24/34% | 7/20/37/47/57% of 30 | 0.4, 0% | 0 of 34 | 12%, 10% | +0, -20, +0% |
| two fast days a week | 0/0/0/0/0% | 0/0/0/0/0% of 30 | 0.0, 0% | 0 of 0 | 13%, 13% | +0, +0, +0% |
| logs 60% of the food | 0/1/1/1/2% | 0/1/1/1/2% of 98 | 0.0, 0% | 0 of 2 | 42%, 42% | +0, -10, +0% |
| formula 20% high | 33/68/88/95/98% | 35/73/92/97/99% of 92 | 1.7, 0% | 0 of 98 | 29%, 14% | -19, -20, +0% |
| formula 20% low | 2/3/8/14/25% | 0/0/17/30/39% of 23 | 0.3, 2% | 0 of 25 | 10%, 8% | +0, -10, +10% |
| formula right for all | 0/0/2/7/29% | 0/0/0/0/0% of 0 | 0.4, 13% | 0 of 29 | 2%, 2% | +0, -10, +0% |
| women of 45 to 57 kg, desk job | 0/0/0/0/0% | 0/0/0/0/0% of 42 | 0.0, 0% | 0 of 0 | 13%, 13% | +0, +0, +0% |
| creatine, +1.5 kg day 40 | 9/19/48/82/85% | 23/47/87/93/97% of 30 | 1.3, 12% | 5 of 85 | 13%, 5% | -10, -20, +10% |
| starts low carb on day 40, -2.5 kg water | 9/19/21/28/66% | 23/47/53/60/93% of 30 | 1.0, 9% | 1 of 66 | 12%, 8% | -10, -20, +1% |
| moves 15% less from day 60 | 9/19/29/66/93% | 23/47/70/90/97% of 30 | 1.5, 2% | 0 of 93 | 24%, 13% | -18, -20, +0% |
| does not keep to the target | 9/20/24/37/51% | 23/47/53/67/73% of 30 | 0.7, 2% | 0 of 51 | 13%, 8% | -4, -20, +10% |
| leaves the big days out, formula right | 0/0/0/1/11% | 0/0/0/0/0% of 0 | 0.1, 0% | 0 of 11 | 1%, 1% | +0, -10, +0% |
| leaves the big days out | 2/4/6/8/16% | 0/0/3/7/20% of 30 | 0.2, 0% | 0 of 16 | 12%, 11% | +0, -20, +0% |
| logs less and less (-25 points), formula right | 0/0/5/33/86% | 0/0/0/0/0% of 0 | 1.0, 8% | 0 of 86 | 18%, 12% | -10, -19, +0% |
| logs less and less (-25 points) | 10/19/29/44/55% | 23/43/67/80/80% of 30 | 0.6, 1% | 0 of 55 | 27%, 22% | -9, -20, +10% |

- **Logs less and less** (25 points over half a year): the target follows the log down, as it must when it is held against the log: who writes down three quarters of the food and eats up to the target eats a third over it. If they log fully again the reading turns within a window and N5 comes; the least the app plans holds meanwhile. A cap of 10 in all was considered and not taken: it leaves whoever is 20% off half corrected. **This is the founder's to decide, and the switch waits for it** (ship-dark row).
- **Small women with a desk job** get no cut: their plan already stands at the least the app plans.
- **Creatine, a new scale**: see the row; the four-weeks check catches most, a wrong card is taken back by N5 or by the line.

## D3. Who gets it, and when
- `needsWeeklyCheck` is unchanged (N2 PRO, N5 everyone). **The first correction is free, once** (founder, 2026-12-23): `availableTo(code, {pro, firstCorrectionFree})` stays pure and in the catalogue; `firstCorrectionIsFree(decisions)` (no accepted N1 or N2) in `burn_correction_accepts.dart`. `firstCorrectionFree` is a required argument, so a new caller has to decide; the two test files that call the pure functions follow. Its three callers (`raisable`, `_mayAsk`, `stoppedProposalsProvider`) pass both, and `onDecide` asks the same function with `pro: false` in place of `needsWeeklyCheck`. The card tells a user without PRO: `Your first one is free.`
- Two phones offline, or an app that dies between the write and the record, can give a second free one: accepted.
- Day 1: the entry DAILY BURN with its count and "What's coming". Week 4 to 8: the first card for whoever's formula is far off, free or PRO. After it a free user keeps the correction, the entry, N5 and the way back; the locked next card is AS6e.
- **Rest** (`calorieCardRests`): after the target changed, by an accept or by a way back, N2 waits 28 IST days, N5 14 after a step (the design's 14 days; 28 after another N5). Then each code's own "not now" days as ever.

## D4. The card and the accept
`burnCandidateProvider`: flag, `_mayAsk(n5)` (the weakest: own logs back), rest for N5, then the reading, the newest weight, the profile; rest again for the code that came out; `try` with telemetry `burn_candidate`. The walk over the logs is cached in `dailyBurnProvider`; the rule itself is arithmetic, so following the whole profile costs nothing. One provider, one calorie card at a time; AS4a-5 must keep that. (Since AS8b N7 is a second card that moves the target: both can stand, and the answer to one rests the other.)
Key `n2:<asOfKey>:<pct>` (`n5:` likewise, the Monday for rule 9).
`Proposal` gets `gentlePayload` and `note` (what holds for every answer; the card shows it under the changes). Payload: `value` (pct), `basis`, `was_pct`, `was_basis`, `kcal_before`, `kcal_after`, `why`, `window_days`: no estimate of the burn (health-derived, OI-310). `was_*` is the STORED pair (`change.was`), also one at rest, because the setter compares with that. An accept while a pair is at rest replaces it: the newest answers count.
In `onDecide` the write is chosen by code BEFORE the gate (`accept()`), and the gate wraps it only for a card this user would not get without PRO: a free first N2 and every N5 write too. `_setCalories`, shaped like `_planShorter`: `written`: drop the derived surfaces, say the number the profile now holds, `_recordAfter`. `unchanged`: the same, unless the log's last calorie accept already is this pair (another phone's): then nothing more is recorded. `changedSince`, `refused`, a throw: nothing recorded, one line that says so. `otherUser`: nothing.

## D5. The line and the way back (`widgets/burn_correction_line.dart`, in the Captain's Log under the suggestions)
For a stored correction, for every tier, with the cards' switch on or off. It names the percent in force (`burnShareInForce`, which today's answers can move), not the stored one.
- **USE THE FORMULA** asks first, in a dialog with the two numbers, and hands the setter the pair the dialog spoke of (`expected`).
- It records `notNow` on N2 with `{back: true, was_pct, was_basis}`; `stop` again where the user had stopped it. The rest above counts it for every calorie code. Not the log's unused kind `revert` (AS3b-1, D1.5): that one needs the id of an accept, which a correction from another phone or a lost record does not have, and the engine does not read it, so the card would come back the next day. It is what TURN OFF on the Diet Plan screen does too.
- After an accept that ends at 0 nothing is stored: no line, and the sentence after the tap does not speak of a way back.

## D6. The switch
`BurnCorrectionFlag` (`configBox['enable_burn_correction']`, one toggle in the dev panel). OFF: no candidate. It also needs `GoalChangeStampFlag`: without the stamp a new goal does not restart the window, and the weight of the old goal would be held against the pace of the new one. The stamp is on the device only: after a reinstall the window can reach into an older goal until AS6d syncs it (design item 9). The burn is the same whatever the goal; what can be wrong is the sentence about the weight. The `target_history` fallback is not built: its entries are dated by the recompute, not by the goal.
Ship-dark row: the flip waits for the founder's words, the thresholds, the cap of rule 5, their yes to leave out the cards from the weight alone (someone who took a cut and stopped logging has only the line), and OI-281's device check, which also measures the card's length on a small phone.

## Words (the founder confirms them before the flip)
- Reason: `Over the last 8 weeks your weight came out higher than planned. By your logs it holds at about 2,050 kcal a day; your target assumes 2,300.` (`lower` for a raise). A number under the least the app plans is not printed: `By your logs it holds on less than the 2,000 kcal a day your target assumes.` (`more` for a raise), nor a burn under it that the target stands on: `By your logs it holds at about 1,450 kcal a day, more than your target assumes.` To the nearest 50.
- Rule 9: `Your calorie target stands under the formula. The app asks that only of adults whose weight, and target weight, are not low for their height.`
- Full, Gentle: `1,843 kcal a day (now 1,985)`; at the least: `1,200 kcal a day, the lowest the app plans (now 1,310)`.
- Note: `Your goal and pace settings stay. Carbs and fat follow; a saved diet plan stays as it is.` On a card that lowers also: `Not for pregnancy or breastfeeding, or if a doctor set your food.` Without PRO on N2 also: `Your first one is free.`
- After: `Your target is now 1,843 kcal a day. The way back is in the Captain's Log.` On the formula only the first sentence.
- Line: `Your calorie target follows your own logs: it is made for a burn 8% under the formula.` At rest: `You changed your job answer, so your calorie target is on the formula. The 8% learned before counts again if you change it back.` Where the formula has caught up with it: `Your calorie target follows your own logs. At the moment they say the same as the formula.`
- The dialog: the two numbers, and at rest also `The 8% learned before is given up.`

## Files and pins
New: `burn_proposal.dart`, `burn_correction_accepts.dart`, `burn_correction_flag.dart`, `burn_correction_line.dart`, the simulation. Changed: `daily_burn.dart`, `daily_burn_provider.dart`, `burn_correction.dart`, `calorie_safety.dart`, `proposal_catalogue.dart`, `proposals_provider.dart`, `proposal_card.dart`, `proposal_cards.dart`, `proposal_copy.dart`, `captains_log_screen.dart`, `dev_panel_screen.dart`.
Pins that must follow: `athlete_state_registry_test.dart` (importers and callers), `target_recompute_call_site_gating_test.dart` (who passes the body-fat switch), `proposals_flag_off_identity_test.dart` (`StoppedProposals` stays last), `signed_out_provider_rebuild_behavioral_test.dart`, `proposal_pro_gate_test.dart`, `proposal_engine_test.dart`, `proposal_decisions_behavioral_test.dart`, `one_forecast_flag_off_identity_test.dart`, `ward_button_label_fits_test.dart` (the new labels), `docs/blast_radius.yaml` with its test, the `DailyBurn` and `DailyBurnView` literals.
Docs: sot_registry (`burn_correction` gets writers and readers), naming, functionality flow, ship-dark, `athlete-state.md` and `profile/CLAUDE.md` ("all but n5 and r1" is no longer the whole rule), the design's AS4a paragraph, OI-706.

## Tests (each mutated once)
- Pure: every rule on both sides of its bound and in both directions; each goal; the least; crossing 0; 10 and 20; the age, the index and the target weight; damaged values; every other state; a correction in force that differs from the stored percent.
- **One rule in two languages**: the simulation writes cases (inputs and the answer of its `step()` with the guards) to a fixture; the Dart test asks `burnProposalOf` the same: D2 speaks of the app's rule.
- Hive to screen, on a fixed day: weeks of real logs and weigh-ins, the card on Home and in the log, Full and Gentle; the stored profile and the Nutrition target equal what the card said AND differ from before; the free first N2 and an N5 that WRITE without a gate; the second N2 gated; PRO lapsed; `pulled` false; a pair at rest; `changedSince`, `unchanged` twice, a throw, an account switch during the write; two taps; the rest of 14 and 28 days; the way back with its record and no card the next day; a restore on a second phone; the switch off.
- The pins above and every test that scans `lib/`.

## Left open, on purpose
A diet strategy that sheds water (Low carb, Keto) with the same goal: the app keeps no day of that change, so it cannot hold the card back. The row "starts low carb" shows what it does: 1 of 66 first cards the wrong way, 9% of users turned round, and the target's burn ends 8% from the right one instead of 6%. A death between the write and the record leaves a correction without its record: no rest, and a second free card.
Pregnancy, breastfeeding, illness and eating trouble are not known to the app: the note and rule 4 are what it can do. The coach is not told (AS6a).
