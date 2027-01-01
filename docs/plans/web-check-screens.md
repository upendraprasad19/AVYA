# Web check, screen fixes (founder's check of 2026-12-30)

Execution: inline. Tier M. App code only: no schema, no server, no live change.
Scope: observations O1, O2, O4, O10, O11, O12, O13. The other observations (coach, delete a log,
Home reminder, burn food-day rule, review depth) are separate units.

## 1. Burn card (O1, O2)
`plannedBurn` (captains_log_copy.dart:205-210) says "from your height, weight, age and activity"; with body
fat on file BMR uses neither height nor age. No inputs are listed any more.
Text keeps its opening: "For now the app plans with about 2,700 kcal a day (an estimate)[, learned from your
earlier logs]." The second sentence, by stored goal token, gated on `FitnessGoals.isKnown`:
- lose_fat: "Your target is 2,091, lower so that you lose weight."
- build_muscle, strength: "Your target is N, higher so that you gain."
- general_fitness, recompose: "Your target is N." (no reason claimed)
- "lower"/"higher" only when the target is on that side of BOTH the stored tdee and the shown rounded number;
  otherwise "Your target is N."
- unknown or no goal with a target: "Your target is N." No usable target: "This is not your calorie target."
The provider (captains_log_provider.dart) computes the target with `resolveBaseMacroTargets` (null on any
throw) and passes it to `dailyBurnEntry`; `plannedBurnOf` stays as it is (no import cycle). The provider
watches target and goal in its select. sot_registry `daily_burn` note and captains-log.md:22 updated.
Heading "Getting your own number from your logs" on the daily burn card only, drawn with the bar.

## 2. Weekly report (O4)
Remove the RPE `_summaryItem` (reports_screen.dart:~897-900). The server keeps sending `avg_rpe`;
the app ignores it. Old saved reports lose the box too. The "ask how hard" feature is parked (OI-298 note).

## 3. Plan screen (O10)
Phases have NO end (founder 2026-11-22). Headline "Your {goal} plan." Rows: I, II, III as today plus
IV "LONG HAUL", weeks "WEEK 13 ON", "New 4-week phases, with no end point." Tags FREE / PRO. Line under them:
"Phase I is yours free. PRO takes you on from Phase II, with no end point." No price, no button.
WardPhaseBlock: the title gets its own full-width line (weeks label and tag below it), so nothing is cut at
320-412 px and large text; test with real fonts' widths. Delete `onboardingPlanTitleTemplate`; fix the
"three-phase" doc comment.

## 4. Workout receipt (O11, O12)
The sheet is transparent: the three actions get a solid panel (AppColors.bgRaise). DISMISS full width, the share button text centred,
48 px, HitTestBehavior.opaque, textDim. Large-text test on a small screen (the panel does not scroll).
ward_set_chips.dart:87, 90 AND 92: no weight reads "15 reps". Regenerate the golden
ward_set_chips_bodyweight_reps.png.

## 5. Days before joining (O13)
The label is "Joined later", only for a row with `reason == 'pre_onboarding'` that is not completed.
`DaySwapCopy.titleOf` checks it before `isRest` (covers the swap picker, coach yesterday_workout, others);
`WorkoutDayData.joinedLater` for week_rows and the rest sheet (which then says "Joined later" and keeps
LOG WEIGHT, no rest tips); day_detail_sheet and week_recap_screen read the row's reason.

## 6. Recorded, not in this unit
The server's weekly prompt still carries "Average RPE: N/A" (weekly-report/week_facts.ts:105): goes with the
coach unit's deploy, which needs its own go.

## Tests
One behavioural test per item in test/contracts/, each run red against today's code, and one diagnose-doc per
fix. Tests to update: captains_log_test, daily_burn_writer_to_reader_test, captains_log_screen_test,
reports_screen_large_text_test, ward_set_chips_test, first_month_share_card_behavioral_test. Large-text test where a layout grows
(receipt, plan screen). Existing tests that name the changed strings are updated, not loosened.
