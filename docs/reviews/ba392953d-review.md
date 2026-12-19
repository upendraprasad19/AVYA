---
reviewed_at: 2026-12-19T21:56:19+05:30
staged_against: ba392953d
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [guard_without_its_mirror, writer_reader_drift, blast_radius_mismatch, secrets_in_tree, function_exception_swallow, unawaited_no_error_sink]
findings_count: 4
verdict: accepted
verdict_note: delta round 49843ca2f, no open P0/P1/P2; four P3 notes in the Delta round section
---

# Code Review - ba392953d

## Finding 1 - P2 - guard_without_its_mirror
- **file:line:** lib/features/profile/services/goal_forecast.dart (forecastWeightKg, weigh-in loop `!w.$2.isFinite`) vs the profile branch `profileKg > 0`
- **claim:** The profile weight is guarded as finite AND above 0; the weigh-in is guarded as finite only. `weighIns` (weight_change.dart:22) drops only non-finite values, so a 0 or negative weigh-in inside 28 days is returned as the current weight and wins over a good profile weight. Probe: `forecastWeightKg([('2026-12-18', 0.0)], profileKg: 80, todayKey: '2026-12-19')` returns `kg: 0.0`; `goalForecast(lose_fat, target 70)` then returns `reached` ("You've reached your goal weight!"), because `targetReached` counts any weight at or under the target. `weightTrend` also takes such a value into its medians. The device path (`weightEntriesOf`, weight_entries.dart:36) filters `<= 0`, but `weighIns` does not, and the plan names `weighIns` as the only precondition.
- **verification:** throw-away test in the scratch tree printed `W=(dayKey: 2026-12-18, kg: 0.0)` and `F=ForecastKind.reached`.
- **suggested-fix:** skip `w.$2 <= 0` in the loop (the same bar as the profile branch), and in `weightTrend`; add a case to each test file.
- **status:** accepted (fixed in the fix commit: `forecastWeightKg` and `weightTrend` ignore a weight that is not a finite number above 0, `goalForecast` step 1 returns `none` for one; cases in both test files; mutants W21, W22, G25, G26, G29 red)

## Finding 2 - P3 - guard_without_its_mirror
- **file:line:** lib/features/profile/services/goal_forecast.dart (cap test `toward <= fromKg * kTrendMaxSharePerWeek`)
- **claim:** Mutant: `fromKg` replaced by `latestKg` in the cap only. All three suites stay green (66 pass). The plan says `fromKg` (the trend line's weight); the tests never separate the two weights at the cap, so a regression to `latestKg` is silent. Same survivor class as the one the plan covers for `planDays`, which is killed.
- **verification:** change `fromKg * kTrendMaxSharePerWeek` to `latestKg * kTrendMaxSharePerWeek`; `TZ=Asia/Kolkata flutter test test/profile/goal_forecast_test.dart`.
- **suggested-fix:** add a case where `nowKg` and the last weigh-in differ by enough that `toward` sits between the two caps.
- **status:** accepted (fixed: a case where the trend line's cap and the last weigh-in's cap differ, `the cap is a share of the trend line's weight`; mutant G28 red)

## Finding 3 - P3 - guard_without_its_mirror
- **file:line:** lib/features/profile/services/goal_forecast.dart (forecastWeightKg tie rule `!day.isBefore(lastDay)`)
- **claim:** Mutant `day.isAfter(lastDay)` (first of a same-day pair wins instead of the last) survives all three suites. Input is documented as one entry per day, so the tie is not reachable for valid input, but the code spends a comparison on "last wins, as weighIns does" and nothing pins it. Related: `weightTrend` does not de-duplicate and counts entries as "days", so a caller that skips `weighIns` gets inflated `earlyDays` / `lateDays` and a `medium` confidence on a few days (precondition only, no test or assert).
- **verification:** `day.isAfter(lastDay)` mutant; run goal_forecast_test.dart.
- **suggested-fix:** a two-entries-one-day case in test/profile/goal_forecast_test.dart, or drop the tie handling.
- **status:** accepted (fixed: the tie pinned, `of two entries on one day the last wins`, mutant G27 red; `weightTrend` now keys weigh-ins by day index, so a repeated day keeps its last entry and counts once, mutant W23 red)

## Finding 4 - P3 - guard_without_its_mirror
- **file:line:** test/contracts/athlete_state_registry_test.dart (`ruleUsesOutsideHome`, regex `\bname\(`)
- **claim:** The "no reader in lib/ yet" scan matches only a call spelled `name(`. A tear-off (`final f = goalForecast;`, `.map(weightTrend)`) or a call written `goalForecast\n(` is missed, and the scan-is-live fixture has no such case. A reader added in that spelling passes the contract. Also: `weightTrend` throws `UnsupportedError` (`_round3` calls `.round()` on NaN or infinity) for a non-finite weigh-in, while `forecastWeightKg` filters those; only the precondition protects it.
- **verification:** `grep -n "RegExp('\\\\\\\\b\$name" test/contracts/athlete_state_registry_test.dart`.
- **suggested-fix:** use `\bname\b` outside the home file, minus the definition; add a tear-off row to the fixture; skip non-finite weights in `weightTrend`.
- **status:** accepted (fixed: `ruleFileImportsOutsideAllowlist` scans every import and export of the three rule files, with a live fixture holding a tear-off through an alias, a `.map(weightTrend)` and an export; mutant R3 red while the call scan alone misses it; a non-finite weigh-in is ignored by `weightTrend`)

## Checked and found clean, by lens
- **guard_without_its_mirror, mutants run** (files: weight_trend_test, goal_forecast_test, forecast_sentence_test; each restored with `git checkout -- lib/`):
  - M1 `d > length - 1` to `d > length`: killed.
  - M6 early-half minimum 2 to 1: killed (2 red).
  - M11 thinner half (min to max): killed.
  - M12 last weigh-in day (max to min): killed (10 red).
  - M16 `length - 1 - lateCentre` to `length - lateCentre`: killed.
  - G8 `planDays` from `fromKg` to `latestKg` (trend path): killed.
  - G9 planOnly `planDays` from `latestKg` to `fromKg ?? latestKg`: killed.
  - G21 `targetReached` on `nowKg`: killed (3 red).
  - G23 target `<= 0` to `< 0`: killed.
  - G16 `profileKg > 0` to `>= 0`: killed.
  - S `sinceKey` after today no longer ignored: killed.
  - G26 cap on `latestKg`: SURVIVED (finding 2).
  - G14 tie rule first-wins: SURVIVED (finding 3).
- **Spec against code** (plan sections 2 to 4): window, halves, medians, rate rounding, clamp, confidence thresholds, decision order, floor, cap, behind rule, horizons, weeks from days, sentence texts all match line by line. Probes: unpadded day key is ignored (0 days counted), a NaN weigh-in in a flat series did not throw in the probe (the NaN landed in a median; rate 0.0), constants in docs/architecture/athlete-state.md equal the code's.
- **writer_reader_drift:** `dayKeyOf` body identical in day_key.dart; nutrition_history.dart re-exports it, keeps its line numbers (4-line comment); the only sot_registry cite of that file (docs/sot_registry.yaml:6573) is unmoved; no cite of weight_callout_copy.dart or day_key.dart exists. Boards: OI-703 is in closed_issues.md only; OI-711/712/713 are in open_issues.md. naming_conventions rows name symbols that exist.
- **blast_radius_mismatch:** lib/core/** is account, matches the declared tier; no catastrophic path touched.
- **secrets_in_tree:** no credential-shaped literal in the diff (grep of `sk-`, `rzp_`, `AKIA`, `BEGIN`).
- **function_exception_swallow:** no `.functions.invoke(` in the diff.
- **unawaited_no_error_sink:** no `unawaited(` in the diff; all new code is synchronous.

## Founder triage notes

Author triage (2026-12-19): all four findings accepted and fixed in the commit that follows `ba392953d` on the branch; none is a false alarm. The verdict line is left for the delta round to settle.

Author note after the delta round (2026-12-19): delta P3 note 1 is fixed in the commit after `49843ca2f` (the scan matches the quoted file name anywhere in comment-stripped source; a conditional import, a raw-string path, two directives on one line and a `part` are in the live fixture; mutant R4 red). Note 2 is the stated design (plan step 6). Note 4: the mutation driver's full output is attached to pull request 578.

## Delta round (49843ca2f)
Seat: delta reviewer, context-blind, scratch tree detached at 49843ca2f. Five named test files plus registry test green (101 pass in the last run).

**Findings 1 to 4: all closed.** Mutants run on the fix commit, each restored:
- F1: `w.$2 <= 0` dropped in `forecastWeightKg` (goal_forecast_test red); `kg <= 0` to `kg < 0` in `weightTrend` (weight_trend_test red); `latest.kg <= 0` to `< 0` in `goalForecast` (goal_forecast_test red).
- F2: cap on `latestKg`: red (`the cap is a share of the trend line's weight`).
- F3: `day.isAfter(lastDay)`: red (`of two entries on one day the last wins`).
- F4: a lib file with an aliased import of goal_forecast.dart and `gf.goalForecast;` (no `goalForecast(`): athlete_state_registry_test red (the import scan; the call scan alone would pass).

**New mutants and probes:**
- `byDay[d] = kg` to `putIfAbsent` (first wins): red.
- Iteration order of `byDay`: nothing depends on it (medians sort; min / max / last-day loop is a full scan; `lateKg.first` only seeds). Equivalent, no test needed.
- Order of the two `continue` lines in `forecastWeightKg`: equivalent (both continue).
- Grid test: `canProjectGoalDate` gate 0.1 to 0.6: red (grid and decision-order test). `kTargetReachedWindowKg` 0.5 to 0.05: grid stays green, which is right (the gate calls `targetReached`, so the property holds for any window); the window is pinned by `4. reached is asked before the trend` (red) and the target_weight_check tests. Not vacuous: 20,000+ pairs asserted.
- Import regex probes (same pattern, scratch test): caught: relative sibling, double quotes, `show`, `deferred`, newline after `import`, indent. Not caught: `part 'goal_forecast.dart';`, a conditional import `import 'a.dart' if (...) 'goal_forecast.dart';`, two directives on one line, raw-string path. `x_goal_forecast.dart` correctly not matched.
- Guards compared with ba392953d: test counts 29 to 31, 30 to 32, 13 to 14; expect counts only rise. The two removed cases (step 6 none, over the cap and no plan date) both used `latestKg: 0`, which step 1 now answers `none`; the grid plus the weight-0 loop replace them. Reason accepted: with weights finite and above 0, step 6's `none` is unreachable.
- Documents (plan sections 2, 3 steps 1 and 6, review log rows; athlete-state.md; OI-703 entry) say only what the code does. "64 mutants, each red": not verified (author's driver not re-run).

**P3 notes (no action required to merge):**
1. P3 test/contracts/athlete_state_registry_test.dart `ruleFileImportsOutsideAllowlist`: a conditional import (`if (dart.library...) 'goal_forecast.dart'`), a raw-string path and two directives on one line are missed; a `part` directive too (harmless while the rule files are libraries). Verify: the scratch probe above. Fix: also scan `['"]...file['"]` inside any line that starts with `import`/`export`.
2. P3 step 6 `return _none` in `goalForecast` is now unreachable code with no test; the grid is its only guard (intended, documented).
3. P3 `forecastWeightKg` with a 0 weigh-in last and a good older one in window returns the older one, while `weightTrend` also skips it: consistent.
4. P3 mutant counts (64) unverified by this seat.

## Tuning entry
- **2026-12-19** - blast-radius account - 4 findings; 0 false_alarm; tuning: none (a weigh-in list guard should mirror the profile guard on the same function).
- **2026-12-19** - delta round: tuning: none (a guard added to one function of a pair should be checked on its sibling in the same commit; here both were).
