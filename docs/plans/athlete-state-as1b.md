# AS1b (OI-703): the weight trend and the goal forecast, as pure rules

Landing AS1b of `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` (§5; founder decisions 18, 20, 25). Branch / worktree `as1b-weight-trend-forecast` (base `main` `d32f0afa5`, AS1a merged). Execution mode: **inline**, one PR. Version: **v3.1** (after plan reviews #1, #2 and the confirmation round #3, which returned converged from both seats with wording notes only; review log at the end).

## Scope, and the split

Plan review #1 returned 20 findings across two reviewers, 12 of them P1, in three unrelated places: the arithmetic of the trend and forecast, the goal-change stamp on the profile write path, and the six screens with their switch. By §4.12.1 the design's AS1b is therefore four landings, in this order:

| Landing | Holds | Board entry |
|---|---|---|
| **AS1b** (this plan) | `FactConfidence`, `weightTrend`, `forecastWeightKg`, `goalForecast`, `forecastSentence`: pure functions and their tests. No screen, no provider, no switch, no write. | OI-703, narrowed |
| **AS1b2** | The goal-change stamp in `ProfileWriteService` (device half of OI-306). Live for everyone, no switch. | OI-306 |
| **AS1b3** | `goalForecastProvider`, `enable_one_forecast`, the six surfaces and the Home chart footer. Ships dark. | new OI, minted in this landing's commit |
| **AS1b4** | The good-logging-day function and the per-slot favourites of `topFoods` (design "plan must" (7)). | new OI, minted in this landing's commit |

This landing's commit amends the design (order line; the AS1b block as four landings; row G4's correction F2; AS4a's "Requires" line, which becomes "AS1b to AS1b3"), narrows OI-703's Fix line, adds a re-scope note to OI-306, re-points OI-704's "Blocked on" (AS1c follows AS1b4) and files three new OIs with `scripts/mint_oi.sh` (AS1b3, AS1b4, and the Edit Profile weigh-in gap of F5). **The commit is not made until the three numbers are minted.** Checked and left alone: OI-210 (the `future-prediction` function; its retirement is AS6f's) and OI-688 (the 40-250 against 30-300 kg target ranges: a typed-range question, no input of the forecast, which accepts any finite target above 0). No closure ledger: this is one unit, as AS1a was; the review log below is its record. Findings of the reviews that belong to AS1b2 and AS1b3 are listed in "Handed to the owning landings" and copied into those board entries.

Nothing a user sees changes in this landing: the functions have no caller in `lib/` until AS1b3. The registry row says so, and a test pins it (T4).

Where each of the design's "plan must" items and acceptance criteria now lives:

| Design item | Owner |
|---|---|
| (1) pinned rules kept, tests named | this plan, F3 (none is edited; each is called) |
| (2) the kinds, and the mapping of today's kinds | this plan, §3 |
| (3) every replaced site | AS1b3 (the six sites of F1 are its starting list) |
| (4) the interim: the model-written Predictions text stays a second forecast for PRO users until AS6f; the pace-picker clause has no object (F2) | AS1b3 states it on its registry row and in its PR; the design amendment in this commit records F2 |
| (5) no second weight-change number in the coach's view (G3) | true here (nothing reaches the coach); AS1b3 must keep it true: the forecast is not added to the snapshot before AS6a |
| (6) `recentWeighInKgs` / `bodyweightTrendSignal` through `deviceWeighIns` only where output is identical | **decided here, no code change:** `bodyweightTrendSignal` already reads `deviceWeighIns` (`training_history_analyzer.dart:442`); `recentWeighInKgs` has a different admission rule (F9), shown by T5, so it is not re-routed. The registry row records it. |
| (7) per-slot favourites and a row with no meal type | AS1b4 |
| Criterion 1 (switch OFF is byte-identical) and criterion 3 (a test that builds every site) | AS1b3 |
| Criterion 4 (a fact below its bar shows "not enough data yet" and drives no proposal) | this landing supplies `FactConfidence.usable`; the screen is AS2, the proposals AS3a |
| The flag of the good-day function and `topFoods` | AS1b4: no surface reads them before AS2, and the `topFoods` parameter defaults to today's output; its plan confirms |

## Facts (read 2026-12-19 at `d32f0afa5`)

| # | Fact |
|---|---|
| F1 | A goal date or time-to-goal is worded in **six** places from **three** rules. (a) Plan arithmetic `BmrCalculator.projectGoalDate` (`bmr_calculator.dart:306`; chosen pace, device clock; `weeks` is a double of at least 1.0, except exactly 0.0 for a zero gap, `:312-314,319`; it takes the absolute gap; behind the gate `canProjectGoalDate`): Nutrition `nutrition_screen.dart:506-538` (prints `weeks.round()`), Profile MY TARGETS `nutrition_targets.dart:14-32`, the pace sheet `pace_detail_sheet.dart:11,54`. All three read the **profile's** `current_weight_kg`. (b) A two-point rate over the Reports card's selected window: `projectionCalloutKind` (`target_weight_check.dart:163`) drawn by `weight_projection_callout.dart:109-203` (weeks by `ceil`). (c) A first-to-last rate over the whole history: `journeyTrajectory` (`target_weight_check.dart:234`) on the Profile Journey card and the photo viewer. (b) and (c) read the **last weigh-in**. |
| F2 | **Correction to design row G4:** the pace sheet shows the chosen pace only; there are no per-option dates (`grep projectGoalDate lib/`: three call sites). |
| F3 | Rules already single and pinned, all in `target_weight_check.dart`: `targetReached` (`:109`, 0.5 kg window in integer tenths, OI-638; a target on the wrong side of the weight also counts as reached: `gap >= -window` for a Cut, `gap <= window` for a Build, `:117-118`), `weightGapTenths` (`:62`), `validateTargetWeight` / `kMaintainWindowKg` 3.0 (OI-518), `goalTargetAgree`, `canProjectGoalDate`. Tests: `test/onboarding/target_weight_check_test.dart`, `test/contracts/target_reached_one_rule_test.dart`, `projection_gate_single_source_test.dart`, `journey_trajectory_test.dart`, `maintain_weight_callout_behavioral_test.dart`, `weight_callout_copy_test.dart`, `server_target_reached_parity_test.dart`. This landing edits none of them and none of the code they pin. Every door that stores a goal and target validates the pair (`goal_target_weight_agreement`, OI-191), so a stored wrong-side target arises by passing the target, which is "reached". |
| F4 | The one weigh-in list is `weighIns` / `deviceWeighIns` (`weight_change.dart:22,38`): one per IST day key, the last of a day wins, non-finite dropped, sorted. No smoothed kg-per-week trend exists anywhere. |
| F5 | **Two stores hold "the current weight" and they can differ both ways.** The profile's `current_weight_kg` is written by onboarding, Edit Profile (`edit_profile_screen.dart:2144`; that file logs no weigh-in) and every in-app weigh-in, which patches the raw value (`home_provider.dart:939`). The weigh-in list is written by onboarding, the in-app logger, the health import (`health_sync_service.dart:430`, no profile patch) and the restore. So an Edit Profile change leaves the weigh-in list older, and a health-import weigh-in leaves the profile older. Neither store dates the weight it holds against the other. |
| F6 | Live, read-only, 2026-12-19 (project `dedsavbjuwgarrhphgnl`): 46 accounts have a weigh-in; **6** have two or more days; 14 weighed in during the last 28 days; **1** has 4 days in each half of 28 days. All are testers. The usual state at launch is "not enough data"; and for 40 of 46 accounts the only weigh-in is the onboarding one, so later weight changes exist only as profile edits. |
| F7 | `lib/core/utils` and `lib/core/copy` import nothing from `lib/features` (`grep '^import.*features/'`: none; `weight_callout_copy.dart:12` states the rule). Pure goal rules that call `targetReached` live in `lib/features/profile/services/` (`goal_reached.dart`, `goal_change_patch.dart`, `photo_timeline_stats.dart`). |
| F8 | Tier (`docs/blast_radius.yaml`): `lib/core/**` is **account** (`:725`), which covers the two new files in `lib/core/utils`; `lib/features/**` is feature (`:727`). The diff is account. |
| F9 | Three neighbours exist and are **not** reused, on purpose. `HealthReadService.latestWeightKg()` (`health_read_service.dart:33`) is the last weigh-in at any age. `smoothedWeightKg` (`weigh_in_target_refresh.dart:98`) is the mean of `recentWeighInKgs` (`:66`), a 7-day window that admits only `type == 'weight_log'` rows with 0 < kg ≤ 500, built for the target recompute. `maintainAsOfSuffix` (`weight_projection_callout.dart:41`) holds the "older than 7 days" rule of the Maintain line's suffix, in a widget file. The forecast's weight needs the 28-day rule and the profile fallback, and its start weight must come from the same admission rule as its rate; both are named on the registry row. |
| F10 | The app offers paces of 0.25%, 0.5% and 0.75% of body weight a week (`bmr_calculator.dart:32-36`); `_paceMaxRate` 1% is a clamp (`:37`). |

## Design

### 1. `FactConfidence` (`lib/core/utils/fact_confidence.dart`)

`enum FactConfidence { notEnoughData, low, medium, high }` with `storageName` (`not_enough_data`, `low`, `medium`, `high`) and `bool get usable => this == medium || this == high`. A fact below `usable` never drives a forecast or, later, a proposal.

### 2. `weightTrend` (`lib/core/utils/weight_trend.dart`, pure, imports only `day_key.dart` and `fact_confidence.dart`)

One helper moves to make that possible: `dayKeyOf(DateTime utcDate)` (a UTC calendar date → `yyyy-MM-dd`) lives in `lib/features/nutrition/services/nutrition_history.dart:15`, which `lib/core` cannot import. It moves **unchanged** to `lib/core/utils/day_key.dart` beside `parseDayKey` and is re-exported from `nutrition_history.dart` (`export … show parseDayKey, dayKeyOf`), the same move `parseDayKey` made in OI-538; its four call sites (two in that file, two in `nutrition_history_provider.dart`) are unchanged. The four lines it leaves are replaced by a four-line comment, so no line of that file shifts and no registry cite moves.

`WeightTrend weightTrend(List<(String, double)> ins, {required String todayKey, String? sinceKey})`. `ins` is normally the output of `weighIns` (one entry per day key). The function is also safe on a list that did not pass through it (B-pass finding 1 and 3): a repeated day key keeps its last entry and counts once, and a weight that is not a finite number above 0 is ignored.

- **Window.** The IST days from `start` to `todayKey` inclusive; `start` is the later of `todayKey − 27 days` and `sinceKey`. `L` = the number of days; the day index `d` runs 0 (start) to `L − 1` (today). Weigh-ins outside the window or dated after `todayKey` are ignored. An unparsable `todayKey`, or a `sinceKey` after `todayKey`, gives `notEnoughData`; an unparsable `sinceKey` is treated as absent. `fromKey` / `toKey` are the window's first and last day keys (null when `todayKey` is unparsable).
- **Halves.** Early = `d < L ~/ 2`; late = the rest (with an odd `L` the middle day is in the late half).
- **Each half** is reduced to two numbers: the **median** of its weights and the **median** of its day indices (an even count takes the mean of the two middle values, for both).
- **Rate** (kg per week, negative = losing): `(lateKg − earlyKg) / ((lateDay − earlyDay) / 7)`, **rounded to 3 decimals by `(x * 1000).round() / 1000`** (Dart's `round`: halves away from zero; a zero is returned as 0.0, never −0.0) (so every later threshold is compared on a value that prints the way it compares). `centreGapDays = lateDay − earlyDay` (a multiple of 0.5: exact).
- **Trend weight today:** `nowKg = lateKg + rate × (L − 1 − lateDay) / 7`, then **clamped to the lowest and highest weight logged in the late half**: the trend never claims a weight the user has not logged in the last two weeks.
- **Confidence.** `notEnoughData` when `L < 14` or a half holds fewer than 2 weigh-in days (rate and `nowKg` null). `low` when any of: the thinner half holds 2 or 3 days; `centreGapDays < 10`; the last weigh-in in the window is more than 7 days before `todayKey` (a "current rate" needs a current weigh-in). `medium` otherwise. `high` when, in addition, each half holds 7 or more days and `L == 28`.
- Returns `({FactConfidence confidence, double? kgPerWeek, double? nowKg, int earlyDays, int lateDays, double? centreGapDays, String? fromKey, String? toKey})`.

Evidence (scripts `trend_sim.py`, `trend_sim_v3.py`, 20,000 runs per row, attached to the PR; round 2's reviewer re-implemented the rule from this text and reproduced the first table and, within 2 points, the second):

| Case | Means over a nominal 14-day gap (v1) | This rule |
|---|---|---|
| Weigh-ins on days 0-3 and 24-27, true 0.5 kg a week | 0.86 | 0.50 |
| Weigh-ins on days 10-13 and 14-17, true 0.5 | 0.14, `medium` | 0.50, `low` (gap 4 days): not used |
| Weigh-ins on days 0-3 and 14-17, nothing since | `medium`, extrapolated 10 days | `low` (last weigh-in 10 days old) |
| Flat, 4 days a half, one day 2 kg high | 0.20 a week, `medium` | 0.00 |
| Flat, daily, one day 2 kg high | 0.07, `high` | 0.00 |
| Goal changed 16 days ago, daily weigh-ins | `medium` on 8-day halves | `low` (gap 8 days) until day 20 |

**Known limit, stated and pinned (T1):** a one-off step between the halves is read as a rate until the window passes it (28 days at most). Daily weigh-ins, 80 kg for 14 days then 82 kg: rate +1.0 kg a week, `nowKg` 82.0 (the clamp; unclamped it would be 82.93). Up 2 kg for one week and back: rate +0.5, `nowKg` 81.46 against a real 80. No 28-day estimator can tell a step from a slope with these few points (the slope inside one half, from 4 weigh-ins and 0.5 kg noise, has a spread of about 0.4 kg a week at best: as large as the paces themselves). Two things bound the harm: the cap of §3 drops any rate above 1.5% of body weight a week (a step of more than about 2.4 kg at 80 kg), and a step **against** the goal (the usual case: a holiday gain during a Cut) reads `notMoving`, which claims no date.

**Precision.** The medians cost a little against means (rate spread 0.125 against 0.108 kg a week at 4 days a half and 0.3 kg day-to-day noise). The number of days matters less than it looks: the spread is 0.20 at 4 days a half and 0.12 at 14 (0.5 kg noise). **No bar on days makes a 28-day rate precise to better than about 0.1 kg a week**, so the forecast's thresholds are set wide and its sentence leads with a date, not a verdict. The design's bar of 4 days in each half stays (OQ-AS2: F6 gives one live account, so it is set by this simulation and re-read on real data after launch).

### 3. `forecastWeightKg` and `goalForecast` (`lib/features/profile/services/goal_forecast.dart`, pure)

**`({double kg, String? dayKey})? forecastWeightKg(List<(String, double)> ins, {required double? profileKg, required String todayKey})`**, the one answer to "what does the user weigh now" for the forecast (F5). `dayKey` is the weigh-in's day, or null when the profile weight is used.

1. the last weigh-in dated on or before `todayKey`, when it is inside the trend window (`todayKey − 27` or later). A weigh-in counts only when its weight is a finite number above 0, the same bar as the profile weight in step 2; of two entries on one day the last wins;
2. else `profileKg` when finite and above 0;
3. else that older weigh-in; else null.

Recorded differences from today (they appear only once AS1b3 turns its switch on), in both directions of F5: the three plan-arithmetic surfaces read the profile weight today, so they change for a user whose profile weight and a weigh-in of the last 28 days differ (the weigh-in wins, as it already does on the chart, the Reports callout and the Journey card); the Reports and Journey surfaces change for a user whose last weigh-in is older than 28 days and whose profile weight differs (the profile wins); and in that second case the profile weight can itself be the older of the two (a health-import weigh-in 29 or more days ago with no profile edit since). No rule can order the two stores without a date on the profile weight. The root is filed in this commit as a new OI ("Edit Profile's weight change logs no weigh-in, and a health-import weigh-in does not reach the profile: two stores of the current weight"), with the recommendation that a weight edit also logs today's weigh-in; it is a product choice for the founder and does not block this landing.

**`GoalForecast goalForecast({required String goal, required double? targetKg, required ({double kg, String? dayKey})? latest, required String pacePreference, required WeightTrend trend, required String todayKey})`**. Kinds: `none`, `planOnly`, `onTrack`, `behind`, `notMoving`, `reached`, `maintainOnTarget`, `maintainOffTarget`. Lose and gain are mirrored by working with the rate **toward** the goal (`toward = −kgPerWeek` for a Cut, `kgPerWeek` for a Build). Every existing rule is **called**, never copied. `latestKg = latest.kg`.

1. `targetKg` null, not finite or ≤ 0; `latest` null or its `kg` not finite or ≤ 0; or `todayKey` unparsable: `none`.
2. Maintain (`general_fitness`): `validateTargetWeight(goal, current: latestKg, target)`: `ok` → `maintainOnTarget`; `outsideMaintainWindow` → `maintainOffTarget`; else `none`. Both carry `gapTenths = weightGapTenths(latestKg, targetKg)` and `asOfDayKey = latest.dayKey`, so the kind, the printed distance and the "as of" day come from one weight. No history rule (OI-518).
3. A goal that is neither `lose_fat` nor `build_muscle`: `none`.
4. `targetReached(goal, latest: latestKg, target)`: `reached`, before the trend is looked at (OI-638). By F3 this also takes a target on the wrong side of the weight; a separate direction check after this step could never run, so there is none.
5. The trend is `usable` **and** `toward ≤ fromKg × kTrendMaxSharePerWeek` (**0.015**: twice the fastest pace the app offers and one and a half times its clamp, F10; a faster reading is illness, water or a step, not a rate to forecast from), with `fromKg = trend.nowKg`:
   - `toward ≤ kForecastFloorKgPerWeek` (**0.1**; `toward` is already rounded to 3 decimals): `notMoving`. A flat trend and one moving away are the same kind: neither has a date, and at this precision "moving away" is not a claim the data supports.
   - Otherwise `distance` = the signed distance from `fromKg` to `targetKg` in the goal's direction (it can be 0 or negative: the clamp's bound is the lowest weight logged in the late half, which can be at or past the target while the last weigh-in is still more than 0.5 kg short). `trendDays = (max(1.0, distance / toward) × 7).round()` and `planDays = (projectGoalDate(currentKg: fromKg, targetKg, pacePreference).weeks × 7).round()`. **`behind`** when `trendDays > planDays × kBehindFactor` (**2**) **and** `trendDays − planDays > kBehindMinDays` (**14**), both on integers; else `onTrack`. `days = trendDays`. No separate branch is needed for a `distance` of 0 or less: `trendDays` is then 7, and whatever `planDays` is (0 for an exact zero gap, 7 or more otherwise, F1) the second condition fails, so the kind is `onTrack` with 7 days; T2 pins both cases. (Round 3 showed that an explicit branch and a `max(0, …)` here were equivalent mutants: removing either changed no output.)
6. Otherwise (trend not usable, or faster than the cap): `canProjectGoalDate(goal, current: latestKg, target)` → `planOnly` with `days = (projectGoalDate(currentKg: latestKg, …).weeks × 7).round()`; else `none`. With today's rules the gate is always open at this point (a Cut or Build that is not reached is more than 0.5 kg short on the right side), so the `none` has no case of its own; the gate is still asked so that a change to it reaches the forecast, and T2 pins the property on a grid of 20,000 pairs.

Returns `({ForecastKind kind, int? days, int? weeks, String? dateKey, bool beyondHorizon, int? gapTenths, String? asOfDayKey})`. For the dated kinds `weeks = (days / 7).round()` (never under 1: `days` is 7 or more on every path, since the plan arithmetic and the trend both floor at one week) and `dateKey` = the IST day `todayKey + days`: **the count is derived from the same day count as the date**, so the two cannot disagree by more than half a week (today's three sites use `round`, `ceil` and `ceil`; this is the one convention). `beyondHorizon` is `days > 728` for `planOnly` (the 104 weeks today's plan sites use, to within half a day: they test the unrounded `weeks > 104`) and `days > 364` for `onTrack` / `behind` (a trend date a year out rests on a rate known to ±0.1 kg a week at best). The date is counted from the IST day key, not the device clock (`projectGoalDate`'s own `date` is not used).

Why these numbers (`trend_sim_v3.py`: the rule above in full; a Cut of 8 kg at a plan of 0.4 kg a week; share of 28-day windows given each kind; "plan" = the fall-back to `planOnly` when the picked days fail the gap or recency rule):

| True rate | Noise, weigh-ins | `behind` at factor 1.5 | **factor 2 (chosen)**: on track / behind / not moving |
|---|---|---|---|
| on plan (0.4) | 0.5 kg, 4 a half | 16% | 76% / **8%** / 6% (plan 10%) |
| on plan | 0.5 kg, 7 a half | 17% | 86% / **7%** / 4% |
| on plan | 0.5 kg, daily | 11% | 96% / **3%** / 1% |
| on plan | 0.3 kg, 4 a half | 11% | 86% / **4%** / 1% |
| on plan | 0.3 kg, daily | 3% | 99.7% / **0.3%** / 0% |
| half pace (0.2) | 0.5 kg, daily | 52% | 51% / 30% / 19% |
| flat (0.0) | 0.5 kg, 4 a half | 19% | 14% / 13% / 63% |
| flat | 0.3 kg, daily | 7% | 0.1% / 7% / 93% |

Round 2's P1: at factor 1.5 the clause "later than your chosen pace" was false for 11 to 17% of on-plan users with a noisy scale. At factor 2 the clause appears only when the trend is under half the chosen pace, and is false for 3 to 8% of them (under 1% for a daily weigher on a steady scale). The price is the half-pace user, who reads the plain dated sentence half the time; that sentence is still true (it is the date their own rate gives). Gating `behind` on `high` confidence was also run and rejected: at 7 days a half the false share is the same as at 4 (17% against 16% at factor 1.5), because the number of days is not what limits the precision. The remaining wrong statement is the flat user who is given a date (27% of windows at 4 days a half and 0.5 kg noise, 7% daily at 0.3): no floor removes it without calling on-plan users "not moving" (a floor of 0.15 was run: 9 to 11% of them). These numbers go to the founder with the sentences before AS1b3's switch is turned on (OQ-AS2: bars are proposed with sources and approved by the founder); the constants are four named values in one file.

Mapping of today's kinds (design "plan must" (2)); it takes effect in AS1b3:

| Today | Becomes |
|---|---|
| (a) plan line shown | `planOnly` until the trend is usable, then `onTrack` / `behind` / `notMoving` |
| (a) nothing shown because the target is reached or the goal is Maintain | `reached` or a Maintain kind: a sentence appears where there is none today. For a target on the wrong side of the weight this prints "You've reached your goal weight!"; by F3 a stored wrong-side target is one the user passed, so the sentence is true for every state a door can store. AS1b3 confirms with the founder. |
| (a) nothing shown otherwise | `none` |
| (b) `none` for under half a week of history | `planOnly` (the plan date needs no history) |
| (b) `onTarget` / `offTarget` | `maintainOnTarget` / `maintainOffTarget` |
| (b) `reached` | `reached` |
| (b) `adjust` ("Adjust your diet to stay on track": not moving the right way, a flat series included) | `notMoving` when the trend is usable, `planOnly` before; the advice sentence goes (decision 20; advice arrives as a proposal card in AS4) |
| (b) `eta`, (c) "At this rate: ~N weeks to goal" | `onTrack` or `behind` when the trend is usable; `planOnly` before |
| a usable trend moving away from the target | `notMoving` (no kind of its own) |
| (c) "Lost 2.0kg in 4 weeks" | **stays**: a statement of what happened, not a date |

Other recorded differences (AS1b3, switch on): a legacy goal token (`strength`, `recompose`; healed at boot by `LegacyGoalHealer`) gets `none`; the Reports sentence no longer changes with the selected range chip; the Journey card and photo viewer show a plan date with a single weigh-in where today they show nothing.

### 4. The one sentence (`forecastSentence`, same file)

`String? forecastSentence(GoalForecast f, {required double targetKg, String asOfSuffix = ''})`. The date is written `14 Mar 2027` (day, month, year) by a new `WeightCalloutCopy.dayMonthYear(DateTime day)`, added at the end of that class (its body uses neither `toStringAsFixed` nor the text `features/`, both pinned absent from that file by `weight_callout_copy_test.dart`) so the app keeps one month table (`asOfSuffix` already prints `28 Dec 2026` from it); the count is `1 week` / `12 weeks`; the target is printed by `WeightCalloutCopy.targetLabel`. For the two Maintain kinds the function calls `WeightCalloutCopy.onTargetLine` / `offTargetLine` with `f.gapTenths` and appends `asOfSuffix`, which the caller builds with today's `maintainAsOfSuffix` from `f.asOfDayKey` (and leaves empty when that is null: a profile weight has no day). That copy and its 7-day rule keep their one home.

| Kind | Sentence (proposed; the founder confirms the wording on a device before AS1b3's switch is turned on) |
|---|---|
| `none` | null |
| `planOnly` | "At your chosen pace you'll reach 72 kg around 14 Mar 2027 (12 weeks)"; beyond the horizon: "At your chosen pace you'll reach 72 kg in more than 2 years" |
| `onTrack` | "At your current rate you'll reach 72 kg around 14 Mar 2027 (12 weeks)" (also the sentence when the trend line is already at the target: "… (1 week)"); beyond the horizon: "At your current rate you'll reach 72 kg in more than a year" |
| `behind` | "At your current rate you'll reach 72 kg around 9 May 2027 (20 weeks), later than your chosen pace"; beyond the horizon: "At your current rate you'll reach 72 kg in more than a year, later than your chosen pace" |
| `notMoving` | "Your recent weigh-ins show no clear movement toward 72 kg yet" (the claim the data supports: a rate under 0.1 kg a week cannot be told from none) |
| `reached` | "You've reached your goal weight!" (today's string) |
| Maintain kinds | the `WeightCalloutCopy` line for `gapTenths`, plus `asOfSuffix` |

`behind` and `notMoving` state the fact and stop (decision 20). Two sentences are flagged for the founder's device review in AS1b3: the `notMoving` line for a user who is clearly moving away (true, and the mildest wording for that state), and the "(1 week)" form above.

## Registry, docs

- `docs/architecture/athlete-state.md`: rule rows for `weightTrend`, `forecastWeightKg`, `goalForecast` / `forecastSentence` (function, inputs, pinned by, "no reader in `lib/` until AS1b3"); the confidence type; the first "Learned facts" row (weight trend) with its bar, the known limit and the simulation's numbers; the constants; the three neighbours of F9; the decision on design item (6).
- No `docs/sot_registry.yaml` concept: nothing is written or read from a store. No new rule-25 row: no server function states **this** forecast; the `fn:future-prediction` row of `docs/architecture/coach-one-rule.md` ("own: … no reader in the app or the coach today") is unchanged until AS6f.
- `docs/naming_conventions.md`: the new terms, each with its NOT note (`weightTrend` is NOT the chart family `weightTrend*` / `WeightTrendGraph` / `weight_trend_chart.dart`, NOT the snapshot's `weight_trend` map, NOT `weightChangeOver`; the goal forecast is NOT the "prediction card").
- The design (as listed under Scope), OI-703, OI-306, OI-704, the three new OIs, `lib/features/profile/CLAUDE.md` (the new rule file) and `lib/features/onboarding/CLAUDE.md` (which names `target_weight_check.dart`'s readers: one more).

## Tests

- **T1** `test/core/weight_trend_test.dart`: `FactConfidence.storageName` and `usable` for all four values; the window and `sinceKey` edges (absent, inside, equal to today, after today, unparsable; an unparsable `todayKey`); `fromKey` / `toKey`; the halves of an odd window; medians for odd and even counts of weights and of days; each confidence rule at its boundary (1 / 2 / 3 / 4 / 7 days in the thinner half; `L` 13 / 14 / 15 / 27 / 28; `centreGapDays` 9.5 / 10; the last weigh-in 7 and 8 days old; `high` refused at `L == 27`); the six series of the evidence table with their exact rates; the two step series of the known limit with their exact rate and `nowKg` (the clamp binds in the first); `nowKg` equal to the last weigh-in for a steady daily series; the rate's 3-decimal rounding, asserted by exact equality in both directions (a gain of 0.2 kg over two weeks is exactly 0.1, raw 0.10000000000000142; a loss is exactly −0.1, raw −0.0999999999999987); one implausible weigh-in (a 600 kg day added to a half of four on a steady 0.5 kg a week series) moves the rate to −0.567: by the gap between two neighbouring weigh-ins, not by the outlier (a mean would move it by more than 50 kg a week); future-dated and out-of-window weigh-ins ignored; a window that crosses a month end and a year end.
- **T2** `test/profile/goal_forecast_test.dart`: `forecastWeightKg` (each of its three steps, the 27 / 28-day edge, a weigh-in dated after today, `dayKey` null for the profile weight); one case per step of the decision order **in order**, both directions mirrored; a wrong-side target is `reached` for a Cut and for a Build, with the tenths edge (70.5 against 70 reached, 70.6 not); the floor at 0.1 (0.099, 0.1, 0.101); the cap at 1.5% (at least 0.01 kg a week either side of `fromKg × 0.015`, never on it: just under is dated, just over → `planOnly`, and → `none` when `canProjectGoalDate` is false); `behind` needs both conditions (factor only, days only, both; `planDays` 7 with `trendDays` 21 is `onTrack`: 14 is not more than 14; `planDays` 28 with `trendDays` 56 is `onTrack` and with 57 is `behind`, the band a factor of 1.5 would move); the round-1 case "0.6 kg from target at 0.3 kg a week" is `onTrack`; a case where `nowKg` and the last weigh-in differ so that `fromKg` decides the kind (the weigh-in alone would give the other); `nowKg` past the target, and exactly on it, while the last weigh-in is not reached (a late-half weigh-in at the target, the last one 0.6 kg short): `onTrack`, 7 days, in both; the `trendDays` floor of 7; `beyondHorizon` at 364 / 365 for the trend kinds and 728 / 729 for `planOnly`; `weeks` against `days` (7 → 1, 10 → 1, 11 → 2, 84 → 12, 85 → 12); `dateKey` counted from `todayKey` across a year end; `planOnly`'s days equal `projectGoalDate`'s weeks for the same inputs (called, so the plan arithmetic cannot drift); the Maintain kinds carry `gapTenths` equal to `weightGapTenths` and the weigh-in's day, or null for a profile weight.
- **T3** `test/profile/forecast_sentence_test.dart`: the exact sentence per kind (a golden list), "1 week" against "2 weeks", both beyond-horizon forms, the date format, null for `none`, the Maintain lines equal to `WeightCalloutCopy`'s for the same tenths with and without the suffix. The reached string equals the literal at `weight_projection_callout.dart:176` (single-quoted there, with an escaped apostrophe, unescaped by the test) and the one at `weight_trend_chart.dart:406`: a presence check that the three strings agree until AS1b3 joins them.
- **T4** `test/contracts/athlete_state_registry_test.dart` extended: the registry names the rule rows and their files; `weight_trend.dart` and `fact_confidence.dart` import nothing from `lib/features`; and, on the comment-stripped Dart sources of `lib/` (the file's existing `_dartSources('lib')` and `_strip`; the nested `CLAUDE.md` files name these functions and are not Dart), `\bweightTrend(`, `\bforecastWeightKg(`, `\bgoalForecast(` and `\bforecastSentence(` (a word boundary, so `_buildWeightTrend(` never matches) appear in no file other than the one that defines each ("no reader yet"; AS1b3 replaces this assertion with its allowlist). A scan-is-live case feeds the scan a fake source with a call and expects it reported, as the file's existing fake-source cases do.
- **T5** `test/contracts/weigh_in_admission_rules_test.dart` (design item (6)): for one health-box map holding, inside the last 7 days, a `weight_` row without `type: 'weight_log'` and a row above 500 kg, `deviceWeighIns(map)` and `recentWeighInKgs(map.entries, today)` return different weights (`weightEntriesOf` admits both rows, `recentWeighInKgs` neither): the two admission rules are not identical, which is why `recentWeighInKgs` is not re-routed.
- The suites of F3 are untouched and stay green.

Mutations (rule 21; each run once by a driver that restores the file from memory, confirmed applied with `grep -c`, a compile failure discarded as no proof). `weightTrend`: weight median → mean (the outlier rows); day median → the nominal half centre (the uneven rows); the middle day to the early half; `sinceKey` ignored; `centreGapDays < 10` dropped; the recency rule dropped; the `L == 28` term of `high` dropped; the clamp removed (the step series); the 3-decimal rounding removed; `usable` widened to `low`. `goalForecast`: `reached` moved after the trend step; Maintain moved after the Cut / Build check; `toward` unmirrored; the floor `≤` → `<` and 0.1 → 0.05; the cap removed; `behind`'s `&&` → `||`; the factor 2 → 1.5 (the 28 / 56 / 57 cases); 14 → 7; `fromKg` → `latestKg`; the `trendDays` floor removed; `weeks` by `ceil` instead of from `days`; each horizon swapped for the other; `gapTenths` computed from `nowKg`. `forecastWeightKg`: the window test removed; steps 2 and 3 swapped. `forecastSentence`: the plural rule removed; the suffix dropped. Each names the test that must redden; a mutant that reddens nothing is a hole closed before the push.

## Handed to the owning landings

**AS1b2 (stamp; into OI-306):** B6a a full-replace `updateProfile` whose map lacks the stamp must carry the stored one forward; B6b two direct `userBox.put('profile')` writers exist outside the service (`auth_session_bootstrapper.dart:451`, `body_fat_default_healer.dart:73`; neither changes the goal); B6c the coach tool's `goal_changed_via` / `previous_goal` are written even when the goal did not change (`tool_dispatcher.dart:1594-1596`); the legacy heal (`strength` → Build is a relabel; `recompose` → Cut is not) and the restore case (a stamp of "now", not of the true change day) need a decision; the §4.1.5 history lookup for the local-time stamp class (OI-652); tier is account (`blast_radius.yaml:447`).

**AS1b3 (surfaces; into its new OI):** design items (3), (4), (5) and criteria 1 and 3 (table above); B1 the Reports widgets are `StatelessWidget`s pumped without a `ProviderScope`: OFF reads the static flag, only the ON branch watches the provider; the pace sheet receives the forecast read at tap time; B2 each surface's text decision extracted so the OFF text is pinned as literals; B3 a provider test (a UTC stamp → the IST day, a stamp with no zone, none; rebuild after a weigh-in; the stale `todayKey` across IST midnight stated); B4 the dev panel is debug-only, so how the founder sees the switch ON on a device must be said; B5 the registry test is a file allowlist with counts, and the ON-path protection is the one-sentence test; B9 / R8 both Profile cards show the same sentence on one screen, and Maintain and reached lines appear on Nutrition; the wrong-side-target row of the mapping; R5 the Home chart footer's reached line reads the forecast when ON (it uses the last weigh-in at any age, `forecastWeightKg` does not), and the Home "Target reached" card (`goal_reached_provider.dart`, `goalReachedFor`) is a third reader of the reached rule on the last weigh-in: its plan says whether the card can disagree with the sentence and what is done; R10 the pace sheet's sentence while another pace is previewed; the `build_commit` field of the ship-dark ledger; the founder's confirmation of the sentences **and** of the `behind` / flat-user numbers of §3.

## Tier, reviews, landing

Tier **account** (F8; measured again on the real paths with `blast_radius_from_diff.dart` and positional paths once the files exist). So: the plan's ×2 review with its record `docs/plan-reviews/as1b-weight-trend-forecast.md` written by the review seat (rounds 1 and 2 are in the log below; a confirmation round on this version settles the verdict), the whole-project analyze and the gate loop, CI through `land_pr.sh --ci-only`, a `/code-review` B-pass with a mutation seat in a scratch worktree before the merge, the merge through `land_pr.sh`. Commit type `feat`. No flag (§4.6): there is no caller and no risky path is touched; the first caller, AS1b3, is behind `enable_one_forecast`.

## Rollback

Revert the merge: no caller, no stored value, no screen.

## Review log

| Round | Finding | Verified | Disposition |
|---|---|---|---|
| 1A | R1 rate divides by the nominal gap; wrong for uneven weigh-ins | yes (0.86 and 0.14 for a true 0.5) | fixed: medians of weights and of day indices; `centreGapDays ≥ 10` |
| 1A | R2 one outlier gives a usable rate; floor 0.05 below the noise | yes (0.20 and 0.07 a week from one 2 kg day) | fixed: medians; floor 0.1; cap 1.5%; a horizon for every dated kind |
| 1A | R3 a short window after a goal change reads `medium`; `sinceKey` after today undefined | yes | fixed by the gap rule; `sinceKey` edges defined and tested |
| 1A | R4 the 1.25 compare undefined and unfair near the target | yes (`bmr_calculator.dart:319`) | fixed: integer days, factor 2 **and** 14 days |
| 1A | R5 `latestKg` from a stale weigh-in; `latestMeanKg` unused | yes (F5, F6) | fixed: `forecastWeightKg`; `fromKg = nowKg`; root filed as an OI |
| 1A | R6 a wrong-side target is `reached`, so the direction step never runs | yes (`target_weight_check.dart:117-118`) | step removed; stated; tested for both goals |
| 1A | R7 a trend moving away has no row | yes | row added: `notMoving` |
| 1A | R8 unrecorded visible states; device clock | yes | recorded; the date is counted from the IST day key |
| 1A | R9 "1 weeks"; three hedges; a 2 kg a week trend | yes | plural rule; one hedge; the cap |
| 1A | R10 mint before the commit; pace preview | yes | commit blocked on the mint; preview handed to AS1b3 |
| 1B | B1-B5, B9 surfaces, switch, provider test, device evidence, registry claim | yes | AS1b3; each finding is in its OI |
| 1B | B6 stamp gaps, heal and restore | yes (`profile_write_service.dart:61-80`, the two direct puts, `tool_dispatcher.dart:1594-1596`) | AS1b2; in OI-306 |
| 1B | B7 tier is account, not platform | yes | corrected (and see 2B P2-2) |
| 1B | B8 `lib/core/utils` must not import `lib/features` | yes (F7) | `goal_forecast.dart` in `lib/features/profile/services/` |
| 1B | B10 split the stamp from the forecast; mint in the same commit | yes | split in four; commit blocked on the mint |
| 2A | A1 (P1) `nowKg` extrapolates past the data; a step reads as a rate; old data extrapolated | yes (re-run: 82.93; 81.46; `medium` 10 days stale) | clamp to the late half's logged range; recency rule (7 days); the step limit stated with its two pinned series and what bounds it |
| 2A | A2 date and week count disagree by up to a week | yes (`ceil` against rounded days) | one day count; `weeks` derived from it |
| 2A | A3 thresholds are float-fragile | yes | the rate rounded to 3 decimals; `behind` on integer days; the gap is a multiple of 0.5 |
| 2A | A4 a flat user gets a far date | yes (27%) | a 52-week horizon for the trend kinds; the residual stated with numbers for the founder |
| 2A | A5 `projectGoalDate` returns 0.0 for a zero gap and takes the absolute gap | yes (`:312-314`) | F1 corrected; `planDays` from the same start weight (the explicit zero branch added here was removed again by 3B R3-1) |
| 2A | A6 `fromKey` / `toKey` undefined; one-per-day input unstated | yes | defined; the precondition stated |
| 2A | A7 "one and a half times the fastest pace" is wrong | yes (F10) | reworded |
| 2A | A8 the stale-profile direction unrecorded | yes | recorded with the other |
| 2B | P1-1 the `behind` clause is false for up to 18% of on-plan users | yes (re-run on the final rule: 11-17% at factor 1.5) | factor 2 (3-8%); the `high`-only gate run and rejected with its numbers; the numbers go to the founder with the sentences |
| 2B | P2-1 design items (4), (5), (6), criteria 1 and 3, AS1b4's flag, two references to "AS1b" | yes | the ownership table; (6) decided here with T5; the references amended in this commit |
| 2B | P2-2 F8 false: `lib/core/**` is account | yes (`blast_radius.yaml:725`) | F8 corrected; the record is required |
| 2B | P2-3 the Maintain line could use a different weight than the kind | yes | `gapTenths` and `asOfDayKey` returned by the forecast; the sentence builds the line from them |
| 2B | P2-4 "reached" for a wrong-side target on two new surfaces | yes (proved for both goals) | the mapping row, with why it is true for every storable state; AS1b3 confirms |
| 2B | P2-5 T4 as written cannot pass | yes | the scan specified (comment-stripped, the defining file allowed, four names, a live case) |
| 2B | P2-6 T3's literal is escaped, and a second literal exists | yes (`:176`, `weight_trend_chart.dart:406`) | both named; presence check stated |
| 2B | P2-7 missing tests and mutations | yes | added to T1, T2 and the mutation list |
| 2B | P2-8 "isn't moving" is borderline false at 0.09 kg a week | yes | reworded to what the data supports |
| 2B | P2-9 docs list and naming notes | yes | added |
| 3A | converged; P2-1 the rounding expression unnamed, one direction untested | yes | the expression named; exact equality in both directions |
| 3A | P2-2 the cap's equality edge; "2.4 kg or more" | yes | tests keep 0.01 clear of the edge; "more than about 2.4 kg" |
| 3A | P2-3 `days > 728` is not exactly `weeks > 104` | yes (`nutrition_screen.dart:528`) | "to within half a day" |
| 3A | P2-4 the zero-distance case is reachable; its "(1 week)" sentence | yes | the reachable case written into step 5 and T2; the sentence flagged for the founder |
| 3A | the floor-0.15 figure is 8.8% under the full rule, not 11% | yes (11% was measured before the recency rule) | "9 to 11%" |
| 3B | converged; R3-1 the `remaining == 0` branch and `max(0, …)` are equivalent mutants | yes (worked through both `planDays` cases) | both deleted from the rule; the two T2 cases kept; the two mutations dropped |
| 3B | R3-2 no case in the band the factor mutant moves | yes | the 28 / 56 / 57 cases |
| 3B | R3-3 T4 must scan Dart only, with a word boundary | yes (`athlete_state_registry_test.dart:111`) | specified |
| 3B | R3-4 T5 compared the wrong pair of functions | yes | `deviceWeighIns(map)` against `recentWeighInKgs(map.entries, today)` |
| 3B | R3-5 criterion 4, OI-210, OI-688, the implausible weigh-in, the closure ledger | yes | owner row; both OIs named as checked; a 600 kg case in T1; no ledger (one unit) |
| 3B | R3-6 "no server function states a forecast" is loose | yes (`coach-one-rule.md:197`) | reworded |
| 3B | R3-7 the Home "Target reached" card is a third reader of reached | yes | added to AS1b3's list |
| 3B | note: a second month table | yes | `WeightCalloutCopy.dayMonthYear`, one table |
| author | found while drafting: `weight_trend.dart` needs a day-key formatter, and the only one is in a feature file | yes (`nutrition_history.dart:15`, two callers) | `dayKeyOf` moved unchanged to `day_key.dart` and re-exported, as `parseDayKey` was |
| record seat | two open P2: `dayKeyOf` has four call sites; `dayMonthYear` must avoid two pinned strings | yes | both written into the plan |
| build | the T1 claim "a 600 kg day leaves the rate unchanged" was false on a moving series (the test returned −0.567 for −0.5) | yes (the half's median moves to a neighbouring weigh-in) | the claim and the test now state the bound; no rule changed. On a flat series the rate is still exactly unchanged (the two evidence rows) |
| build | `weeks = max(1, …)` was an equivalent mutant: no path passes fewer than 7 days | yes | the `max` removed from the rule and the code; a comment says why |
| B-pass (`docs/reviews/ba392953d-review.md`) | 1 (P2) a weigh-in of 0 or less was taken as the current weight, and a Cut then read "reached" | yes (the profile branch asked `> 0`, the weigh-in branch only finite) | `forecastWeightKg` and `weightTrend` ignore a weight that is not a finite number above 0; `goalForecast` step 1 returns `none` for such a weight; tests and three mutants |
| B-pass | 2 (P3) the cap on `latestKg` instead of `fromKg` survived | yes | a case where the two caps differ; the mutant is red |
| B-pass | 3 (P3) the same-day tie rule was unpinned; `weightTrend` relied on a precondition | yes | the tie pinned (the last entry wins); `weightTrend` now keys by day, so a repeated day counts once |
| B-pass | 4 (P3) the "no reader yet" scan saw only `name(`; `weightTrend` threw on a non-finite weight | yes | a second scan on imports and exports of the three rule files (a tear-off, an alias, an export are found; live fixture); non-finite weights ignored |
| B-pass fix | removing the Build-with-weight-0 case left step 6's `none` with no case | yes | stated in step 6; the property that makes it unreachable is tested on a grid |
| B-pass delta (49843ca2f; verdict accepted) | all four findings confirmed closed by re-running each mutant; P3 note: the import scan missed a conditional import, a raw-string path, two directives on one line and a `part` | yes (probed by the seat) | the scan now looks for the quoted file name anywhere in comment-stripped source; the four spellings are in the live fixture; a conditional-import mutant is red |
| B-pass delta | P3 notes: step 6's `none` is unreachable and guarded by the grid only; the mutant count was not re-run by the seat | yes | the first is the stated design (step 6); for the second the driver's full output (every mutant, its result and the test that reddened) is attached to the pull request |
