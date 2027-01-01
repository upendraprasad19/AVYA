# AS4a-1: what the user burns, as a Captain's Log entry (plan v5, converged: three reviews, two confirming passes)

Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` §5 AS4a and §6. Founder, 2026-12-23: "ok" to starting AS4a after the three AS4b landings, then, after "we should also think from the angle that we are trying to sell the app. Will a user wait for 8 weeks?", "ok" to four parts: (1) the calorie card comes as soon as the evidence is clear, weeks 4 to 8; (2) the learning is visible from day one, free for everyone; (3) a "What's coming" list; (4) a free user's first correction is free, once. Built on `39fd79156`. Execution mode: inline, worktree and branch `as4a-burn-correction`. Dark behind the existing `enable_captains_log`: no new switch, no migration, no deploy, nothing stored, nothing sent. The code goes on top of pull requests 617 and 618.

**One sentence.** From the user's own food logs and weigh-ins: about how many logged calories a day keep their weight level, as a range that narrows, and before that how far the learning is.

## The four landings of AS4a

| Landing | Holds | Live change |
|---|---|---|
| **4a-1 (this plan)** | the fact, its range, its progress, one Captain's Log entry | none |
| 4a-2 | "What's coming": the progress of every entry, sorted by how near it is, and where Home points to it | none |
| 4a-3 | the input `burn_correction_pct` in the one derivation; push, restore; ADR-0012 | one migration, the founder's own go |
| 4a-4 | the cards N1, N2, N5, N6; accept, revert, outcome; the comparison with the formula; the safety limits; the free first correction | none |

Only 4a-1 is up for review here. It must give 4a-4 what it needs (the estimate, its error, what is missing, the window used) and decide nothing for it.

## What is there today (verified at `39fd79156`)

- `weightTrend` (`lib/core/utils/weight_trend.dart`) is the one smoothed rate: two half medians over 28 days, bars and all. It has no window parameter and gives no error of its rate.
- `isGoodLoggingDay` (`lib/features/nutrition/services/nutrition_history.dart`): food in two or more slots. `nutritionHistoryProvider` holds every day since the first, with its totals.
- `goalChangeDayKey` (`goal_change_stamp.dart`): the day the goal last changed; the trend never looks before it.
- The Captain's Log: an entry is a `CaptainsLogKind`, its state, its confidence and its reading (`captains_log.dart`), worded in `captains_log_text.dart` from `CaptainsLogCopy`, built in `captainsLogProvider`. Home announces a new entry by its title only.
- Nothing in the app compares logged food with the change of weight.

## D1. The trend gains a window and an error

`weightTrend(..., int windowDays = kWeightTrendWindowDays)`, and one more field in `WeightTrend`: `double? kgPerWeekError`, the standard error of the rate. Every result for 28 days is what it was, plus the new field.

- `kgPerWeekError = 1.25 * sqrt(sE^2 / nE + sL^2 / nL) / (centreGapDays / 7)`, rounded as the rate. `sE`, `sL`: the root of the sum of squared distances of the half's weigh-ins from the line with the window's own rate through that half's middle point, over `n - 1`. 1.25: a median scatters by a quarter more than a mean (for large samples; a little too wide for 4 to 6 values). Null when there is no rate.
- It is the scatter of THIS user's weigh-ins: a noisy scale widens it, daily weighing narrows it. A user who types the same number each time gets 0; D2's own term then stands alone.
- `high` asks for a full window of `windowDays`, no longer of the constant.
- Its one caller, `goal_forecast_view.dart`, passes nothing. No server or coach copy of the trend exists.

## D2. The rule

New pure file `lib/features/profile/services/daily_burn.dart`:

`DailyBurn dailyBurnOf(List<NutritionDay> days, List<(String, double)> ins, {required String asOfKey, String? sinceKey, List<int> windows = kBurnWindows})`

For each window of 56, 42 and 28 days that ends on `asOfKey`, the longest first, until one gives an estimate:

1. **The trend.** `weightTrend(todayKey: asOfKey, windowDays: n, sinceKey: ...)`. Its `fromKey` and `toKey` are the window really looked at (a goal change cuts it). `length` is their distance plus one, never under 0 (a goal changed after `asOfKey`). The halves part at `fromKey + length ~/ 2`, as in the trend.
2. **Food days.** The days from `fromKey` up to the day BEFORE `asOfKey` that are a good logging day (`isGoodLoggingDay`: food in two or more slots) with finite calories above 0. Nothing else is asked of a day, so the count is the one the `FOOD LOGGING` entry speaks of. A key that is no day is skipped, a repeated one counts once, the last.
3. **The bars**, in this order; the first that fails is what is `missing`: 14 food days; 8 weigh-in days; a weigh-in in the last 7 days; 2 food days on a Saturday or Sunday; `spread`: 6 food days in each half, 2 on other days, and the trend's own bar (4 weigh-in days a half, the halves' middle days 10 or more apart), which makes the trend usable.
4. **Too fast.** `weightMovementOf` is `fastDown` or `fastUp` (more than 1.5% of body weight a week): this window gives nothing, the next is asked.
5. **The usual day.** `(5 * mean(weekdays) + 2 * mean(weekend days)) / 7`: who logs mostly on weekdays is not read as eating like that all week.
6. **The estimate.** `kcal = usual day - kgPerWeek * kcalPerKg / 7`. `kcalPerKg` is the formula's one constant (7700), made public in `BmrCalculator`.
7. **Its error.** `own^2 = (kgPerWeekError * 7700 / 7)^2 + V * ((5/7)^2 / nWeekday + (2/7)^2 / nWeekend) + (kcal * 0.12 * (14 / centreGapDays)^1.5)^2`, `V` = the squared distances of the food days from the mean of their own group, summed over both groups, over `n - 2`. The last term is a tuned constant, not a derivation: it stands for what the user's own numbers cannot show (water in the first weeks of a new target, a monthly cycle that falls on the two halves, days not logged). 12% of the estimate at four weeks, 4% at eight. Powers of 1 and 2 instead of 1.5 change the hit rates below by 3 to 7 points.
8. **Low days.** A food day under half of the user's middle food day was a low day or was not finished; nothing in the log tells which. So the range spans both readings: `half = (usual day without them - usual day) / 2`, a group (weekdays, weekend days) with nothing else keeping its own; `kcal += half`, `error = own + half`. No day is left out of the count.
9. **Does not fit.** When even the upper end of the shown range (D4: `kcal` plus the error, at least 10%) is under 800, or `kcal` is over 6,000, there is no number, and no shorter window is asked: no adult holds a weight on that, so food or a weigh-in is wrong. Nothing nearer can be told from the logs alone: a woman of 50 kg with a desk job burns about 1,250 and logs 1,130 of it, and a man who burns 2,400 and logs half of it gives the same number. (v3 held the middle against the app's floor of 1,200 or 1,500, which hid a third of such women and told them their logs did not add up; the upper end against the floor still hid 36% of them, against the user's own resting burn 25%.) That no number under the app's floor is printed is the entry's business (D4).

Result: `({DailyBurnState state, FactConfidence confidence, double? kcal, double? errorKcal, double? kcalAsLogged, int foodDays, int weighInDays, int windowDays, String asOfKey, bool lowDaysWiden, DailyBurnGap? missing})`.

- `state`: `known`; `doesNotFit`; `tooFast` when at least one window passed the bars and all that did moved too fast; else `needsMore`. `kcal`, `errorKcal` and `kcalAsLogged` are set only when `known`. `kcalAsLogged` is the estimate before step 8: 4a-4 must not take the shifted middle for the point estimate of a user who fasts.
- `confidence`: `high` when the error is at most 10% of the estimate, else `medium`; `notEnoughData` without an estimate. `lowDaysWiden`: the error is over 10% of `kcal`, and without the part of step 8 (`error - half`) it is not; both against the final `kcal`.
- `foodDays`, `weighInDays` and `windowDays` (the length really used) are those of the window that answered (`tooFast`: the longest that was); with `needsMore` those of the longest window, whatever bar it fails: the user's progress, with its `missing`.
- `windows` is there for 4a-4, which asks the wrapper below for the last 28 days alone. `dailyBurnHalfRange(kcal, error)` is the one place that knows the 10%.

**One reading a week.** `DailyBurn dailyBurnThisWeek(...)`, same arguments with `todayKey`: the reading as of this week's Monday (`mondayOfDayKey`) while it is `known`, else the one as of today. So a first range comes the day it can and may still move until Sunday; from the next Monday on it changes once a week. A goal changed since Monday cuts Monday's window to nothing, and today answers. Nothing is stored: who comes back after ten days gets Monday's reading if its bars held then, else today's. Both functions throw on a key that is no day (`dailyBurnOf` checks it itself, for `weightTrend` answers such a key with a trend without a window); the provider's guard turns that into a `failed` entry.

**What the number is.** The calories the user would log on a day that holds the weight. Someone who logs a share `1 - u` of the food gets `burn - u * intake`: exact when the weight stands still, too high by `u` times the deficit while it falls. For the usual 10% of forgotten food and a 20% deficit that is 2%; for a user who logs 60% it is 14%. So the line says "your logs suggest", never "you burn".

### Why these numbers

Simulation `docs/plans/athlete-state-as4a1-sim.py` (this rule, step by step, with the weekly reading and the shown range of D4; seeds fixed; the range as computed, before D4 leaves out or raises an end), 1,000 users a row, a look every day. Unless the row says otherwise: the formula off by 10% (one standard deviation), 6 to 14% of the food not logged, a tenth of the logged days with one meal forgotten, one in twenty half logged, days that vary by 15%, weigh-ins that scatter by 0.6 to 0.7 kg, 1 kg of early water at a 500 kcal deficit.

| User | First range: day (one in ten later) | width, holds the truth, middle off by | Day 56: width, holds, off by | No number at day 56, %: too few / too fast / does not fit | An end moves by 100, by 300 or more |
|---|---|---|---|---|---|
| logs 7, weighs 7 | 20 (21) | ±24% 88% +15% | ±10% 96% +2% | 0/0/0 | 18%, 3% |
| logs 5, weighs 3 | 25 (31) | ±24% 86% +6% | ±10% 86% +1% | 0/0/0 | 17%, 5% |
| with a cycle | 25 (32) | ±25% 67% +4% | ±11% 85% +1% | 0/0/0 | 18%, 5% |
| logs 4, weighs 2 | 33 (45) | ±20% 86% +3% | ±11% 83% +0% | 6/0/0 | 17%, 4% |
| logs 3, weighs 1 | after 56 (after 56) | ±15% 84% -0% | ±12% 84% -1% | 67/0/0 | 14%, 2% |
| fastest pace | 26 (34) | ±22% 77% +14% | ±10% 76% +5% | 0/1/0 | 17%, 5% |
| maintains, +20% weekends | 25 (30) | ±26% 81% -8% | ±11% 64% -8% | 0/0/0 | 17%, 4% |
| logs weekdays only | after 56 (after 56) | - | - | 100/0/0 | -, - |
| gains | 25 (31) | ±28% 71% -14% | ±11% 53% -10% | 0/0/0 | 17%, 4% |
| one day in seven half logged | 25 (32) | ±26% 92% +4% | ±12% 88% -2% | 0/0/0 | 17%, 5% |
| one in three half logged | 25 (31) | ±29% 87% -3% | ±15% 78% -8% | 0/0/0 | 18%, 5% |
| one fast day a week | 25 (32) | ±27% 90% +11% | ±13% 84% +7% | 0/0/0 | 18%, 5% |
| two fast days a week | 26 (34) | ±29% 93% +14% | ±17% 80% +12% | 0/2/0 | 18%, 5% |
| logs 60% of the food | 25 (31) | ±27% 67% +21% | ±11% 52% +12% | 0/0/0 | 17%, 4% |
| does not log big days | 25 (32) | ±24% 88% +3% | ±11% 83% -3% | 0/0/0 | 17%, 4% |
| formula 20% high | 25 (30) | ±27% 82% +5% | ±11% 79% -3% | 0/0/0 | 17%, 4% |
| women of 45 to 57 kg, desk job | 25 (31) | ±35% 82% -2% | ±13% 73% -4% | 1/0/0 | 17%, 3% |
| creatine, +1.5 kg day 40 | 25 (31) | ±24% 86% +6% | ±11% 56% -9% | 0/0/0 | 17%, 5% |
| moves 15% less from day 42 | 25 (31) | ±24% 86% +6% | ±10% 32% +16% | 0/0/0 | 17%, 5% |
| burn falls 10% in 12 weeks | 25 (31) | ±24% 83% +8% | ±10% 82% +4% | 0/0/0 | 17%, 5% |

- A range that is right about two times in three is what one standard error means; ordinary users are above that, at first and later.
- **Where it is wrong, and stays so for weeks:** a change in the last weeks (creatine, a new scale, far less activity) is averaged into a long window, and the range then holds the truth in 32% and 56% of the cases; a user who logs 60% of the food (52%), whom nothing in the logs tells from a small woman who logs well; the first range of a new cut leans high and of a gain low, because water moves first; and one who maintains or gains and forgets meals reads up to a tenth low. 4a-4 must ask that the last 28 days agree with the long window before it changes a target.
- With the reading taken anew each day an end of the range moved by 100 kcal or more on nearly half of the days. Once a week it is one day in six, by 300 or more on one day in twenty-five.
- Tried and left out: five windows instead of three (no better on any figure); leaving out the low days (it misreads weekly fasts), or counting them like any other (v3: with one logged day in three half finished the range held the truth in 37% of the cases at day 56, with step 8 in 78%; test accounts log such days often, OI-706); a floor for food days at 0.8 of the resting burn (it cut real low days of a hard deficit); 20 food days and 12 weigh-ins (no better, 5 to 10 days later); a straight-line fit over all weigh-ins (ranges 10 to 20% narrower that hold less often).
- Published, reported from memory of the abstracts and a search, not re-read in full: Hall and Chow, Am J Clin Nutr 2011 (PMC3127505), daily weights for more than 28 days for a 95% range under 300 kcal a day of a CHANGE IN INTAKE; Heymsfield and others, Metabolism 2012, a lost kilogram holds fewer than 7,700 kcal in the first weeks.

### What OI-706 asked this plan to settle

(1) A good logging day need not be a complete one: the number is in logged calories and is compared with the log. (2) The food window is cut from the trend's window and ends the day before it does; `loggingConsistency` has a fixed 28 days and is not read. (3) The bar is not the ask. The app asks for 3 good days a week; this entry needs 14 in up to 8 weeks, 2 of them at a weekend, so who does what is asked has it in the fifth week. The design's row (3 a week for 4 weeks, a weekend day included) is changed to this.

## D3. The provider, and who gets the entry

`dailyBurnProvider` in `lib/features/profile/providers/daily_burn_provider.dart`, `Provider.autoDispose<DailyBurn?>`: the token first (`'<anon>'` gives null), then the Hive owner, then `userProfileProvider.select(...)` of a record of the three answers it needs (shown or not, the floor, the goal's day), so that a write of anything else rebuilds nothing, then the newest weight of `goalForecastProvider`, then `nutritionHistoryProvider` for the days, the weigh-ins and today (it follows meals, weigh-ins, a restore and the rollover). One provider because 4a-4 reads the same record. `captainsLogProvider` watches it in one arm (null: the entry is left out), so a throw fails this entry alone; `retryCaptainsLog` invalidates it.

`double? burnShownFromKg(Map profile, DateTime now)` (the weight from which on the entry is shown, null for none; the provider compares the forecast's current weight, because a weigh-in from Health Connect does not reach the profile) in `lib/features/profile/services/calorie_safety.dart` (new, pure, total: a value of a wrong type is a missing one):

- 18 or older by `ageYearsOn` (the app admits people from 13); no readable date of birth: no;
- a height from 100 to 250 cm (the profile editor's bounds) and a weight; and a body mass index of 18.5 or more, unless the goal is to gain (`storedGoalOf(profile)`, then `FitnessGoals.of(goal).deltaMult > 0`; the old goal strength reads as Build; no goal is no gain): who eats a lot and does not gain is the one this entry helps most, and a thin person who wants to lose is the one it must not.

Everyone else has no such entry, not even its progress: a bar that fills and never opens misleads. The same file will hold 4a-4's stricter rule, who may get a card that LOWERS calories (design section 6); its thresholds, and this one, go to the founder there (OQ-L3b), before any switch is turned on.

## D4. The entry

`CaptainsLogKind.dailyBurn`, after `weightDirection`. Title `DAILY BURN`.

| State | When | Line | Detail |
|---|---|---|---|
| known | | `By your logs, your weight holds at about 1,900 to 2,900 kcal a day` | `Worked out from 17 good logging days and 12 weigh-in days in the 28 days up to 21 Dec. This is not your calorie target.` and, while `medium`, one more sentence (below) |
| known | the lower end is under the app's floor | `By your logs, your weight holds at about 1,300 kcal a day or less` | the same first sentence, then `This is not your calorie target, and not a limit on what to eat. Food or drinks that were not logged make this number too low.` |
| needsMore | `foodDays`, `weighIns` | `Learning what you burn: 9 of 14 food days and 5 of 8 weigh-ins.` | `A food day has food at two or more different meals.` |
| needsMore | `lastWeighIn` | `Learning what you burn: it needs a weigh-in from the last 7 days.` | none |
| needsMore | `weekend` | `Learning what you burn: it needs food from two weekend days.` | none |
| needsMore | `spread` | `Learning what you burn: enough days, but it needs them spread over more weeks.` | none |
| needsMore | `uneven`: the error is over a third of the estimate in every window | `Learning what you burn: your days differ too much for a number yet.` | `Whole days of food and steady weigh-ins bring it.` |
| noPattern | too fast | `Your weight is moving too fast to read what you burn.` | `It reads again when the weeks are steadier.` |
| noPattern | does not fit | `Your logs and your weight do not add up to a number.` | `The usual causes are food or drinks that were not logged, or a meal logged twice.` |
| failed | a throw | as the others | |

- The range is `kcal` plus and minus the error, at least 10% of `kcal` either way, each end to the nearest 100. No reading claims better than 10%. No number under the app's own floor is printed (1,200, for men 1,500, as `calculateTargets` has it today for every other gender word; moved to `BmrCalculator.calorieFloorOf(gender)`; the provider hands it over): the rounded lower end under it is left out, the rounded upper end under it is raised to it, and `or less` stays true. That line has its own second sentence and no other (seat C: alone, it could be read as a cap by a reader who eats too little); its chip follows the error like every other.
- The date is the reading's own (`asOfKey`).
- The sentence of a `medium` reading: `Some of those days hold under half of your usual food. If food is missing there, logging it narrows this.` when `lowDaysWiden`, else `The first weeks are rough; more logging narrows it.` in a window under 56 days and `Uneven days keep this wide; steady logging and weigh-ins narrow it.` in the longest.
- The progress shows at most the need (`14 of 14`).
- The chip: `ROUGH READING` while `medium`, `GOOD READING` when `high`, never `STRONG`; none for `noPattern`, as a fast weight has none. `_chip` decides by kind.
- `captains_log.dart` only maps the state; the rule decides it.
- Free for every user. No verdict and no advice: a suggestion is 4a-4's. No comparison with the formula: the Nutrition tab and the coach state the stored burn, and a second one here would differ from it by some tens of kcal; 4a-4 compares, once, with the stored one.
- Home's notice names it `daily burn`, once, like the others.
- The coach states no such number, so rule 25 asks for no port and no row.

**Day 1, week 1, week 4.** On day 1 `0 of 14 food days and 1 of 8 weigh-ins` (today's food counts tomorrow), after a week about `5 of 14` and `3 of 8`, and in week 3 or 4 the first range. After that it narrows week by week, for a free user as for a PRO user.

## Limits, stated

- One meal a day never makes a good logging day, so such a user stays at `0 of 14`, and the detail says why. A weekly fast logged as one meal is no food day and lifts the number by about 8%; one logged as two meals is a low day of step 8: the middle then lies about 7% high with one such day a week and 12% with two (v3: 2 and 3%), inside a range that holds the truth as often as before (84% and 80%), and the reading stays a rough one.
- A user who does not log the days of overeating gets a number a few percent low.
- Only a change of goal cuts the window (`goal_changed_at`; written by the profile writer once `enable_goal_change_stamp` is on, by the coach's goal change already today). A change of pace does not.
- Near a body mass index of 18.5 the entry can come and go with the morning weight. Home announces it once.
- Pregnancy, and a history of eating trouble, are not known to the app. The entry gives no advice and prints no number under the app's calorie floor.

## Tests (each red before the code)

- `test/core/weight_trend_test.dart`: every existing case equal, the new field aside; the error by hand for two small sets; 0 for weights on a line; a 56-day window and its `high`; `sinceKey` inside it. The record literals there, in `test/features/profile/captains_log_test.dart` and in `test/profile/goal_forecast_test.dart` get the new field.
- `test/profile/daily_burn_test.dart` (pure; every day of the fixture passes its `mealSlots`): a user with a known burn is found within its error; each bar one below and at it, and the order of `missing`; the halves when `sinceKey` cuts the window; `sinceKey` on and after `asOfKey`; no food day at all; the day of `asOfKey` left out; the longest window that passes, then the next; a fast 56 days over steady 28; weekday-heavy logging; ten years of days, a repeated key, a key that is no day, NaN and negative calories; the three terms of the error one at a time; low days: both readings spanned, half of the middle day and one less, a group of nothing but low days, `lowDaysWiden` true and false; the upper end one under and at 800 and for a wider range, 6,000 and over; the weekly reading: Tuesday to Sunday give Monday's, a first reading on a Wednesday, a goal changed on Tuesday, a meal added on Tuesday gives an equal record, Monday `known` while today does not fit and the reverse, a today that is no day.
- `test/utils/bmr_calculator_test.dart` (or the file that holds the floor today): `calorieFloorOf` for male, female and any other word, and `calculateTargets` still clamped at 1,200 and 1,500 (the characterisation fixtures).
- `test/profile/calorie_safety_test.dart`: 17 and 18 on the birthday, no date, an unreadable one, 18.4 and 18.5, the three goals, the old words and an unknown one, no height, no weight, wrong types.
- `test/contracts/daily_burn_writer_to_reader_test.dart`: real meal writes and real weigh-ins through the providers to the entry's exact lines; a meal, its deletion, a weigh-in, a profile change and a restore rebuild it; account switch; signed out; the entry left out for a 17-year-old; Sunday to Monday through the day rollover changes the entry once; a profile write of another key does not rebuild the provider.
- The Captain's Log tests: counts of entries (`captains_log_test.dart` 8 to 9, `signed_out_provider_rebuild_behavioral_test.dart` 5 to 6, with the new provider), every loop over `CaptainsLogKind.values` (`captains_log_announced_test.dart`, `captains_log_news_slot_test.dart`, `captains_log_screen_test.dart`, `captains_log_provider_behavioral_test.dart`), every state's words and chip, 320 to 430 wide, text scale 1.0 and 2.0.
- `test/contracts/athlete_state_registry_test.dart`: `daily_burn.dart` may call `weightTrend`, import the trend and the confidence type, and name `isGoodLoggingDay`; `captains_log.dart`, `captains_log_text.dart` and the providers may import `daily_burn.dart`; `dailyBurnOf` computes the burn and `dailyBurnThisWeek` alone calls it; the constant 7700 and the floor have one home each.
- A measure of the DART rule on simulated users (kept as `athlete-state-as4a1-measure.dart.txt` with its log), run once through the memory-capped wrapper on 1,000 users a row with a fixed seed: the first six rows, the three with low days and the small women, each within 4 points of the table's hit rates and 2 days of its first day (Dart draws other users than Python; the draw alone moves a rate by about 1.2 points).

## Docs in the same commit

`docs/architecture/athlete-state.md` (rule rows: weight trend with its second reader, daily burn and its weekly wrapper, the good logging day's reader; the fact; the paragraphs that leave the burn's bar to AS4a; the Captain's Log paragraph), `docs/sot_registry.yaml` (concept `daily_burn` with the provider and the entry as readers, and its behavioral test), `docs/naming_conventions.md` (daily burn, burn error; the logging ask's row says the bar is four blocks), `docs/blast_radius.yaml` (the three new files at `account`, as their siblings), `lib/features/profile/CLAUDE.md`, functionality flow, the design's burn row and AS4a, OI-706 (what is settled; it stays open), the ship-dark entry of `enable_captains_log`, the plan-review record. Then the code review and its file, as for every landing of this tier.

## Review log

**Seat A (code), v1: changes needed**, 0 P0, 3 P1, 9 P2, 3 P3. All taken: the count pins and record literals (A1, A2), the halves (A3), the window's real length (A4), day 1 (A5), "your target is built on" (A6), the guard round the formula (A7), too fast per window (A8), `missing` (A9), the bounds and NaN (A10), the registry's allow-lists (A11), the weekend day (A12), retry (A13), the chip (A14), what restarts the count (A15).

**Seat B (numbers and health words), v1: changes needed**, 0 P0, 4 P1, 5 P2, 3 P3. Taken: the half-day floor misread weekly fasts (B1); what under-logging does (B2); the shown range is at least 10% either way, the limit after a change is stated and 4a-4 must compare the two windows (B3); teenagers and the underweight (B4); "do not add up" (B5); the first weeks (B6); hundreds instead of fifties (B7); a tuned constant (B8); the slope named (B9); "not a target" (B10); sources (B11). Its trial of a straight-line fit (B12) agrees with the half medians.

**Seat C (a fresh one), v2: changes needed**, 0 P0, 0 P1, 10 P2, 9 P3. v3 takes its smaller version: the formula, its 40% check and its sentence go to 4a-4 (C2, C4, C5, C16, half of C14), three windows instead of five (C12), no rule for unfinished days at all (C3b, C11), so the count is the neighbour entry's (C6). Also taken: one reading a week (C1, its measured option, without the delay it cost); the six gaps of D2 (C3); the caution in the line itself and the app's floor (C7); a gain goal keeps the entry under 18.5 (C8); the missing edits (C9); a tolerance for the Dart measure (C10); a narrower watch (C13); the words (C14); the chip by kind (C17); `windows` (C19).

**Seat C, confirming pass on v3: changes needed**, 0 P0, 0 P1, 2 P2, 9 P3. v4 takes all: the app's floor no longer decides whether there is a number, only what is printed (V1, V3; the reviewer's fix, the floor against the upper end, was measured and still hid 36% of small women); half-finished days are common, so they get their own rows and step 8 (V2); the goal words (V4), the record in `select` (V5), the date instead of "Monday" (V6), the wrapper's `windows` and the registry's rule (V7), other genders (V8), the measure's size (V9), the missing tests (V10), `kcal` under `doesNotFit` (V11), the detail as a sentence.

**Seat C, confirming pass on v4: converged after small text fixes**, 0 P0, 0 P1, 1 P2, 6 P3, all taken in v5: what step 8 does to fast days is stated with its measured numbers, and the record keeps `kcalAsLogged` for 4a-4 (W1); the `at most` line says it is no limit, and the low-day sentence speaks of missing food (W2, W3, W7); the base of `lowDaysWiden` (W3); the table's note (W4); who throws, and which ends are rounded (W6). W5 found the script and D2 the same, step by step.

**The Dart measure** (`athlete-state-as4a1-measure.dart.txt`, `.log.txt`, 1,000 users a row): the app's own code against the table, nine rows, every hit rate within 4 points and every first day within 1 (one in ten: within 2).

**The code review (2026-12-24, on 25ad15fe3)**: 0 P0, 0 P1, 2 P2, 8 P3, all folded: the newest weight decides who sees the entry, a bound on the height, a ceiling on the range, the line itself says what the number is, and the words of a long window (`docs/reviews/25ad15fe3-review.md`). The table above holds the words as shipped.
