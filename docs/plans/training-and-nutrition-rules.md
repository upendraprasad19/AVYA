# AS8a: a day with many steps raises the water target

Branch `training-and-nutrition-rules` · tier M (`water_target_service.dart` is `account`) · execution mode: inline · design AS8 (`docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`) · the founder's word of 2026-12-27: build it now, not after the launch. AS8b (a deficit with falling strength) is its own unit with its own plan.

## 1. What a user sees

You walked 12,400 steps today. The water target goes up by 300 ml, and the line under the water bar says so: "12,400 steps today: 300 ml more." At 15,000 it is 500 ml. On a day of few steps nothing changes and nothing is said. Whoever set a target of their own keeps it. Free, for everyone, from day 1; somebody without step sync sees no change.

## 2. The rule

One more part of `WaterTargetService`'s rule, worked out from the steps of the day:

| Life outside training (profile) | 300 ml more from | 500 ml more from |
|---|---|---|
| at a desk (`desk_job`, none, any other word) | 10,000 steps | 15,000 |
| on your feet (`lightly_active`) | 15,000 | 20,000 |
| physical work (`very_active_job`) | 20,000 | 25,000 |

- It never goes above 5 litres with everything in it: that is the founder's ceiling of 2026-12-23. Today's rule reaches 4.9 at most; only a heavy man with a physical job on a training day meets the ceiling.
- **Why these amounts.** 5,000 steps are about 50 minutes of walking. By the equation for water turnover (Yamada and others, Science 2022; 1,076 ml for one whole step of activity level) the energy of it, some 150 to 200 kcal for 75 kg, moves about 0.1 of that step: about 110 ml, in an average climate. In heat walking costs 0.4 to 0.7 litres of sweat an hour and more. About 250 ml for a band of 5,000 steps lies between the two, given from the start of the band on, and it is half of what a training day gets for about an hour of harder work. The first step is 300 and not 250: every part of the target is whole hundreds, because the screens show litres with one decimal and the number read must be the number needed (review 1).
- **Why these borders.** Under 10,000 steps is the ordinary day the 40 and 35 ml for each kilogram already cover. A job on your feet has 300 ml in the target already and a physical one 800, for just these steps: their borders are higher, so that nothing is counted twice.
- **Not a personal average.** "More than your usual" would give a person who always walks 14,000 steps nothing. The body does not care what is usual.

## 3. The change

1. `WaterNumbers` gets `stepsFrom` (the first border of this user), worked out in `numbers()` from the same stored word as the job's part. `waterStepsMl(int steps, int stepsFrom)` (pure, `water_target_service.dart`): 0, 300 or 500.
2. `waterOn(numbers, training, {required int moreMl})` (`water_day.dart`): own target, else the least of 5,000 and rest day + training + `moreMl`. `required`, so that no caller forgets it.
3. `waterStepsProvider` (new): what today's steps add, 0 with an own target. It watches `todayStepsProvider.select(...)`, so that what watches it hears of a border and not of every step. `waterTodayProvider` adds it.
4. `nutritionHistoryProvider`: today's part from `waterStepsProvider`, the number the card has. **A past day has no part for its steps.** The phone tells more steps for it later (`StepsReread`, up to 14 days), so a day the user had met could turn into a missed one and end a run (both reviews). Without it a day can only turn from short to met at midnight, by up to 500 ml, and never back.
5. `WaterDayLine`: the sentence of the steps after the one of the training day; alone when the plan says nothing about today; nothing with an own target. It says what the steps really add: less where the ceiling holds (`waterTodayProvider.stepsMl`). A rest day says how much a training day really has more: 500 ml, less at the ceiling. EDIT TARGET opens without today's steps in the number and says so, as an own target counts on every day. The steps are shown with the app's thousands mark.
6. The rest-day sheet keeps the number of a rest day without steps: it opens for coming days too.

## 4. What must stay

- Under the first border every number is the one of today, for every weight, gender and job (a table over the old fixture).
- The goal can open again: at 9,900 steps the bar is full, at 10,000 it asks for 300 ml more. The same holds today when a workout is added to the plan. The line says why.
- An app that is open all day sees the change with the next read of the phone (OI-776: on each return to the app).

## 5. Not done

- Heat, urine colour: as decided on 2026-12-23.
- Steps made in the workout itself count twice on a day of running (a run of 40 minutes is about 6,000 steps): with 500 ml for the training day it can be 300 ml too many. Left: a glass of water, on the safe side, and never over 5 litres.
- The coach states no water target (`docs/architecture/athlete-state.md`), so there is no second place for this rule.

## 6. Proof

Pure: the borders for each word, one step below and on them; the ceiling; the old table unchanged. Real Hive and providers: steps that cross a border change Home's target, the card, the dot and the line, and steps that do not cross one rebuild nothing; history leaves the steps of a past day out; an own target; signed out. Breaks on a copy. A picture of the line with and without a training day.

**Done.** Fifteen breaks on a copy, each red: the first border one step late (2 red), the second (3), never 500 ml (3), a job on the feet read as a desk (4), a physical job as a desk (1), the profile not asked for the job (3), no ceiling (1), the steps not added (4), added on top of an own target (1), today without its steps (1), the history not told of today's (1), no word about the steps (2), no line without a training plan (2), a word on every day (2). With the answers to the reviews twelve more, each red: the numbers stand in the record.
