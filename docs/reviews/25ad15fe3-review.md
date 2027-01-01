---
reviewed_at: 2026-12-24T00:28:00+05:30
staged_against: 25ad15fe3 (base 206902ad2, pull request 620)
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, test_vacuity, false_doc_claim, safety_input_staleness, unit_and_bound_arithmetic]
findings_count: 10
verdict: accepted
verdict_note: accepted by the author under the founder's delegation, every finding terminal
---

# Code Review — 25ad15fe3 (AS4a-1, DAILY BURN, dark behind enable_captains_log)

Counts: 0 P0, 0 P1, 2 P2, 8 P3. Everything below was read against the code at 25ad15fe3 in a read-only worktree; the runs were in a copy (see Seat notes).

## Finding 1 — P2 — safety_input_staleness / writer_reader_drift
- **file:line:** lib/features/profile/services/calorie_safety.dart:24 (reader); lib/core/services/health_sync_service.dart:376-385 (writer of the weigh-in the number uses); lib/features/profile/providers/daily_burn_provider.dart:43 (the series the number is made from)
- **claim:** `mayShowBurn` decides "underweight" from `profile['current_weight_kg']`, but the number itself is made from the weigh-in series (`history.weights`). Home's weight tile writes both (home_provider.dart:910), but a Health Connect weigh-in writes only `healthBox['weight_<day>']` (health_sync_service.dart:376-385: `put(weightKey, {...'source': 'health_connect'})`, no profile patch). A user who loses weight to a body mass index under 18.5 through synced weigh-ins (or through an older profile weight) keeps the entry and its number, which is the person the guard says it must not serve ("a thin person who wants to lose is the one it must not", plan D3). The guard's input is staler than the data it guards. The test `from a body mass index of 18.5 on` pins the arithmetic only, with the weight handed in.
- **verification:** `grep -n "weight_\$todayStr" lib/core/services/health_sync_service.dart` (writer, no profile write in that block); `grep -n "current_weight_kg" lib/features/profile/services/calorie_safety.dart`; write a contract test: profile weight 70, height 175, a synced series ending at 52 kg, expect the entry left out.
- **suggested-fix:** take the weight for the index from the latest weigh-in of the same series the provider already holds (profile weight only when there is none), inside the same `select` record (so a write of anything else still rebuilds nothing).
- **status:** fixed (`burnShownFromKg` gives the weight from which on the entry is shown; the provider compares the forecast's current weight, the newest weigh-in or the profile's; contract test `who may see it: by the newest weight the app knows`, both directions)

## Finding 2 — P2 — test_vacuity
- **file:line:** test/contracts/daily_burn_writer_to_reader_test.dart:175-179
- **claim:** "A profile write of something else computes nothing again" asserts `calls == 0` on `captainsLogProvider`. The provider chain returns EQUAL records after an unrelated profile write (`DailyBurnView` is a record of records, compared by value; `goalForecastProvider` the same), and Riverpod notifies a dependent only when the value is not equal. So `calls` stays 0 whether `dailyBurnProvider` uses `select` (daily_burn_provider.dart:32) or watches the whole profile and recomputes on every profile write. The behaviour the plan lists ("a profile write of another key does not rebuild the provider") is therefore not tested; the `select` is unprotected. (Reasoned from the code; NOT run: my 8 mutants were spent, see Seat notes. Mutant 7 shows the test does protect the CONTENT of the select, `sinceKey`.)
- **verification:** replace `ref.watch(userProfileProvider.select((p) => (...)))` by `final p = ref.watch(userProfileProvider); final who = (shown: mayShowBurn(p, nowWall()), floorKcal: ..., sinceKey: goalChangeDayKey(p));` and run the file; expect it to stay green. Count builds of `dailyBurnProvider` itself (a `debugPrint` seam or a `ProviderObserver.didUpdateProvider` on that provider) instead of notifications of the log.
- **suggested-fix:** count computations with a `ProviderObserver` (or a wrapper provider override) on `dailyBurnProvider`.
- **status:** fixed (the test counts how often the weigh-ins are walked, on `dailyBurnProvider` itself; the plain watch reddens it)

## Finding 3 — P3 — false_doc_claim
- **file:line:** docs/architecture/athlete-state.md:13
- **claim:** the row says the kcal of a kilogram is `BmrCalculator.kcalPerKg`. The public constant is `BmrCalculator.kcalPerKgBodyWeight` (bmr_calculator.dart:42); `kcalPerKg` exists nowhere in `lib/`. The plan (D2 step 6) uses `kcalPerKg` as shorthand, the registry row copied it as a symbol.
- **verification:** `git grep -n "kcalPerKg\b" -- lib docs` (only the two doc lines).
- **suggested-fix:** write `kcalPerKgBodyWeight`.
- **status:** fixed (`kcalPerKgBodyWeight`)

## Finding 4 — P3 — false_doc_claim
- **file:line:** docs/architecture/athlete-state.md:97 ("asks for a good day and nothing more"); plan D2 step 2 ("Nothing else is asked of a day, so the count is the one the `FOOD LOGGING` entry speaks of")
- **claim:** the code also drops a good logging day whose calories are 0 or not finite (daily_burn.dart:199: `isGoodLoggingDay(d) && d.calories.isFinite && d.calories > 0`). Probe in the copy: 27 days, every second one a two-meal day with 0 kcal: `foodDays` 14, not 27. A day of two zero-calorie logs (black coffee, water-like items) is a good day for FOOD LOGGING and no food day here, so the two counts can differ and the line "N good logging days" in the detail can be lower than the FOOD LOGGING entry's number for the same days.
- **verification:** `sed -n 195,201p lib/features/profile/services/daily_burn.dart`.
- **suggested-fix:** either say "a good logging day with calories" in the docs and the detail, or drop the filter (a 0-kcal day would then lower the mean; the low-day rule already handles it).
- **status:** fixed in the documents (a good day WITH calories; the filter stays: a day of water and black coffee is no food day)

## Finding 5 — P3 — false_doc_claim
- **file:line:** docs/architecture/athlete-state.md:42 ("never a number outside 800 to 6,000")
- **claim:** the rule's test is on the UPPER end of the range, not on the estimate: `kcal + dailyBurnHalfRange < 800 || kcal > 6000` (daily_burn.dart:168-169). So a known estimate can be under 800 (kcal 750, error 200: upper end 950 passes) and the printed upper end can be over 6,000 (kcal 5,900 plus its error). The rule row should say "an estimate whose upper end is under 800, or that is over 6,000, is no number".
- **verification:** `sed -n 168,171p lib/features/profile/services/daily_burn.dart`; test "does not fit when even the upper end is under 800" pins the upper-end form.
- **status:** fixed in the documents (the upper end is what is tested)

## Finding 6 — P3 — false_sentence
- **file:line:** lib/features/profile/services/captains_log_text.dart:192-193; lib/core/copy/captains_log_copy.dart (`burnEarly`)
- **claim:** `The first weeks are rough; more logging narrows it.` is printed for EVERY `medium` reading that is not a low-days case, whatever the window. A user on a 56-day window with a noisy scale (error 12%) reads "the first weeks are rough" in week 9. The sentence is true only for a short window.
- **verification:** `sed -n 186,194p lib/features/profile/services/captains_log_text.dart`; the reading carries `windowDays`.
- **suggested-fix:** a second sentence for a window of 56 ("A noisy scale or uneven days keep this wide; steadier weigh-ins narrow it") or say "this reading is still rough".
- **status:** fixed (that sentence only in a window under 56 days; in the longest `Uneven days keep this wide; steady logging and weigh-ins narrow it.`)

## Finding 7 — P3 — unbounded_range
- **file:line:** lib/features/profile/services/captains_log.dart:339-352 (`dailyBurnEntry`)
- **claim:** the range has a floor of 10% either way and no ceiling. Probe in the copy (27 uneven food days, scattered weigh-ins): `Your logs suggest about 2,400 to 5,000 kcal a day`, chip `ROUGH READING`, a 2,600 wide range stated as a sentence. The plan's table has widths of ±10 to ±35%; a user outside it gets a range that says nothing and is printed like the others.
- **verification:** `sed -n 339,352p lib/features/profile/services/captains_log.dart`; `test/zz_probe2_test.dart` case B in the copy.
- **suggested-fix:** a width above one-third of the middle is `needsMore` ("more logging narrows it") or `noPattern`, decided in `dailyBurnOf`, not in the entry.
- **status:** fixed in `dailyBurnOf` (an error over a third of the estimate is `needsMore`, gap `uneven`, with its own line)

## Finding 8 — P3 — advice_reading
- **file:line:** lib/core/copy/captains_log_copy.dart (`burnAtMost`); lib/features/profile/services/captains_log_text.dart:174-178
- **claim:** the bold line `Your logs suggest at most about 1,200 kcal a day` does not say what the number is; "the calories that would keep your weight level" is in the detail under it. Read alone (Home never shows it, but a screenshot, a screen reader that stops at the line, or the card at text scale 2.0 does), "at most" is a ceiling on eating, for a small woman who logs 1,100. The chip under it can be `GOOD READING`. The detail's own first sentence and "not a limit on what to eat" are right; the headline carries no such words. Plan seat C accepted this; I list it because the person it reaches (logs little, weight steady) is the one for whom a ceiling is advice.
- **suggested-fix:** put the object in the line: `Your logs suggest your weight holds at about 1,200 kcal a day or less`, or drop the numeral for this case and say "Your logs suggest a low number; it is in logged calories".
- **status:** fixed (the line says what the number is, for both forms: `By your logs, your weight holds at about 1,200 kcal a day or less`; the detail no longer repeats it)

## Finding 9 — P3 — stale_comment
- **file:line:** lib/features/profile/providers/captains_log_provider.dart:57 (unchanged by the diff)
- **claim:** "when that history cannot be read, the four that need it are `failed`". `dailyBurn` now needs the history too (through `dailyBurnProvider`, line 41 of that file), for a user who is shown it: five. The comment also lists what the provider follows (food history, forecast, units, calendar week) and leaves out `dailyBurnProvider`.
- **verification:** `sed -n 49,64p lib/features/profile/providers/captains_log_provider.dart`.
- **status:** fixed (five, and through which provider)

## Finding 10 — P3 — guard_bounds
- **file:line:** lib/features/profile/services/calorie_safety.dart:21-24; `_positive` (line 29)
- **claim:** height and weight are checked to be above 0 and finite and nothing else. `BmrCalculator.calculateTargets` already treats `heightCm > 300` as invalid (bmr_calculator.dart:136). A height typed as 17.5 or 1.75 (feet or metres) gives an index in the hundreds, which passes `>= 18.5`: an underweight user with a damaged height is shown the entry, the fail-open direction. A height of 1750 hides it (fail-safe). Test `no height or weight, or none that is one` stops at 0, negative, NaN, infinity, a string.
- **suggested-fix:** a plausible band (height 100 to 250 cm, weight 25 to 400 kg, as the app's other readers do) and anything outside it is "not shown".
- **status:** fixed (a height of 100 to 250 cm, the bounds of the profile editor; outside them the entry is not shown at any weight)

## Founder triage notes
Triaged by the author under the founder's delegation (2026-12-16): F1 to F10 fixed in the commit after 25ad15fe3; each finding was read against the code first.

## Tuning entry
- **2026-12-24** - blast-radius account - 10 findings (0 P0, 0 P1, 2 P2, 8 P3); 0 false_alarm known; tuning: a safety guard's input must be the SAME series the guarded number is made from (the Health Connect weigh-in does not reach the profile weight); a "computes nothing again" test that counts notifications of a provider whose output is a record is vacuous (equal records notify nobody), count the computation itself.

## Seat notes

Result lines (one per item). Method: Dart rule read line by line against the plan and `athlete-state-as4a1-sim.py` `read()`; an independent Python reference written from the plan text (not from the Dart) agrees with the Dart rule to the last digit on three hand cases; eight own mutants; the seven test files run in a copy.

- **C1 rule: clean, no finding on the rule itself.** Bounds, both sides, checked against `read()`: 14 food days, 6 per half, 2 weekend and 2 other days, 8 weigh-in days (4 per half through the trend), a weigh-in at most 7 days old, centre gap at least 10, fast at more than 1.5% a week, 800 on the upper end, 6,000 on the middle, low-day cut at half of the middle of both groups, the halves `length ~/ 2` for the food (`f.day < length ~/ 2`, daily_burn.dart:220) and for the trend (`d < half`, weight_trend.dart:179) are the same split, so 56/42/28 give 28/28, 21/21, 14/14 and a goal-cut window of 21 days gives 10/11. The food window ends the day before `asOfKey` (`day < length - 1`), the weigh-ins end on it; a weigh-in or a food day after `asOfKey` is ignored on both sides (trend `d > length-1`; `age >= 0` in the fresh check). Units: kg a week times 7700/7 is kcal a day; the error's `/(gap/7)` and the sim's `/gap*7700` agree algebraically. Hand cases, Dart output equal to my reference: (a) Monday 2026-12-21, window 28, 27 food days, 14 weigh-ins every second day: kcal 2669.2105, error 327.7702, rate -0.35, error 0.061; (b) a goal change 20 days before cuts the 56/42/28 windows to 21 days, 20 food days, 11 weigh-ins: kcal 2732.9673, error 479.7807, rate -0.286; (c) 56 days with a 700 kcal day every ninth day: kcal 2271.9342, error 192.4835, as logged 2193.6297, low-days part 78.3046. Weekday of a key: `DateTime.utc(...).weekday`, Saturday/Sunday by `isWeekendDayKey`. Division by zero: `food.length - 2 >= 12`, `other` and `weekend` lists at least 2, gap at least 10 by `usable`. NaN, infinity and non-positive calories: skipped (daily_burn.dart:199); non-finite weights skipped in the trend. Unsorted input, doubled day: the map keeps the last; `ins.any` in the fresh check is order-free. Two small differences from the simulation, neither a defect: the fast test uses `nowKg` (clamped to the late half's weights) where the sim uses the late median, and the rate is rounded to 3 decimals (0.5 kcal). One thing documented wrongly: Findings 4 and 5.
- **C2 weight_trend readers: unchanged.** The only other caller is `goal_forecast_view.dart:58` (passes no window); `goal_forecast.dart:151` reads `kWeightTrendWindowDays`, still 28 and still in place. Every field but the new `kgPerWeekError` is computed by the same expressions: the diff only names `earlyMid` (a local) and `length == windowDays` is `== 28` by default. The error cannot throw: each half has at least 2 weigh-ins (`kWeightTrendMinDaysPerHalf`), gap is above 0. 40 trend tests pass.
- **C3 entry: Findings 6, 7, 8 (and 4 for the count).** No kcal figure under the floor in any path: `from < floorKcal` becomes null (mutant 6 shows the boundary is pinned), `to = max(rounded, floor.round())`; the detail has no kcal figure; Home names the title only. Rounding: `(x/100).round()*100`, half away from zero, tested. Inverted range is impossible (half >= 0). Hidden user: `dailyBurnEntry` is not reached, `captainsLogOf` leaves the kind out; the places that count or list entries (`knownKindsOf`, `captainsLogAnnouncedOn`, the news `all` check, the screen's `hasKnown`) work on the entries that exist, so a hidden user is never listed; the news `all` early exit never fires for a hidden user, which costs one look a day, as for a user with no sleep data.
- **C4 provider: follows what it must; one gap in the test (Finding 2), one in the input (Finding 1).** Follows: a meal, a weigh-in, a restore and midnight through `nutritionHistoryProvider` (watches `dailyNutritionProvider`, the weight list, the restore tick, `istTodayStr()` at build); a goal change, a birth-date edit, a gender change and a weight in the profile through the `select` record; an account switch and sign-out through the token and the owner. Misses: a Health Connect weigh-in changing the profile weight (Finding 1). Because the provider is `autoDispose` and only the open log (or Home's once-a-day `ref.read`) keeps it alive, a hidden user who turns 18 is shown at the next opening: no staleness. Cost, measured here with 731 food days and 731 weigh-ins (JIT test run, not a phone): 1.9 ms for a reading that is known at once, 3.7 ms when both Monday's and today's reading run three windows each; it runs when a meal or weigh-in changes while the log is open, and once per Home look. A throw in the history or the rule reaches `captainsLogOf` as a failed entry and `retryCaptainsLog` invalidates the provider (tested).
- **C5 safety: Findings 1, 8, 10.** Who sees a number: 18 or older on the birthday (`ageYearsOn` counts the birthday itself; test "17 and 18"), a readable date of birth, a positive height and weight, an index of 18.5 or more, or a goal with `deltaMult > 0`. An underweight user with a gain goal sees the entry, including the "at most" line with the floor; that is the plan's decision (D3). No sentence says to eat less; the "at most" headline can be read as a ceiling (Finding 8). A damaged height fails open at the low end (Finding 10).
- **C6 Home and news: nothing false, nothing twice.** `knownKindsOf` takes `known` only, so the progress and `noPattern` states are never announced; a known entry is announced once per kind (`stored.containsKey`), so the flapping of a reading at 18.5 or at a bar never announces again; the first look of a user takes everything known as read (baseline). Between the announcement and the opening a Monday reading can fall back to a `needsMore` today reading; the card would then name an entry that shows progress. The same is true of the other entries; I count it as the accepted trade of an announce-once card, not a finding.
- **C7 tests: 8 mutants, all killed; one assertion is vacuous (Finding 2); no clock or order problem found in the files that ran.** Mutants (exact edit, result): 1 `daily_burn.dart` `day < length - 1` -> `day < length` (asOf day's food counts): 6 reddened in `daily_burn_test`; 2 `f.day < length ~/ 2` -> `<=` (early half one day wider): 1 reddened (`5 food days before the middle`); 3 `_usualDay` `5*other + 2*weekend` -> `2*other + 5*weekend`: 6 reddened; 4 doesNotFit on the upper end -> on the middle (`kcal < kBurnMinKcal`): 4 reddened; 5 low-day shift on the middle only, not on the error (`error: error`): 2 reddened; 6 `captains_log.dart` `from < floorKcal` -> `from <= floorKcal`: 1 reddened (`a lower end under the floor ... is not printed`); 7 `daily_burn_provider.dart` `sinceKey: goalChangeDayKey(p)` -> `sinceKey: null`: 1 reddened (`ten weeks of logs, and what changes them`); 8 `calorie_safety.dart` BMI `>=` -> `>`: 1 reddened (`from a body mass index of 18.5 on`). Each edit applied once (`count == 1` before, `applied=1` after) and the copy was byte-compared with the worktree afterwards. Time: `daily_burn_test` 14.7 s, trend 15.2 s, safety 14.3 s, log 15.5 s, contract 46 s (`@Timeout` 3 minutes, no `Process`), registry 39.5 s, screen 22.1 s: none a CI problem. The contract test builds its history from `DateTime.now()` (the writers take a `DateTime`), and reads a Monday as `_monday` from the same IST day, so the expected words follow the weekday; I reasoned that every weekday gives 55/55 on the 56-day window (the 20-days-ago hole is inside any Monday's window) but ran it on one weekday only (Thursday). The "goal set yesterday" step holds on every weekday by the same reasoning.
- **C8 docs: Findings 3, 4, 5, 9** (the code comment of 9 is not in the diff but was made false by it). The registry rows, the SoT concept (`daily_burn`, writers `daily_burn.dart` and `calorie_safety.dart`, readers the provider and the log), the naming rows (`DailyBurn.errorKcal`, `WeightTrend.kgPerWeekError` exist), `blast_radius.yaml`, the profile `CLAUDE.md` paragraph, the functionality row (PROF-23: five entries listed, count matches), OI-706 and the plan-review record (3 rounds, `bpass: pending`) were each checked against the code and are true apart from those. Not checked for lack of access: the live figures "of 83 logged days 39 had two or more slots" in athlete-state.md (a live read of test accounts).

### Not done
- A ninth mutant: `select(...)` -> a plain watch of the profile, to prove Finding 2 by run (the brief caps own mutants at 8; the claim rests on reading `Provider`'s equality and the equal records, not on a run).
- The Dart measure (`athlete-state-as4a1-measure.dart.txt`) was not re-run (1,000 users a row is far over the 90 s a test file gets); I took its log as given and checked the rule it measures against the plan by hand instead.
- The Python simulation was not re-run.
- The contract test and the screen/news tests were run on one weekday (Thursday 2026-12-24 IST) only, not on a Monday or a Sunday.
- Live data (Supabase) and a device: none touched, as the brief says.
- No full `flutter analyze` and no full suite (not on the list); the files I ran passed on the unmutated copy: 56, 40, 7, 37, 5, 41, 12 tests.
- Whether Riverpod's default `Provider` compares by `==` in the pinned version was taken from its documented behaviour and from the plan's own remark ("an equal number notifies nobody"), not looked up in the package source in the pub cache.
