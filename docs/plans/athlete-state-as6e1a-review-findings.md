# AS6e-1a: from the Captain's Log to the findings of a Progress Review

Date: 2026-12-24 (v5, after the code review; v4: the AS6e plan had two review rounds and was then split; this part had a third of its own). OI-300. Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` sections 4, 5 (AS6e), 9; `docs/superpowers/specs/2026-10-03-progress-review-design.md` and founder decision 8 (free: one for life, PRO: one per IST month). Built on AS6c (server, live, switched off) and AS6d-1 (safety check). Tier **L** (sentences of an Edge Function; no deploy, no migration, no screen, no call). Execution: inline, in the worktree `as6e1-review-app` together with -1b and -1c (`docs/plans/athlete-state-as6e1b-review-app.md`): none of the three has a value of its own, so they share one pull request, one run of the checks and one code review. Record `docs/plan-reviews/as6e1-review-app.md`.

**One sentence.** One pure function turns what the app already knows about the user into the findings the server writes a review from, says whether there is enough for one, and which safety flags the phone sees.

## 0. The landings of AS6e
| Landing | What |
|---|---|
| **AS6e-1a** (this plan) | Findings, the bar, the phone's own safety flag, the request; eight sentences of the server's contract put right; one fixture both languages read |
| AS6e-1b | The server says where a user stands, and never spends the free review without their yes |
| AS6e-1c | The app without a screen: the facts from the phone's data, the call, one function for what is shown |
| AS6e-1d | The screen, the row on Profile, the switch `enable_progress_review` |
| AS6e-2 | Two or three wordings for each fact, the comparison with the last review, earlier reviews, the button that opens the coach, the setting that turns weight talk off |
| AS6e-3 | What the free review unlocks, the paywall words, and the Predictions surfaces hidden behind the switch |

1b to 1d have their own plan and reviews (`docs/plans/athlete-state-as6e1b-review-app.md`). The switch goes on only after all six.

## 1. The findings (`lib/features/profile/services/progress_review_findings.dart`, pure)
`reviewMaterial(log, goal, ins, logging, protein, todayKey)`: the `CaptainsLog` (training days, lifts, sleep, steps), the `GoalForecastView` (forecast, trend), the weigh-ins, `LoggingConsistency`, `ProteinShortFact`. Out: the findings in the contract's names, the set of `ReviewPart`s with a win or a watch-out (goal, lifts, trainingDays, foodLog, protein), and whether one of them is a strong reading. The facts all have their one function; **what is new are six choices about which of them may be said in a text that is kept for good**, marked (n) and listed in `athlete-state.md`.

| Finding | From | When |
|---|---|---|
| `goal_reached`, `goal_held`, `goal_drifted`, `goal_on_track`, `goal_behind`, `goal_not_moving` | the forecast's kind | (n) at least two weigh-ins in the days the trend looks at (28), the last at most 7 days old (`kMaintainStaleAfterDays`) and at most 3% away from the one before it (`kDropShare`, the number of `rapid_loss`), up or down: the profile's weight has no day, and one weigh-in can be a slip of the finger. The third review tried it: 80 kg, then 70 typed 18 days later, gave "You have reached your goal weight", kept for good. Somebody whose weight really moved by more than 3% between two weigh-ins gets the goal back with the next one. `date` left out beyond the horizon; `gap` without its sign |
| no goal finding | `planOnly`, `none` | a date from the chosen pace says nothing about the user |
| `lift_up`, `lift_down`, `lift_steady` | the lifts the entry LIFT PROGRESS shows | (n) `lift_down` only when the later best set is not heavier: "dropped back from 80 kg x 12 to 90 kg x 5" is no sentence. The log says "down" for it, the review "steady", both with the two sets |
| `training_days` | TRAINING DAYS, known | |
| `logging_good`, `logging_thin` | `LoggingConsistency`, usable, with a good day | (n) good = more than half of its whole weeks meet the app's own ask (`meetsLoggingAsk`: two meals on three days). (n) A **part** only once one whole week met it |
| `protein_even`, `protein_short` | `proteinShortFact`, usable | the same: only once one whole week met the ask. The fact counts a day of one big lunch as full, and would call the breakfast nobody logs the one short of protein |
| `weight_down`, `weight_up`, `weight_steady` | `weightMovementOf` | not for a weight that moves fast: the log prints no rate for it either |
| `usual_sleep`, `usual_steps` | their entries, known | |

**Only what the server takes.** A finding the server leaves out keeps the whole review from being stored (AS6c), on every try. So the phone applies its limits to what a user can have typed: a set of more than 500 kg or 1,000 repetitions leaves the lift out; the lift's name is sent as the server would keep it (braces, line breaks and unseen characters gone, at most 60 long) and once, whatever its case.

## 2. The bar: `reviewReady`
(n) **Three parts, or two with a strong reading among them** (`FactConfidence.high` of the goal's trend, the lifts, the training days or the protein; not of the food log, whose certainty follows the days that went by, not the days with food). One part alone is a review of one line, and a free user has one for life.

| User | The review opens | It says |
|---|---|---|
| logs everything from day 1 | after 14 full days of food (food log and protein), from day 19 with the goal | |
| only logs food | after 14 full days, one week of them with two meals on three days | food log, protein |
| logs lunch alone, and dinner once | never | |
| only trains, three times a week | in week 6 to 8, when a lift has moved | training days, lifts |
| only weighs in | never: one part. The screen says what else counts | |
| starts in week 5 | as if week 5 were week 1 | |
| back after 60 days | nothing is ready; as if new | |

A review that is **reduced** for safety keeps two of the five parts, lifts and training days (`kReducedReviewParts`, the server's `NOT_WHEN_REDUCED`), is not stored and uses nothing up: there one of the two is enough, and the other three do not count. Without that, somebody with a flag and a full food log would have a button that brings nothing.

No date of a first entry is needed: every account has a weigh-in of its first day (the onboarding writes it), so "28 days since the first entry" would have been 28 days since the sign-up. Before the bar is reached 1d shows which parts are ready. The free user is asked once more before the one review is spent, and told how many parts are ready.
Somebody who weighs in once a week has no usable trend, so no finding "on track" or "behind"; reached, held and drifted need two weigh-ins only.

## 3. The phone's safety flag `very_low_intake`
`reviewFlags(profile, ins, days, todayKey)`: the six flags of `reviewSafetyFlags` with the day the goal changed, and the seventh, which only the phone can see. `veryLowIntake`: over the 28 days before today, at least three good logging days (food at two meals or more), and the middle one of them under two thirds of the least the app ever plans (`calorieFloorOf`: 1,200 or 1,500 kcal, so 800 or 1,000).
- **Not the app's full days**: a day under a quarter of the target is none of those, so somebody who eats 450 kcal a day would never be seen.
- **The middle one, not the mean**: one feast does not hide four hungry days, two fasting days a week are not meant.
- **Two meals, not three.** Somebody who logs only lunch and dinner, about 900 kcal, can be meant wrongly. Three meals would miss the people this is about: they skip meals. The price of a wrong flag is a review without goal, weight and food that uses nothing up; its text names no reason (1d).

Diets of 800 kcal and less belong under a doctor's care (NHS). The number is the founder's to confirm before the switch goes on (OQ-L3b, board point 25).

## 4. Sentences that said more than the fact
`supabase/functions/progress-review/contract.ts`; the function is switched off, no review is stored, so the version stays 1. They go out with the next deploy of the function (after AS6d-2, once, with the founder's go; the version before it is saved as `backups/edge_function_payloads/progress-review/v1_63a6b87.json`). Read against the Wardroom voice and the log's own words: plain, no praise beyond the fact, no exclamation mark.

| Code | Was | Is | Why |
|---|---|---|---|
| `goal_held` | You are holding your weight where you want it. | You are close to the weight you want to hold. | the fact is "within 3 kg", beside which the rate can say "going up" |
| `goal_behind` | ... later (slower) than you planned. | ... than your plan. | the pace can be the app's default |
| `goal_behind`, `goal_not_moving`, next step | ... so the next review can say more. | Stay with your plan and keep logging. | a free user has no next review |
| `training_days` | You have a steady training rhythm: {{days}}. Next: Protect your training days: {{days}}. | Your usual training days: {{days}}. Next: Keep your training days as fixed as they are now. | six sessions in eight weeks are no rhythm; "Every day" must fit; the days stood there twice |
| `logging_good` | You logged your food well on ... | On {{good_days}} of {{window_days}} days you logged more than a single meal. | exactly that is counted |
| `logging_thin` | Your food log was complete on ... | You logged more than a single meal on {{good_days}} of {{window_days}} days, so this review can only say part of the story. | the same |
| `protein_even` | All your main meals bring enough protein. | On average, your days of food bring enough protein. | the mean of the full days, not each meal |
| `protein_short` | Your {{slot}} is often short of protein. | On average, your days of food are short of protein. Of your main meals, {{slot}} brings the least. | the same |

## 5. One fixture for both sides
`_shared/testdata/progress_review_requests.json`, written by hand: eight users, for each the request that must come out and the codes the review must hold. `test/profile/progress_review_findings_test.dart` builds each request from the user's own rows through the real facts and compares it; `progress-review/requests_test.ts` sends each through the real `parseRequest` and `composeReview`: nothing left out, the findings unchanged, the kinds as written, every code of the catalogue used. A lift's name with braces, a line break and an emoji, and one that is too long, are in it.
The row of `fn:progress-review` in `coach-one-rule.md` names it as `test:`; `pinned` needs a caller in the app and comes with 1c.

## 6. Tests
Beside the fixture: the edges of every row (7 and 8 days, 27 and 28, one weigh-in and two, tomorrow's; both signs of the gap; beyond the horizon; a plan-only date; a fast weight both ways; the heavier later set; half of the weeks and one more; no good day), the bar for the users of section 2, new accounts of 3, 13, 14 and 19 days among them, the last two weigh-ins 3% apart and a little more, up and down, the flag's edges (998 and 1,000, 798 and 800, two days and three, one meal, today, 28 and 29 days), the names and the limits. 40 mutants on a copy, and 29 more for what the third review changed: six of those were not noticed at first, each has its own line in the test now.

## 7. Documents
`athlete-state.md` (the readers of each fact and the six choices), `coach-one-rule.md`, `sot_registry.yaml` (`server_progress_reviews`: the builder of the request), `naming_conventions.md`, `functionality-flow.md` if it quotes a sentence, `docs/blast_radius.yaml` for the new file, `lib/features/profile/CLAUDE.md`, OI-300. `athlete_state_registry_test.dart` (its lists of readers).

## 8. Known and left
`goal_reached` follows the app's own rule, which calls a target on the wrong side of the weight reached as well; Edit Profile refuses such a pair since OI-191. Two names that differ only in the case of a letter that Dart does not lowercase and the server does (437 of them: Cherokee, Georgian capitals, Adlam and others), or in a Greek final sigma, are one name for the server and two for the phone; the review is then not stored. Hindi and Latin names are not affected (the code review compared every letter).

## Review log
Rounds 1 and 2 read the plan of all of AS6e (v1, v2) and led to the split; what they changed in this part: two weigh-ins for a goal finding, the bar by parts, the days for `very_low_intake`, the server's limits on the phone, the eight sentences.
Round 3 (a fresh seat, this part with its draft): `needs-changes`, 0 P0, 1 P1, 4 P2, 8 P3. Taken: the P1 (a mistyped weigh-in as a goal reached), the bar for one line and for a reduced review, the days worked out inside, a weight that is no number, the character U+0000, the tests its mutants asked for, the documents. Not taken: three meals for `very_low_intake` (section 3).
**The code review** (commit b6450401b, two seats, `docs/reviews/b6450401b-review.md`): one day with two meals among fourteen of one opened the review of a lifetime (P2): the food parts now need one week that met the app's ask. And the words of `protein_short`: the least of the three main meals, snacks are not looked at.
