---
reviewed_at: 2026-12-23T20:30:00+05:30
staged_against: 456470ee9fffa6ba1e765cd40e3eed179d5a86a0
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, blast_radius_mismatch, guard_without_its_mirror, function_exception_swallow, secrets_in_tree, unawaited_no_error_sink]
findings_count: 11
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal, CI run 51357331374 was green on the reviewed commit
---

# Code Review — 456470ee9 (AS4b-1 landing 2, PR 617)

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/home/widgets/water_quick_sheet.dart:392-450 (`_EditWaterTargetSheetState.build`)
- **claim:** the edit sheet is a non-scrolling `Column(mainAxisSize.min)` under `viewInsets.bottom` padding; the diff adds a sentence ("Your own target counts every day, training or rest.") and a SizedBox, so the sheet is taller. The plan's "whole sheet on a low screen" test is for the LOG WATER sheet (which got a scroll view), not this one with the keyboard open. A 320x568 phone with a ~270 px keyboard may overflow.
- **verification:** my probe (copy of the typing-test harness, 360x568/640/740, viewInsets 270) hung in teardown and was killed at the cap, so this is NOT measured. Measure it before merge, or wrap the Column in a `SingleChildScrollView`.
- **status:** fixed: red first (11 px over on 390 x 568 with a keyboard of 280), then the sheet scrolls; test `on a low phone with the keyboard up the sheet scrolls` in water_target_typing_test.dart

## Finding 2 — P3 — doc_false_statement
- **file:line:** docs/architecture/functionality-flow.md:228 (NUT-15, a line the diff rewrote)
- **claim:** names `HealthWriteService.logWater` as the writer; lib/features/nutrition/CLAUDE.md `water_logs` row says it is deleted, the writer is `setWaterMl`.
- **status:** fixed (`setWaterMl`)

## Finding 3 — P3 — doc_false_statement
- **file:line:** docs/architecture/athlete-state.md:25
- **claim:** lists `waterTodayProvider` as the reader for Home, the Nutrition ring and the Profile dot. Home and the ring read `waterTargetProvider`, the dot `waterGoalMetProvider`, the rest-day sheet `waterNumbersProvider`. Only the hydration card's day line and `waterTargetProvider` read `waterTodayProvider`.
- **status:** fixed (each reader with the provider it reads)

## Finding 4 — P3 — behaviour
- **file:line:** lib/features/nutrition/widgets/hydration_card.dart:108-117
- **claim:** at the target all glasses are drawn full, below it `waterMl ~/ 375`. With target 3200 (9 glasses) and 3300 ml logged, tapping one full glass removes 375 ml, leaving 2925 ml = 7 glasses: two glasses vanish for one tap. The plan states the drink-fills-two case but not this one. Not a data error.
- **status:** accepted, now said in the plan: a tap is 375 ml in both directions, so the way back shows the same step the drink made; the litres beside the grid are exact

## Second seat (what the first left undone; same commit), 0 P0, 0 P1, 1 P2, 6 P3
Its layout numbers are from the test font, far wider than the app's: comparisons with the base, not device sizes.
- **S1 - P2 - the EDIT TARGET sheet:** measured, new against base: 8 px over at 320 x 568 with a keyboard of 260, 48 with 300, 73 and 113 at text scale 1.3. **status:** fixed (finding 1).
- **S2 - P3 - one tap takes two glasses at the target; above it none:** **status:** accepted (finding 4); above the target the grid was full before this change too, and the litres move.
- **S3 - P3 - glass numbers from 10 wrap at text scale 2.0:** **status:** fixed: one line, shrunk to the glass; test `a two-digit number stays on one line in a narrow glass at a large text size`, red first (36 against 18).
- **S4 - P3 - a glass is under 44 wide at every phone width:** **status:** accepted: not new, eight in a row cannot be 44 wide on a phone; the buttons under the grid and the sheet add the same amounts.
- **S5 - P3 - History over ten years takes about twice as long to build when every day has a plan row (150 against 72 ms here):** **status:** accepted: it is the price of judging each day by its own target; the build runs while the History or the log is open.
- **S6 - P3 - four citations in the SoT registry named the wrong lines, before this change too; one new range stopped early:** **status:** fixed.
- **S7 - P3 - the diagnose doc c1f7a3 left out the word active as a subscription's status; a writer line pointed at a comment:** **status:** fixed.

## Founder triage notes

## Tuning entry
- **2026-12-23** - blast-radius account - 4 findings, and 7 of a second seat that did only what the first left undone; 0 false_alarm; tuning: none (all 8 own mutants were caught by an existing test; the one probe I could not finish is named above).

## Seat notes
W1 DONE, no defect. Rule table matches the founder's 75 kg table for both genders and all three job words. 40 to 150 kg checked through the service test (45/57/60/62.4/66.3/70/89/90/90.4/130, monotone 40 to 140 in 0.1 steps); half-up at 70 kg woman = 2500 (float exact, 2450.0/100 = 24.5); the only 1-decimal weights that hit an exact half are 10/30/50/70/90, all exact in double. No profile: 2500 (numbers()). Weight 0: minimum. Int weight: `num.toDouble()` fine. String weight: `as num?` throws TypeError, as before the diff (old line did the same cast). NaN: `round()` throws UnsupportedError as before; infinity now gives the 90 kg number (before it threw). Nothing new throws. Unknown gender word = women's numbers (documented); unknown job word = 0.
W2 DONE by reading plus tests. `planTrainsOn` calls the strip's own `stripDayOf`, so strip and water agree by construction for planned, completed, missed, rest, moved, dropped, skipped, no plan, ended plan, early completion (all through `getScheduleForDate`). `water_target_refresh_behavioral_test.dart` (15 tests) passes and covers the states; M3 (none counted as rest) was caught there. Number moves: a workout write, plan change, restore tick, midnight; each by a rebuild. Unplanned workout on a rest day: +500 (stated). Midnight depends on the rollover invalidating `calendarWeekProvider` (day_rollover_service.dart:388), which skips with no session (by design).
W3 DONE by reading, no stale case found. `waterNumbersProvider` watches token, weight/gender/job (select) and the restore tick; `waterTodayProvider` watches numbers and `calendarWeekProvider` (new list every rebuild, no `==` on `CalendarDayData`, so every invalidate notifies); coach plan writers go through `workout_surface_invalidation.dart` / `tool_dispatcher.dart` which name `calendarWeekProvider`. No rebuild loop (providers read only). `planDaysReader` reports once per build. History over 3,653 days: one Hive read per day per build; the plan's 33-53 ms was not re-measured by me.
W4 DONE by reading + tests. Old stored 2500-4000 values stay valid (range now 2000-5000). Gender change keeps an own value (one range). SAVE untouched stores nothing; typed or stepped value is stored (`_touched`); mutant M6 (old compare-to-current rule) was caught by water_target_typing_test. 5000 stored reads back (M5 caught by water_target_behavioral_test). Own 2000 for a man: not saveable (min 2500) but stored one stays, the sheet shows it out of range. Training day number opens the sheet (today's number incl. +500); untouched SAVE does not store it.
W5 DONE. Only readers of `judgeDays`+`hitOf(water)`: the History screen (hit rates, trend, day sheet) and `weekOnTarget` (calories/protein only, passes no water target, never reads water). Server `on_target.ts judgeDays` has no water. Coach snapshot/tools state no water target. A day without water is `null` (skipped), runs use the water break rule as before. Weekly bar mean over `countsFor` days; M7 (all days) was caught by nutrition_history_screen_test only. A past day whose plan row is gone reads null = rest-day number (stated limit).
W6 PARTLY DONE by reading; no rendering measured. Glasses: slots = ceil(target/375) = 6..14 (2000 to 5000 ml; 2000 -> 6, 2500 -> 7, 3000 -> 8, 3500 -> 10, 4900 -> 14, 5000 -> 14), rows of eight at the old cell width, all full at the target (Finding 4). The Edit sheet keyboard case is Finding 1 (probe hung). Words match what the app does (training line only when the strip says training/rest; heat line always; own-target line in the edit sheet).
W7 DONE. Existing tests passed here: water_target_service_test (6), water_target_refresh_behavioral_test (15), run in seat copy. No vacuous test found in those; the weekly-mean mutant is caught by one file only. Mutants (edit -> result; each in the seat copy, restored after):
 M1 water_target_service.dart `trainingDayMl = 500` -> 400: water_target_service_test 2 red.
 M2 `_isMan`: `gender ?? 'male'` -> `?? 'female'`: water_target_service_test 1 red.
 M3 water_day.dart `status == rest ? false : null` -> `? false : false`: water_target_refresh_behavioral_test 1 red (water_day_and_glasses_test stays green).
 M4 hydration_card.dart `waterMl >= waterTarget` -> `>`: water_day_and_glasses_test 1 red.
 M5 `own <= ceilingMl` -> `own < ceilingMl`: water_target_behavioral_test 2 red; water_target_service_test, refresh and typing tests stay green.
 M6 `_touched ? (...) : null` -> old `_typedMl() == widget.currentMl ? null : (...)`: water_target_typing_test 1 red.
 M7 history_trend_chart.dart `if (countsFor(j, metric, todayKey)) j,` -> `j,`: nutrition_history_screen_test 1 red; v2 and writer_to_reader stay green.
 M8 nutrition_provider.dart removed the `ref.watch(calendarWeekProvider)` line in waterTodayProvider (sed replaced the next line, applied count 1): water_target_refresh_behavioral_test 2 red.
 8 of 8 caught. None of the run files uses the clock or a zone beyond TZ=Asia/Kolkata; the Hive widget tests are the slow ones (water_target_typing 5 s).
W8 DONE for the files named. Open each cited SoT line: water_target_service.dart 51-89 (starts at the doc comment of `numbers`), nutrition_provider.dart 1862-1882 / 1884-1921 / 1923-1926, onboarding_provider.dart 511-518 all start and end on the named code. I did not open the ~25 unrelated shifted ranges of the +1/-1 sweep beyond the ones for files this diff edits. characterisation fixture: 496 water values changed, 0 other lines (checked by script, matches the plan). OI-397 text (a device east of India reads the day before) is right. False statements found: Findings 2 and 3. Not opened line by line: the diagnose doc c1f7a3, plan-review record body, OI-706 text (only skimmed), supabase/migrations (none in the diff).

### Not done
- Edit-sheet keyboard-open rendering (probe hung and was killed; Finding 1 is unmeasured).
- W6 at 320 to 430 wide and text scale 1.0 to 2.0 for the hydration card and LOG WATER sheet: not rendered; read only.
- A second 3,650-day timing of History (took the plan's figure).
- The other ~25 line-range cites of the sweep; the diagnose doc and plan-review record line by line.
- No full-suite run; only the files named were run.
