# AS2b2: the weight trend entry of the Captain's Log (with AS2b1, the device half of OI-299)

Third AS2 landing. Base: `main` after AS2b1 merges (its code is on branch `as2b-captains-log-screen`). Design §3, §5 AS2, decision 25. Status: v3.1 (rounds 1 and 2 folded, `converged` in a confirming pass, its P3 notes folded). Built as one commit: the plumbing (D1, D2) has no use without the entry (D3 to D5). Tier: platform (the classifier on the plan's paths); classified again on the real diff. No server change. Behind AS2b1's flag `enable_captains_log` (default OFF); no new flag.

## Goal

A fifth entry on the Captain's Log screen: the direction and speed of the user's weight, from their own weigh-ins, with how sure it is, or what is still needed. It computes no fact: the rate is `weightTrend`'s (`lib/core/utils/weight_trend.dart`).

## Not in this landing

- The goal forecast sentence. It has six places of its own behind `enable_one_forecast` and it is about the target, not about what the log shows. The entry never says a date, a target or whether the movement is good.
- `enable_one_forecast` and `enable_goal_change_stamp` are neither read nor written here.

## D1. The road from the fact to the entry

`weightTrend` has ONE reader, `goalForecastViewOf`, behind `goalForecastProvider`; tests hold that. A second caller would be a second rule. So:
1. `GoalForecastView` gains `WeightTrend trend`: the value `goalForecastViewOf` already computes, unchanged. The seven existing readers rebuild when it changes, only with their flag on; none reads it (pin, T5).
2. `captainsLogProvider` reads `goalForecastProvider` inside the entry's own guard and uses `.trend` alone.
3. "All behind `enable_one_forecast`" becomes "every reader of the forecast or its sentence is behind `enable_one_forecast`; `captainsLogProvider`, itself behind `enable_captains_log`, reads the trend only". Every place that says the old rule: the header of `goal_forecast_provider.dart`; `one_forecast_flag.dart` (~16, ~20); `goal_forecast.dart:11`; the comment at `day_rollover_service.dart` ~480; `athlete-state.md` rows "Weight trend" and "Goal forecast"; `sot_registry.yaml` ~23698 and ~23754; `naming_conventions.md` ~884; `blast_radius.yaml` ~449; profile `CLAUDE.md`; the `enable_one_forecast` ledger entry; OI-711's text.
4. With both flags off nobody creates `goalForecastProvider`, as today. It is not auto-dispose, so once the Log screen has opened it lives on: harmless, because every other reader is behind its own flag.

A null view cannot reach the entry (`captainsLogProvider` has the same guards first). If it happened the entry would be `failed`: the builder takes a non-null trend and the provider throws a `StateError` on null. T4 holds it by overriding `goalForecastProvider` with null.

## D2. What the movement is called

The two numbers that decide what a rate means move, unchanged, from `goal_forecast.dart` to `weight_trend.dart` (which it already imports): `kForecastFloorKgPerWeek` (0.1 kg a week: not told from zero) and `kTrendMaxSharePerWeek` (1.5% of the trend line's weight a week: water, illness, a one-off step). Next to them, pure:

`WeightMovement weightMovementOf(WeightTrend t)`, in this order: `unknown` (confidence not usable, or no rate), `fastDown` / `fastUp` (`|kgPerWeek| > nowKg * kTrendMaxSharePerWeek`, by sign), `steady` (`|kgPerWeek| <= kForecastFloorKgPerWeek`), `down`, `up`. Judged on `kgPerWeek` as the trend gives it (3 decimals), never on the printed number.

The forecast keeps its own two comparisons: it asks about movement TOWARD the goal, the Log about movement at all. They must agree wherever both speak: for a usable trend toward the goal and a target not yet reached (`targetReached` is asked first), `steady` is `notMoving`, a fast one gives the plan's date (`planOnly`), the rest is dated from the trend (agreement test, T1). Away from the goal the forecast says "no clear movement toward" at any speed; the Log names the direction. Both are true; the pair is recorded in D5.

## D3. The entry

`CaptainsLogKind.weightDirection`, second in the list. Title **`WEIGHT DIRECTION`** (`WEIGHT TREND` is the Home and Reports chart).

New in `captains_log.dart`: `WeightDirectionReading({required WeightMovement movement, required double? perWeek, required bool metric, required int windowDays})` and `weightDirectionEntry(WeightTrend trend, {required bool metric})`. `perWeek` is the unsigned rate in the user's unit, rounded once to one decimal with the app's `roundChange` (`weight_change.dart`). `windowDays` is the INCLUSIVE count of the trend's window (`toKey` - `fromKey` + 1; 28 for a full one; below 1 with a goal day after today, which reads as a short window).

| Movement | State | Line (pounds the same way) | Detail | Chip |
|---|---|---|---|---|
| `down` / `up` | known | `Going down about 0.4 kg a week` / `Going up about 0.4 kg a week` | D | by confidence |
| `steady` | known | `Holding steady` | D | by confidence |
| `fastDown` | noPattern | `Down more than 1.5% of your weight a week.` | `If it goes on, check that you are eating enough.` | NONE |
| `fastUp` | noPattern | `Up more than 1.5% of your weight a week.` | `Weigh-ins on the same scale, at the same time of day, compare best.` | NONE |
| `unknown`, window under 20 days | needsMore | `Counts from the day your goal was last set. Shows after about three weeks of regular weigh-ins.` | none | NOT ENOUGH DATA YET |
| `unknown`, window 20 to 28 days | needsMore | `Needs weigh-ins spread well over the last N days: at least four days in the first half, four in the second, one in the last week.` | none | NOT ENOUGH DATA YET |
| no window (`fromKey` or `toKey` null: today's key unreadable; cannot happen today) | failed: `weightDirectionEntry` throws, so it is reported once like any other failure | the shared failed line | none | none |

D = `The middle of your later weigh-ins against the middle of your earlier ones, over the last N days.` N = `windowDays`.

Why each line is always true:
- "the day your goal was last set": a window under 28 days exists only because of `goal_changed_at`. The coach's goal switch writes that key on EVERY switch while `enable_goal_change_stamp` is off, also to the same goal (`tool_dispatcher.dart` ~1600), and `goalChangeDayKey` reads it whatever the flag says. So the line never says the goal CHANGED.
- "about three weeks": the two halves' middle weigh-in days must lie 10 days apart (`kWeightTrendMinCentreGapDays`). Someone who weighs in daily gets there at a window of 20 days (4.5 and 14.5), not at 19 (4 and 13.5). So the limit is twice that constant, derived from it in code, not a second number.
- "spread over ... four days in the first half ... one in the last week" are the three causes of a usable-length window that is not usable (`kWeightTrendUsableDaysPerHalf`, `kWeightTrendMinCentreGapDays`, `kWeightTrendMaxLastWeighInAgeDays`), for any N from 20 to 28.
- a rate above 0.1 always prints as at least 0.1 kg / 0.2 lbs; no guard is needed, a test holds it.
- a fast rate shows no number and no quality chip: the app does not vouch for that rate. Its words, and whether a fast fall needs a stronger line, are on the founder's list for the flip (OQ-AS2). Nothing here praises or warns about ordinary movement in either direction.

`captains_log_text.dart`: a title arm, a needsMore arm (the two texts by `windowDays`), a noPattern arm that returns lines AND a detail (today every noPattern detail is null, `captains_log_text.dart:26`; the other kinds keep null). `_noPattern` ends today in a silent default (`foodsNoPattern`); it becomes an exhaustive switch over the kind. The chip becomes null for a fast reading; the doc of `CaptainsLogEntry.reading` names every state that carries one (known, some noPattern, this kind's needsMore). the typedef's doc says so. The card already draws a null chip (the failed entry).

## D4. Units

The metric bool is `UserRepository.getUnitsMetric()`, read inside the entry's guard, before the `goalForecastProvider` read, next to `ref.watch(userProfileProvider.select((p) => p[kUnitsSystemKey]))`. The `select` matters because a units change leaves the view equal (records compare by value), and because a plain watch would rebuild all entries on every profile write. On this screen the units cannot change while it is open, but AS2c's Home card keeps the provider alive. A restore moves the restore tick, which the provider already watches.

`captains_log.dart` stays pure: `kLbsPerKg` moves from `goal_change_patch.dart` (which pulls in Hive) to a new `lib/core/utils/weight_units.dart` (not `unit_prefs_rule.dart`, which is in the platform-tier sync list); `goal_change_patch.dart` re-exports it. The private copies of the factor in five other files stay as they are.

## D5. Other weight statements the user can see

They use other rules on the same weigh-ins, on purpose. `athlete-state.md` gets this table, so nobody "fixes" one into the other:

| Statement | Rule | When it differs from the entry |
|---|---|---|
| Home and Reports chart | every weigh-in over the range the user picks | a long fall beside `Holding steady` |
| Weight alert, Nutrition History months, weekly report | `weightChangeOver`: last weigh-in against an earlier one | one odd weigh-in moves it, not the entry |
| 28-day nudge | mean of 28 days against the 28 before | looks back 56 days |
| Forecast sentence (dark) | movement toward the target | away from the target it says "no clear movement toward" |
| A one-off step (new scale) | the trend's known limit (`weight_trend.dart` header) | the entry reads a rate until the window passes it |

The detail line D (over the last N days, the middle of the later against the earlier) is what tells the user why they differ. Coach: no tool states a weekly rate; that is said in `athlete-state.md` (`coach-one-rule.md` has rows for tools and functions only).

## D6. Tests (each red before the code)

- T1 `test/core/weight_trend_test.dart`: `weightMovementOf` at 0.1, 0.101, -0.1, the share limit equal and just over, each not-usable confidence. Agreement with `goalForecast` for Cut and Build over a grid of rates toward the goal, the target kept well away; the trend line already past the target (dated 7 days) and low confidence (`planOnly`) are cases of their own.
- T2 `test/profile/goal_forecast_view_test.dart`: the view's `trend` equals `weightTrend` of the same inputs, with and without a stamp.
- T3 `test/features/profile/captains_log_test.dart`: every row of D3, both units, the text at windows of 14, 19, 20 and 28 days and with a stamp in the future; a daily weigher has no reading at 19 days and one at 20; a null window is `failed`; the printed number never zero, each of the three causes of `unknown` (bunched weigh-ins too), both fast rows with their detail and no chip.
- T4 `test/contracts/captains_log_provider_behavioral_test.dart`, real box: a new weigh-in changes the entry; a units change alone changes the text and an unrelated profile write does not rebuild; a failure of this entry, and a null view (the provider overridden), leave the other four; a stamp present with `enable_goal_change_stamp` off gives the "last set" line; the Log on with `enable_one_forecast` off; the day rollover moves the window; an account switch shows none of the first account's weigh-ins.
- T5 pins. `one_forecast_flag_off_identity_test.dart`: the reader list gains `captains_log_provider.dart`, which reads `.trend` and never `.sentence`, `.forecast`, `.weightKg` or `OneForecastFlag`; of the files that name `goalForecastProvider`, no other names `.trend` (admin files use that word for something else); mutated once. `athlete_state_registry_test.dart`: `_ruleFileImporters['weight_trend.dart']` gains `captains_log.dart`, whose import is pinned to `show WeightTrend, WeightMovement, weightMovementOf`; `weightMovementOf` gets its own reader pin (that file alone) and stays out of `_ruleHomes`; the new exports, if any; the registry rows.
- T6 tests that count entries, updated to five and never loosened. Those that pick one by position (`entries[1]`, `skip(1)`) pick it by KIND instead, so the new second entry cannot stand in for another: `signed_out_provider_rebuild_behavioral_test.dart` ~441, `captains_log_provider_behavioral_test.dart` ~101, `captains_log_test.dart` ~200, `captains_log_screen_test.dart` ~30, ~125, ~168, `captains_log_profile_row_test.dart` (its "no forecast file" case becomes "the trend only"; flag off still creates neither provider; flag on creates the forecast provider only when the Log opens). The identity test's fixture of legacy bodies is not touched.
- T7 screen: five cards at text scale 2.0, the longest line, a card without a chip.
- Mutants: every boundary, every arm of D3, the `select`, the unit factor, the inclusive count, the chip rule, `.trend` read outside its guard.

## D7. Docs

`athlete-state.md` (reader rows, the numbers' new home, the movement rule, the D5 table), the D1.3 places, `sot_registry.yaml` cites, `naming_conventions.md` (`WeightMovement`), the `enable_captains_log` ledger entry, `functionality-flow.md` PROF-23, OI-299 (what is left: AS6a), OI-705.

## Review log

Round 1, seat A (wiring) and seat B (words): `needs-changes`.

| Finding | Answer |
|---|---|
| A P1, B P1 the stamp exists with its flag off, also for an unchanged goal | the line says "last set"; T4 case; old D5 withdrawn |
| B P1 "it settles" is false comfort, under a quality chip | new words, no chip, a line about eating enough; founder's list |
| B P1 six other weight statements can differ | D5 table and the detail line |
| B P1 title already used | `WEIGHT DIRECTION` |
| A P1 red tests not named | T6 |
| A, B P2 inclusive count; the short-window line wrong at 14 to 27 days | `windowDays`; two texts by length |
| A P2 watching the whole profile rebuilds on every write | `select` |
| A P2 "one rule" is two expressions | said so; agreement test |
| A P2 `captains_log.dart` would stop being pure | the factor moves to core |
| A P2 allowlist, exhaustive switch, reading class | D3, T5 |
| B P2 dead "at least 0.1" guard; rounding helper | dropped; `roundChange` |
| B P2 one-off step reads as a rate | D5 row; the rule is AS1b's and stays |
| B P2 a chip beside "Going down" could read as praise; under 18 or underweight | the chip says READING, about the data; the entry praises nothing; the words are on the founder's list |
| A P3 the old rule stated in more places | D1.3 |

Round 2, a fresh seat: `needs-changes`, no P0.

| Finding | Answer |
|---|---|
| P1 a fast rate has no direction | `fastDown`, `fastUp` |
| P1 the fast detail would never print | the noPattern arm returns a detail |
| P1 the factor would move into a platform-tier file | `weight_units.dart` |
| P2 "two weeks" is not enough even for a daily weigher | 20 days, derived; "about three weeks" |
| P2 "spread out" unclear at short windows | those windows get the first text; the second says where the days fall |
| P2 an unreadable today's key would read "last set" | its own row, `failed` |
| P2 the `.trend` pin fails on the base | scoped to the forecast provider's readers |
| P2 position-based picks shift | T6 picks by kind |
| P2 agreement test needs its exclusions | T1 |
| P2 too large | one landing: the plumbing alone has no use, and a second pull request would repeat every check for nothing |
| P3 the chip as praise; "eating enough" | on the founder's list with the other words |

Confirming pass (the round 2 seat, on v3): `converged`, no P0 to P2. Its P3 notes: the doc of `reading`, the null window throws, the `select` first, a bunched case in T3: folded above (its note on a first commit fell away with the single commit). The platform tier comes from the documents this landing edits; the record carries `bpass: accepted`.

**Code review (PR 589, `docs/reviews/e1fd407b2-review.md`).** One P2, four P3, no P0 or P1. The words of a fast change lost "Often water or a change of scale": a fast reading rests on eight weigh-in days or more, so the comfort had no ground. The line asking for weigh-ins says "at least" and "spread well", because the four, four and one days are needed and not always enough.
