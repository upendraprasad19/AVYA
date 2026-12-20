# Athlete state: the rule registry

Registry of the athlete-state programme (user-facing name: Captain's Log). Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`.

**The rule of this file** (design §2 principle 1, founder decision 25): each rule and each learned fact is computed by **one** function. A landing that needs a rule another landing owns calls it; a second copy is a defect. Every landing of the programme adds its rows here in the commit that adds the function. `test/contracts/athlete_state_registry_test.dart` reads this file.

## Rules

| Rule | The one function | Inputs | Readers | Pinned by |
|---|---|---|---|---|
| Calorie and macro targets | formula `BmrCalculator.calculateTargets` (`lib/core/utils/bmr_calculator.dart`); its **sole caller in `lib/`** is `targetsFor` (`lib/core/utils/target_inputs.dart`) | a `TargetInputs` (the formula's nine arguments). From a stored profile: `targetInputsFromProfile` (same file), policy `derivation` or `screenFallback`. From onboarding answers: built in place at the two onboarding sites | shared recompute `recomputeDerivedTargets` (`lib/features/profile/services/profile_target_recompute.dart`); screen fallback `resolveBaseMacroTargets` (`lib/core/utils/nutrition_targets_resolver.dart`); onboarding preview `_computeTargets` (`lib/features/onboarding/screens/plan_screen.dart`); onboarding save `completeOnboarding` (`lib/features/onboarding/providers/onboarding_provider.dart`) | `test/contracts/athlete_state_registry_test.dart` (one caller); `test/contracts/target_inputs_characterisation_test.dart` (the two profile sites, cell by cell); `test/core/target_inputs_test.dart` (the wrapper and both policies); `test/contracts/plan_screen_targets_match_completeOnboarding_test.dart` (the onboarding argument expressions); `test/contracts/target_recompute_call_site_gating_test.dart` (the callers' body-fat switch) |
| Weight trend | `weightTrend` (`lib/core/utils/weight_trend.dart`) | the one weigh-in list (`weighIns` / `deviceWeighIns`, `lib/core/utils/weight_change.dart`), today's IST day key, the day the goal last changed (the window never starts before it) | ONE: `goalForecastViewOf` (`lib/features/profile/services/goal_forecast_view.dart`), behind `goalForecastProvider` | `test/core/weight_trend_test.dart`; `test/contracts/athlete_state_registry_test.dart` (one reader, by call and by import; no import from `lib/features`) |
| The forecast's current weight | `forecastWeightKg` (`lib/features/profile/services/goal_forecast.dart`) | the one weigh-in list, the profile's `current_weight_kg`, today's IST day key | ONE: `goalForecastViewOf` (`lib/features/profile/services/goal_forecast_view.dart`) | `test/profile/goal_forecast_test.dart`; `test/profile/goal_forecast_view_test.dart` |
| Goal forecast and its one sentence | `goalForecast` and `forecastSentence` (`lib/features/profile/services/goal_forecast.dart`); they **call** `targetReached`, `validateTargetWeight`, `weightGapTenths`, `canProjectGoalDate` (`lib/features/onboarding/target_weight_check.dart`), the plan arithmetic `BmrCalculator.projectGoalDate` and the Maintain words of `WeightCalloutCopy` (`lib/core/copy/weight_callout_copy.dart`) | goal, target, the forecast's current weight, the chosen pace, the weight trend, today's IST day key | ONE: `goalForecastViewOf` (`lib/features/profile/services/goal_forecast_view.dart`), the pure half of `goalForecastProvider` (`lib/features/profile/providers/goal_forecast_provider.dart`). The provider is read by the six forecast places and the Home chart footer, **all behind `enable_one_forecast`, default OFF, until its flip commit**: Nutrition's calorie card, Profile MY TARGETS and its pace sheet, the Reports weight card (`OneForecastLine`), the Journey card, the photo viewer, and `forecastReachedOverride` for the Home footer's "reached" row | `test/profile/goal_forecast_test.dart`; `test/profile/forecast_sentence_test.dart`; `test/profile/goal_forecast_view_test.dart`; `test/contracts/goal_forecast_provider_behavioral_test.dart`; `test/contracts/one_forecast_flag_off_identity_test.dart` (off = the code before the sentence); `test/contracts/athlete_state_registry_test.dart` (one reader; two types and no rule exported) |
| The day the goal last changed | `withGoalChangeStamp` (decides the stamp `goal_changed_at`) and `goalChangeDayKey` (reads it as an IST day), with `isGoalChange` and `storedGoalOf` (`lib/features/profile/services/goal_change_stamp.dart`) | the stored profile and the profile about to be written (their `primary_goal`, read through `FitnessGoals.legacyTargets`), the app clock; for the reader the stored stamp | writer: `ProfileWriteService._stamped`, under the profile lock, for every profile write. Readers: the coach snapshot `_getGoalChangedAt` (`lib/features/ai_coach/services/ai_snapshot_builder.dart`) and the coach goal switch (`isGoalChange`, `lib/features/ai_coach/services/tool_dispatcher.dart`); `goalForecastViewOf` reads the day for the trend's window (`sinceKey`), behind `enable_one_forecast`. **All behind `enable_goal_change_stamp`, default OFF, until its flip commit** | `test/contracts/goal_change_stamp_writer_to_reader_test.dart`; `test/contracts/goal_change_stamp_flag_off_identity_test.dart` (off = the code before the stamp); SoT `goal_change_stamp` |

## The confidence type

`FactConfidence` (`lib/core/utils/fact_confidence.dart`): `notEnoughData`, `low`, `medium`, `high`, stored as `not_enough_data` / `low` / `medium` / `high`. `usable` is true for `medium` and `high` only. A fact below `usable` is shown as "not enough data yet" (AS2) and drives no forecast and no proposal (AS3a).

## Learned facts

| Fact | Function | Bar | Since |
|---|---|---|---|
| Weight trend (smoothed kg per week) | `weightTrend` | `medium`: weigh-ins on 4 or more days in each half of the window, the two halves' middle weigh-in days 10 or more days apart, and a weigh-in in the last 7 days. `high`: 7 or more days in each half of a full 28-day window. No rate at all under 14 days of window or under 2 days in a half | AS1b |

The good-logging-day function and the per-slot favourites arrive with AS1b4.

## Weight trend and goal forecast: the rule, its limits, its numbers

Plan: `docs/plans/athlete-state-as1b.md` (three review rounds; the evidence tables are there).

**The trend.** The window is the last 28 IST days, or the days since the goal last changed if that is shorter. It is cut in two halves. Each half is reduced to the **median** of its weights and the **median** of its weigh-in days, and the rate is the difference of the two weights over the time between the two days, rounded to 3 decimals. Medians, so that one mistyped weigh-in does not move the rate (on a flat series not at all; on a moving one by the gap between two neighbouring weigh-ins) and bunched weigh-ins do not stretch the time. The trend's weight today (`nowKg`) is the line's value today, never outside the weights logged in the later half. A weight that is not a finite number above 0 is ignored, and a repeated day counts once (its last entry), so the rule is safe on a list that did not pass through `weighIns`.

**Known limit.** A one-off step between the halves reads as a rate until the window passes it, 28 days at most (80 kg for 14 days then 82 kg reads +1.0 kg a week). No 28-day rule can tell a step from a slope with this few points. Two things bound it: the forecast drops any rate above 1.5% of body weight a week, and a step against the goal reads "no clear movement", which claims no date.

**Precision.** A 28-day rate is good to about 0.1 to 0.2 kg a week however often the user weighs in (simulated spread 0.20 at 4 days a half, 0.12 daily, for 0.5 kg of day-to-day scale noise). The forecast's constants are set for that:

| Constant (`goal_forecast.dart`) | Value | Meaning |
|---|---|---|
| `kForecastFloorKgPerWeek` | 0.1 | at or under this rate toward the goal the kind is `notMoving` |
| `kTrendMaxSharePerWeek` | 0.015 | a faster rate is not forecast from (the plan date is shown) |
| `kBehindFactor`, `kBehindMinDays` | 2, 14 | `behind` only when the trend takes more than twice the plan's days **and** more than 14 days longer |
| `kTrendHorizonDays`, `kPlanHorizonDays` | 364, 728 | past these a date is printed as "more than a year" / "more than 2 years" |

Simulated for a Cut of 8 kg at a plan of 0.4 kg a week: an on-plan user is called `behind` in 3 to 8% of 28-day windows with a noisy scale (under 1% for a daily weigher on a steady one); a user who is not moving at all is still given a date in 7 to 27% of windows. These numbers are proposals under the design's OQ-AS2 and go to the founder with the sentences before AS1b3's switch is turned on; they are re-read on live data after launch (on 2026-12-19 one live account met the `medium` bar).

**The forecast's order.** No target or no weight: nothing. Maintain: by distance to the target (the existing 3.0 kg rule), no history needed. Cut or Build: `reached` first (the existing 0.5 kg rule, which also takes a target the user has passed); then, with a usable trend, a date from the user's own rate counted from `nowKg`; otherwise the date of the chosen pace from the forecast's current weight. One day count gives both the date and the week count.

**The forecast's current weight** (`forecastWeightKg`): the last weigh-in when it is at most 27 days old, else the profile's weight, else the older weigh-in. Two stores hold the current weight and can differ both ways (Edit Profile logs no weigh-in; a health-import weigh-in does not reach the profile); that root is filed as its own OI.

**Not reused, on purpose.** `HealthReadService.latestWeightKg()` (the last weigh-in at any age); `smoothedWeightKg` over `recentWeighInKgs` (`lib/features/profile/services/weigh_in_target_refresh.dart`: a 7-day window that admits only `type == 'weight_log'` rows up to 500 kg, built for the target recompute). Design item "route `recentWeighInKgs` through the one weigh-in list only where the output is identical": it is not identical (`test/contracts/weigh_in_admission_rules_test.dart`), so it is not re-routed; `bodyweightTrendSignal` already reads the one list.

**Interim, until later landings.** Since AS1b3 (plan `docs/plans/athlete-state-as1b3.md`) the six places that tell a user when they reach their goal weight, and the Home chart footer's "reached" row, can all show the ONE sentence from `goalForecastProvider`; it is built **switched off** (`enable_one_forecast`, default OFF; `lib/features/profile/services/one_forecast_flag.dart`), and with the switch off each place runs the code it ran before (three calculations, two possible dates for one user). The provider reads the stored profile and the one weigh-in list, takes the IST day once, and is rebuilt at the day rollover. Two things stay outside it until later landings: the model-written Predictions text is a second forecast for PRO users until AS6f, and the Home "Target reached" card keeps its own rule, which cannot disagree with the forecast (`test/contracts/one_forecast_reached_agreement_test.dart`). While `enable_goal_change_stamp` is off, a user who used the coach's goal switch has an old local-time stamp that restarts the trend window even when that call did not change the goal: the sentence is then the plan date, never a wrong trend. The goal-change day the trend restarts on has its one rule since AS1b2 (`lib/features/profile/services/goal_change_stamp.dart`, plan `docs/plans/athlete-state-as1b2.md`): the profile writer stamps `goal_changed_at` (a UTC instant) whenever the stored goal changes, whichever door changed it, and `goalChangeDayKey` reads it back as an IST day. It is built **switched off** (`enable_goal_change_stamp`, default OFF, because the coach snapshot carries the key into the model's prompt); until the flip commit the old single writer (the coach's goal switch, local time, also on a same-goal call) is what runs, so a goal changed in Edit Profile does not restart the window yet. The flip comes before `enable_one_forecast`. Stated limits of the rule: the app renaming a retired goal (the legacy heal) and a first goal are not changes; a restore that changes the goal stamps restore time (later than the true change, never earlier); the stamp is device-local, so it is lost on a reinstall or a sign-out until AS6d syncs it, and a missing day means "no restart day". The coach is handed the day by the app's own function, and no server code computes one, so the rule-25 row is a `test:` row (`docs/architecture/coach-one-rule.md`, `fn:ai-proxy`). The coach is not given the forecast before AS6a. No server function states this forecast, so there is no rule-25 port; the `fn:future-prediction` row of `docs/architecture/coach-one-rule.md` is unchanged until AS6f.

## Calorie targets: what each site still does differently

AS1a (OI-702) gave the formula one caller. It deliberately changed **no** input rule: each site reaches `targetsFor` with the inputs it gathered before, proven cell by cell. The differences below are therefore still live. They are one defect of the "one rule" kind, owned by **OI-710**.

Shared recompute (`derivation`) against screen fallback (`screenFallback`):

| Input | `derivation` | `screenFallback` |
|---|---|---|
| Weight, height | required non-null (zero or negative is passed on) | required above zero |
| Date of birth | required; no usable age gives no result | optional; no usable age means 25 |
| Goal | required | defaults to `general_fitness` |
| Activity level | resolved from `lifestyle_activity` + `days_per_week` (days default 4); the stored `activity_level` only when no lifestyle is stored | the stored `activity_level` as it is, default `moderate` |
| Body fat | through `BmrCalculator.bodyFatForCalc`, so the `disable_bodyfat_calc` switch applies | raw; the switch is not read |
| Target weight | passed only when above zero | raw (no number differs today: the formula uses it only when above zero) |
| A wrong-typed stored value | weight, height, date of birth, gender and goal fail their cast before any null check; the others only after the age check | weight, height and gender first; the others only once those three pass |

The screen fallback runs only when the stored four-pack is missing. Live count on 2026-12-19: 0 of 50 profiles reach it.

Onboarding (answers, not a profile): the preview defaults 75 kg, 175 cm, male, age 30 and derives the lifestyle bucket from the stats screen's activity level; the save turns an absent number into 0, defaults gender to male and age to 25. The two are held equal to each other by `plan_screen_targets_match_completeOnboarding_test.dart`.

**What is and is not proven for the onboarding sites.** Neither can be called from a pure test (a widget state and a notifier). Their move to `targetsFor` is proven by composition: the text of each of the nine argument expressions is pinned unchanged, and `targetsFor(TargetInputs(x))` is shown equal to `BmrCalculator.calculateTargets(x)`. The values those expressions read are covered by the existing onboarding tests, not by the characterisation matrix.

## Adding to this registry

1. Write the pure function (values in, values out; the caller passes the clock).
2. Add its row here in the same commit, with every reader.
3. Extend `athlete_state_registry_test.dart` so a second computing function fails it.
4. If the server states the same number, rule 25 applies as well: a `_shared/` port and a row in `docs/architecture/coach-one-rule.md`.
