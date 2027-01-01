# AS4a-5: the ask to log, for someone whose weight stands still and whose food log is too thin to say why (N6) (dark)

Date: 2026-12-24 (v3, after two reviews). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, §4 row N6, AS4a item (6). Built on AS4a-4 (`docs/plans/athlete-state-as4a4-burn-cards.md`), same switch `enable_burn_correction`, default OFF. Execution: inline, one worktree. Tier `account`. No migration, no sync file, no Edge Function. Not built, and the founder is asked to drop it: the stored outcome of an accepted calorie change (design criterion 7). Nothing reads it, and it can be worked out at any time from what is stored and synced already, the accept with its day and the weigh-ins after it.

**One sentence.** When the weight does not move toward the goal and the food log cannot say why, the app asks for food on three days a week.

## Cut from v1, and why (questions for the founder; nothing here waits for them)
- **N1** (a lower target from the weight alone, for someone who does not log). The weight alone cannot tell a burn that is off from food that is not what the target says; a card that guesses would lower the target of people who eat over it. What that gives up: someone who burns less than the formula, weighs in and will never log. Until the founder answers it stays a code without a rule.
- **N5 from the weight alone** (the way back for someone who stopped logging). It needs an accepted correction first, so 14 good logging days, and then no logs; by the first reviewer's runs it would call one correct correction in five too deep within nine weeks, and an illness week does it at once. The line USE THE FORMULA is there for that person. AS4a-4's ship-dark row made the flip wait for this unit because of that card: the row, that plan and the design's N5 row now say what is built and that the founder is asked.
- With both, the second weight rule, its windows and its simulation go.

## D1. The rule (pure, `burn_proposal.dart`): `logAskDue(...)`
N6 when ALL of these hold:
1. the forecast the app shows says `ForecastKind.notMoving` (`goal_forecast.dart`: a goal to lose or gain, a target not reached, a usable trend, and no clear movement toward the target, the other way included). It is the sentence of Home and of the Journey card once `enable_one_forecast` is on; so `enable_burn_correction` goes on after that one, and the ship-dark row says so. No second rule for a weight that stands still;
2. the burn is shown to this user (`dailyBurnProvider` is not null: an adult with a date of birth and a height, not underweight) and its reading is `needsMore` for want of FOOD: `foodDays`, `weekend` or `spread`. Not `uneven` (that user logs), not `weighIns` or `lastWeighIn` (the forecast would not be `notMoving`). `spread` can also name the weigh-ins of the longest window; where the forecast knows that the weight stands still, those of the last four weeks are enough, and what those weeks lack is food;
3. the last two blocks of `loggingConsistency(...).weeks` do not BOTH meet the ask: `!(two.length == 2 && two.every((w) => meetsLoggingAsk(w) && w.weekendGoodDay))`. They are the two 7-day blocks that end yesterday, calendar weeks only on a Monday; so an uneven logger may see the card go and come back as the blocks slide. Accepted: it is an ask, and an answer holds it 14 days.
It is asked where no calorie card is raised, and only when the target has not changed for 28 days, by an accept or by a way back (N2's own rest; the 14 days of AS4a-4 are for the card back to the formula alone). The rest stays in front of it: "your weight has not moved lately" said ten days after a new target is the claim the rest exists to stop. So `burnCandidateProvider` keeps its order, and N6 is the answer where it returns nothing today for want of a rule (`p == null`). Someone whose N5 is raised for a changed job answer has no N6 beside it, also after "stop".
An accept or "not now" holds N6 for 14 days (founder decision 17; the catalogue is unchanged), "stop" until TURN ON. It is no calorie change, so `calorieCardRests` does not count it. A user who says yes and logs nothing gets it again after 14 days, until they stop it; accepted.

## D2. Who gets it
PRO, and a user whose first correction is still free (`firstCorrectionFree`, AS4a-4): the ask leads to that correction. Not a user without PRO who has used it: it would lead to a card they cannot take. That a free user gets this ask is on the founder's list to confirm (default as here, the switch is off). New user: nothing before about three weeks of weigh-ins (the trend needs a window of 20 days); the entry DAILY BURN counts from day one either way, for everyone.

## D3. The card
- Why: `Your weight has not moved toward your goal lately, and your food log cannot show why yet.` ("toward your goal" is true for who loses and who gains, and when it moved the other way.)
- What: `Log food in two or more meals, on 3 days a week, one of them at a weekend. After about 5 weeks of that, your logs can show about how many calories keep your weight level.` (The log's own words, `burnTells`; never "you burn", the number is in logged calories. 14 good days at three a week: the second reviewer's runs of the food bars give day 32 to 34.)
- Note: `Nothing in your plan changes.`
- Button: `LOG 3 DAYS A WEEK`. After it: `Noted. Your Captain's Log counts the days, under What's coming.`
- Before and after: none; no "gentle". "Too much" on the reason sheet holds it 14 days like "not now".
`proposal_copy.dart` imports nothing from features, so the numbers come in as parameters: `kGoodLoggingDaysAskPerWeek`, and the weeks as `ceil(kBurnMinFoodDays / kGoodLoggingDaysAskPerWeek)`.
On Home (one card) N6 stands before N3, N4 and the training cards, by the catalogue's order: for someone who hardly logs, it is the card the others wait for.

## Structure
`burnCandidateProvider`: flag, tier and own logs, rest, burn, `burnProposalOf`; a card: as now; none: `logAskDue` and the N6 proposal, key `n6`, empty payload (nothing to undo, nothing measured). The weeks come in as ONE bool, `ref.watch(nutritionHistoryProvider.select(...))` over the pure function, so a logged meal rebuilds nothing until the answer changes (the provider does not read the history today). The forecast's kind the same way.
`proposal_cards.dart`: the accept of N6 records (`_ => record()`), then shows its line: a case of its own.

## Files, pins, tests
Changed: `burn_proposal.dart`, `proposals_provider.dart`, `proposal_catalogue.dart` (`availableTo`: N6 like N2 while the first is free), `proposal_cards.dart`, `proposal_copy.dart`; the design (rows N1, N5 and N6, the list of landings, criterion 7), the plan of AS4a-4 (its flip line), `athlete-state.md` (rows of the forecast and of the logging ask), `sot_registry.yaml`, functionality flow, naming (N6 the card, not the "N6" of `ai_snapshot_builder.dart`), `ship_dark_pending_review.yaml`.
Pins that move: `athlete_state_registry_test.dart` (the readers of the logging facts), `proposal_engine_test.dart` (`availableTo` over all codes), `test/widgets/wardroom/ward_button_label_fits_test.dart` (its list is by hand).
Tests, each mutated once:
- the pure rule: each condition alone switched off; every kind; every gap, from real days and weigh-ins through `dailyBurnOf`, not hand-made readings; the two blocks: none, the newer, the older, both, one block alone, a user of 7, 10 and 15 days;
- the provider: the calorie rest (a new target 13, 14 and 27 days ago: no N6), free with the first one unused and used, PRO, signed out, no burn shown, the switch off, a meal logged that changes no answer rebuilds nothing;
- Hive to screen: weigh-ins that stand still for four weeks (enough for the real trend) and a thin log give the card; the tap records it, says its line and changes no target; 14 days later it is back;
- the words and the constants agree.

## What a user sees
Someone who weighs in and hardly logs, and stands still: after about three weeks of weigh-ins the ask, again two weeks after each answer, and "stop" ends it. Nothing else changes.
