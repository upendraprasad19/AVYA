# AS4b-1, landing 2: the water target by body, job and training day

Date: 2026-12-23 (v3, after review round 2 and its confirming pass). Replaces D1 to D3 of `athlete-state-as4b1-daily-water.md` (landing 1, merged as #612). Design: AS4b of `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`.
Tier: account (`water_target_service.dart`, `onboarding_provider.dart`). Execution mode: inline, one worktree (`as4b1-water-target`). Two plan reviews, then a code-review seat.
No migration, no Edge Function, no sync file.

## The rule (founder, 2026-12-23)
Asked after a comparison with ICMR-NIN 2020, the US and European figures and a 2022 study: "Should I build it with 40 ml per kg for men, 35 for women and a 5 litre ceiling?" Answer: "ok". The whole of what was put to them:

| Part | Number |
|---|---|
| Per kg of body weight | men 40 ml, women 35 ml; weight counts up to 90 kg |
| At least | men 2.5 L, women 2.0 L, before the additions |
| At work | desk job 0, on your feet +300 ml, physical job +800 ml |
| On a training day of the plan | +500 ml |
| At most | 5 L (the highest the rule can reach is 4.9 L) |
| Not used | urine colour, steps, weather |
| One line in the app | hot days, pregnancy and breastfeeding need more |

| 75 kg | man, rest | man, training | woman, rest | woman, training |
|---|---|---|---|---|
| Desk job | 3000 | 3500 | 2600 | 3100 |
| On your feet | 3300 | 3800 | 2900 | 3400 |
| Physical job | 3800 | 4300 | 3400 | 3900 |

The founder read these in litres with one decimal, as every card shows them. So the weight's part is taken to the nearest 100 ml, a half up (70 kg, a woman: 2450 is 2500): the number on the screen is the number needed (2625 would read `2.6 / 2.6 L` with the goal still open).

It replaces the numbers of 2026-05-04 (35 ml per kg for all, +500 every day at 4 or more training days a week, +300 for an active lifestyle, 2.5 to 4 L).
**No flag.** The app has no release users, the change is one the founder asked for with its numbers, and it is outside the areas of CLAUDE.md §4.6. Going back is a revert.

## The defect inside it (diagnose doc in this landing)
The rule reads `lifestyle_activity == 'active' || 'very_active'`. Every writer stores `desk_job`, `lightly_active` or `very_active_job` (onboarding: `plan_screen.dart:548-579` through `BmrCalculator.lifestyleFromActivityLevel`, `onboarding_provider.dart:120,464`; Edit Profile: `edit_profile_screen.dart:1172`; the coach's notes: `daily-snapshot`). So the 300 ml was never given (live, 2026-12-23: 25 of 50 profiles should have had it). The tests use the reader's words. Same class as `calculateBmr` readers of the past: the test's fixture must hold a writer's word.

## What exists
- `WaterTargetService`: `currentTargetMl()` (own target, else `computeFromProfile`), `setUserOverride`, `hasUserOverride`, `floorMl`, `ceilingMl`.
- Readers: `waterTargetProvider` (Home, water sheet, hydration card, Nutrition ring, History, Profile dot, rest-day sheet), the edit sheet (the service itself), and two writers of `profile['water_target_ml']`, which nothing reads.
- `isStripTrainingDay(calendarDayStatusOf(row, …))`: the app's one rule for "a training day" (done, planned or missed on the week strip). A `moved` or `dropped` row reads as no row, a row skipped today as none.
- History judges every day against today's one number.

## D1. The service
- `computeFromProfile(Map profile)` keeps its signature and is the number of a **rest day**: `max(round100(min(kg, 90) × perKg), minimum) + job`. `days_per_week` is no longer read; `gender` is.
  - `gender`: `'male'` in any case is a man; `female` and any other word take the women's numbers, as `calculateBmr` does; absent is a man, the default of onboarding and Edit Profile.
  - `lifestyle_activity`: `desk_job` 0, `lightly_active` 300, `very_active_job` 800; absent or any other word 0. The coach's extraction can store a word unchecked (`daily-snapshot/index.ts:499`).
  - The weight as today: absent is 70; a NaN throws, as the recorded cells say.
- `trainingDayMl = 500`. The rule cannot pass 4900, so it has no clamp; a test holds the highest number under `ceilingMl` (5000), which is the limit of the user's own target.
- **The own target.** Stored and read in one fixed range, 2000 to 5000 (`ownFloorMl`, `ceilingMl`), so `setUserOverride`, `hasUserOverride` and `currentTargetMl`'s guard agree and a change of gender never drops a number the user typed. The edit sheet offers from `minimumFor(gender)`, 2500 or 2000. A man's own 2200, set before the change, stays until he edits it; the sheet then shows it out of range, with the reset.
- `({int restMl, int? ownMl}) numbers()`: both, in one read. `restMl` is 2500 without a profile; `ownMl` is the stored number if it is in the range, with or without a profile, else null. `currentTargetMl()` goes; its one caller was the edit sheet.

## D2. The day
- `stripWeek`'s inner function becomes `stripDayOf(rowFor, date, now)` in the same file, which `stripWeek` maps: one row read and one rule for the strip and the water. On a phone east of India both then read the same row (that the strip's day is a day off there is OI-397, which gets a line).
- `water_day.dart` (new, nutrition/services, pure): `bool? planTrainsOn(String day, rowFor, now)`. The key becomes `DateTime(y, m, d)`, the local midnight `stripWeek` hands to the same `getScheduleForDate`, so the row and `isToday` are the strip's in every zone. It gives true for done, planned or missed, false for a rest row, null for none (no plan, an ended plan, a moved, dropped or, today, a skipped row). `int waterOn(numbers, bool? training)` = own, else rest + 500 when training.
- Providers (`nutrition_provider.dart`), each with the `'<anon>'` guard:
  - `waterNumbersProvider`: `numbers()`; watches weight, gender and job of the profile and the restore tick. The edit sheet invalidates this one.
  - `waterTodayProvider`: `({int ml, bool? training})` for today; watches the numbers and the calendar week (whole: every workout write, plan change and midnight give a new list; a status alone could stay equal). `training` is null with an own target. The number and the sentence come from one build.
  - `waterTargetProvider` keeps its name and type: `ml` of it.
- `planDaysReader(ref)` is `planTrainsOn` for one build of a provider: a row that cannot be read gives null, reported once a build, not once a day.
No path of the app writes `skipped` any more (`markWorkoutSkipped` has no caller); an old row counts as the strip draws it.

## D3. What the user reads
- Under the bar of the hydration card and in the water sheet, one line each: `Training day: 500 ml more than a rest day.` / `Rest day: 500 ml less than a training day.`; nothing when `training` is null.
- In the water sheet, under it, always: `Hot days, pregnancy and breastfeeding need more.` EDIT TARGET is in the same sheet.
- The edit sheet starts from `waterTargetProvider`; range line, steppers and SAVE take the minimum of the user's gender (all its static uses, `water_quick_sheet.dart:317-335, 360-361, 401-402`); it says `Your own target counts every day, training or rest.` SAVE of a number left alone still stores nothing (c8e4f1), but one the user typed or stepped back to is stored: on a training day they may want today's number for every day.
- Home opens the LOG WATER sheet as a plain modal sheet, which stops at 9/16 of the screen; two more lines would not fit a small phone. It gets one door, `showWaterQuickSheet` (as tall as it needs, inside the safe area, and it scrolls).
- The rest-day sheet states own, else the rest-day number: a rest row never has the addition, so it needs no day. It opens for past and coming rest rows too, so `Use today to recover well.` becomes `Use the day to recover well.` and `sleep tonight` becomes `sleep`.
- The glasses: eight of 375 ml are 3 L, full before a target of 3.5 L is met. The card draws `(target / 375).ceil()` of them, 6 to 14, all filled once the target is met, else one for each 375 ml (the drink that meets the target can so fill two, and the tap that takes one glass back can empty two). `WardGlassGrid` keeps the cell size of eight columns, `(width − 7 × 6) / 8`, and starts a new row after eight. A tap does what it does now.

## D4. Nutrition History
`judgeDays` takes an optional `int Function(String day)? waterTargetOf`; `JudgedDay` carries `waterTargetMl` (0 without it). The history provider passes `waterOn(numbers, planTrainsOn(day))`; it watches `waterNumbersProvider` and the calendar week in place of `waterTargetProvider`, so an own target saved with today's very number still changes the past days. `hitOf`, `hitStats`, `buildTrendSeries`, the hit section and the day sheet read the day's number; their `waterTargetMl` argument and the field of `NutritionHistoryData` go. `weekOnTarget` and the other callers of `judgeDays` pass nothing and read no row.
A weekly bar's target is the mean over the days its value is taken from (`countsFor`); a week without any keeps the line, with the mean of all its days.
Words: `days at your water target`; `Water is compared with each day's water target.`
The cost, measured with ten years of days, each with a row and a meal, on the loaded build machine in debug mode: 33 to 53 ms for the 3,650 rows, in a build of 59 to 99 ms once warm. It is built when a screen that shows it is open; a workout write is one more reason to build it, and none happens on that screen.

## D5. The stored number
`profile['water_target_ml']` (onboarding, `recomputeDerivedTargets`) is the number of a rest day; onboarding passes `gender`. Nobody reads it; the notes in both files are put right. The database column's comment stays as it is: a comment is not worth a migration.

## Not touched
The coach (it states no target; AS6a hands it the day's facts), `PatternDetector`'s alarm for under 2 L on three days, the 250 / 500 ml buttons, steps (AS8).

## Tests (each mutated once)
- Pure (`water_target_service_test.dart`, rewritten: it holds the old numbers and the reader's words): the 75 kg table; 45 to 130 kg for both, 70 and none among them; never less for a heavier person; each writer's word, `active`, absent; `other`, `Male`, absent; the minimum before the job; the highest number; the own range.
- Real Hive, real providers (`water_target_refresh_behavioral_test.dart`, extended): a woman's profile saved by the real onboarding, and a job tapped and saved in the real Edit Profile (`edit_profile_target_impact_test.dart`), get the job's addition; planned, done, missed, rest, moved, dropped, no row; finishing an unplanned workout; midnight; a change of gender and of the job; an own target, and one equal to today's number, as History sees it; a man with a woman's own number; signed out; no plan; a row that cannot be read, reported once.
- Screens: the sentences and their absence; the heat line; the real SAVE of 2000 by a woman and its refusal for a man; the glasses and their fill at 2.0, 3.0, 3.5 and 4.9 L, one drink before and at the target, the grid at the width a 320 point phone gives it; the whole sheet on a low screen; the rest-day sheet with an own target, and without one while today is a training day.
- History: a training day and a rest day judged each by its own; the run; the weekly mean with water logged on two of seven days, and on none; a past day that changes; the day sheet; the words.
- `planTrainsOn` of a day key against the strip of its week, over a year of days with rows of every state; the strip's own tests unchanged. Run by hand under `TZ=Asia/Singapore` too (2026-12-23): it passes there.
- **Existing tests this changes:** `target_inputs_characterisation.json` (recorded again after the change, unlike its header says of the first time; the diff: 496 water values, no other), `server_on_target_parity_test.dart:112`, `nutrition_history_writer_to_reader_test.dart`, `nutrition_history_v2_test.dart`, `nutrition_history_screen_test.dart`, `water_target_behavioral_test.dart`, `water_target_writer_to_reader_test.dart`, `water_target_typing_test.dart`, `signed_out_provider_rebuild_behavioral_test.dart` (two new providers), `hydration_card_layout_test.dart`, `train_logged_so_far_behavioral_test.dart`. Unchanged and still green: `athlete_state_registry_test.dart`, `log_action_row_and_hydration_sheet_test.dart`.

## Docs
SoT `water_target` (rule, ranges, new readers, its `regression_test`, which names a file that does not exist), NUT-15 / NUT-16, `sync.md:666`, `naming_conventions.md:445`, `strip_training_day` (moved lines, a new reader), nutrition, core/services and wardroom CLAUDE.md, athlete-state.md, the design's acceptance 11, the design's §3 row and AS4b, OI-706, OI-397, the old plan's landing 2 marked replaced.

## Limits, stated
The sign-up also offers OTHER, which the founder's table does not name: it takes the women's numbers, as in the calorie rule (told to the founder with the landing). While a new phase is built, or a past week's plan is changed, a day can lose or gain its 500 ml.
A workout outside the plan counts once it is saved: the target then rises by 500 ml, and a goal already met can open again. A workout done early for a later day counts on that later day, as the strip shows it. Who weighs over 90 kg gets the number of 90 kg. The heat is one sentence, not a number. The past is judged with today's weight and job, and its hit rate changes once with this version. On a phone whose plan rows did not come back every day is a rest day. Who steps up and back in the edit sheet and saves makes that number their own: it no longer follows the weight until RESET. History's calorie split calls a day a training day when a workout was logged; the water goes by the plan, so a missed day has the addition it showed on that day.

## Reviews
**Round 1 (two seats, on v1): needs-changes.** A: 2 P1, 5 P2, 6 P3. B: 2 P1, 8 P2, 6 P3. Both: the own target of 2.0 L was offered but stored as 2.5; a full target left a glass empty; the 5 L clamp in the rule could never act; tests not named. A: the strip's today cell and a true India day are different rows on a phone east of India (now one read for both); an own number dropped by a change of gender. B: History lost its watch of the profile and the own target; the weekly mean over days without water; one report a day for ten years of days.
**Round 2 (a fresh seat, on v2): needs-changes, 0 P0, 0 P1, 6 P2, 8 P3**, each a sentence, a test or a small fix: the rest-day sheet's number had no test on a training day; "no profile" read as if an own number went with it; the LOG WATER sheet was too tall for Home's modal; today's number could not be made the own one; the day key's zone was not said; History's watch of the week had no test.
**Confirming pass (the same seat, on v3 and the code): converged**, 0 P1, 0 P2, 4 P3: two tests named as changed that are not, the drink that fills two glasses, and the own number after a step up and back, all said above.
