---
reviewed_at: 2026-12-27T11:40:59+05:30
staged_against: e9a112118e533cdad72ae53cf5501049dc270792
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, blast_radius_mismatch, function_exception_swallow, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, moved_reads, inserted_lines, test_observability]
findings_count: 6
verdict: accepted
verdict_note: accepted by the author under the founder's delegation of 2026-12-16; every finding answered
---

# Code Review — AS8a water on a day of many steps (6d917f1fd..e9a112118)

## Finding 1 — P2 — guard_without_its_mirror (words false at the ceiling)
- **file:line:** lib/features/nutrition/widgets/water_day_line.dart:21 and :29-33; lib/features/nutrition/services/water_day.dart:28-35
- **claim:** `rest` ("Rest day: 500 ml less than a training day.") is printed for every rest day, but `waterOn` clips at 5000, so on a rest day with many steps the gap to a training day is less than 500. Probe with the real functions: 85 kg man, `very_active_job` (rest 4200), 25,000 steps (+500): rest day 4700, training day 5000, gap 300 (a 90 kg man: rest day 4900, gap 100). Heavy men on a physical job reach it; so does the plan's own example ("only a heavy man with a physical job"). The `training` sentence and the steps sentence were made honest at the ceiling in review 1 (stepsMl); the rest sentence was not.
- **verification:** `test/probe_ceiling_test.dart` (written, run, deleted): `PROBE rest=4200 steps=500 restDay=4700 trainDay=5000 diff=300`. No test pins the rest sentence together with a ceiling.
- **suggested-fix:** one pure function that returns the true gap (`waterOn(training true) - waterOn(false)` with the same steps) and feed both sentences from it, or leave the number out of the rest sentence when the gap is under 500; add a widget case for a rest day at the ceiling.
- **status:** fixed: the rest sentence says what a training day really has more; a widget case at the ceiling, red when the number is fixed again.

## Finding 2 — P3 — test_observability (three breaks no test finds)
- **file:line:** lib/features/nutrition/providers/nutrition_history_provider.dart:211; lib/features/nutrition/widgets/water_day_line.dart:34; lib/features/nutrition/providers/nutrition_provider.dart:1890
- **claim:** Tried on a copy, each put back, tree clean after: (1) `stepsByDay()` moved from above the closure into it (a scan of the whole health box for every judged day): `water_target_refresh_behavioral_test.dart` 17/17 green. The record says so ("no test"), and it is harm (e). (2) `ref.watch(todayStepsProvider)` -> `ref.read(...)` in `WaterDayLine` (the count in the line freezes inside a band, 12,400 stays while the user walks to 14,900): a copy of `water_day_and_glasses_test.dart` 7/7 green, because the test overrides a fixed count. (3) the signed-out `stepsFrom: stepsFromFor(null)` -> `0` in `waterNumbersProvider`: refresh test 17/17 green; then `waterStepsProvider` answers 300 ml for nobody (no reader today, because `waterTodayProvider` and the history return early when signed out; a latent trap).
- **verification:** breaks run as described; unbroken copies green (service 8/8, refresh 17/17, typing 13/13).
- **suggested-fix:** (1) count `stepsByDay` calls in the existing history build counter; (2) a widget test that moves the count inside a band and expects the new number; (3) a one-line test of `waterStepsProvider` with the token `<anon>`.
- **status:** fixed: the past days have no part for their steps any more, so the scan is gone; tests for the count between two borders and for nobody signed in, each red with its break.

## Finding 3 — P3 — writer_reader_drift (edit sheet strips the steps, keeps the training day)
- **file:line:** lib/features/home/widgets/water_quick_sheet.dart:69-71
- **claim:** The new comment says the sheet opens "without what today's steps add: it will count on every day". The same is true of the 500 ml of a training day, which stays in `currentMl`. A user on a training day who taps + once stores rest + 500 + 100 as their own target for every day (rest days too). Not new (before the change the whole target was in it), and an untouched SAVE stores nothing, but the rationale written now contradicts the half that is left in.
- **verification:** read `_EditWaterTargetSheet` save path (`_touched ? newMl : null`, line ~533) and the test at `water_target_typing_test.dart:127` (no training-day case).
- **suggested-fix:** open from `numbers.restMl` (own target none) or say in the comment and the registry that the training day stays in on purpose; add a training-day case to the typing test.
- **status:** comment corrected, behaviour kept: the sheet opened on the number of the day before this change too, and it says that an own target counts on every day, training or rest. New: it says that today's steps are not in it.

## Finding 4 — P3 — writer_reader_drift (register cites and fields)
- **file:line:** docs/sot_registry.yaml:1873-1878 (`water_day_line.dart`, `fields_read: [waterTodayProvider training]`, method text "Training day: 500 ml more…"); :1900-1908 (`water_quick_sheet.dart` fields_read lacks `waterTodayProvider` and `waterStepsMl`); :1828-1833 (writer `method:` lists numbers + computeFromProfile + setUserOverride, not `waterStepsMl` / `stepsFromFor`, lines 14 and 89)
- **claim:** The line ranges of every changed file were mapped through the hunks and are right (water_target_service 78-120, nutrition_provider 1880-1904 / 1906-1959 / 1961-1964, quick sheet 58-96 / 94-99, water_day 10-24; the 14 shifted ranges checked at the cited text). The fields are stale: the line now reads `waterTodayProvider` `stepsMl` and `todayStepsProvider`, the sheet reads `stepsMl`.
- **verification:** `sed -n` of each cited range; `git diff -U0` hunks of the seven changed lib files.
- **suggested-fix:** update the three `fields_read` / `method` texts.
- **status:** fixed: the three entries.

## Finding 5 — P3 — blast_radius_mismatch / (d) a past day's verdict
- **file:line:** lib/features/nutrition/providers/nutrition_history_provider.dart:211-220; lib/core/services/steps_reread (raisePastSteps)
- **claim:** A past day is judged by the stored count and TODAY's job border (`water.stepsFrom`). The count of up to 14 past days is raised later by `StepsReread` (once an IST day), and that write invalidates nothing the history watches: the screen keeps the old verdict until the next rebuild, then a day shown as met (3.3 L drunk vs 3.2) can flip to missed (steps raised over a border). A change of job word moves old verdicts too (as the weight already does). The plan (§3.4) states the first and the record accepts it; it is a visible flip for a user, hence listed.
- **verification:** reading `HealthReadService.stepsByDay` (healthBox keys `step_<day>`), the history provider's watches (no health-box signal), and the plan text.
- **suggested-fix:** none needed if accepted; else judge a day only after `stepsCheckedOn()` covers it, and say so in the sheet.
- **status:** fixed: a past day has no part for its steps any more, so a day that was met stays met.

## Finding 6 — P3 — (f) words in the plan and record
- **file:line:** docs/plans/training-and-nutrition-rules.md (the "Done" paragraph and §4 last bullet); docs/plan-reviews/training-and-nutrition-rules.md round 1 row 4
- **claim:** "39 tests of three files": the three files the plan names (service 8, refresh 17, typing 13) are 38 tests run here; the number is not reproducible from the text. §4 cites OI-776 as a thing that is true ("on each return to the app"); in this tree OI-776 is not in `docs/audit/open_issues.md` and the record says it is on PR 699, which lands first, so the sentence is false until then (order dependency, not checkable offline).
- **verification:** ran the three files; `grep -n "OI-776" docs/audit/open_issues.md` (none); `git branch -a` (only main).
- **suggested-fix:** fix the count or name the files; merge PR 699 first or cut the OI-776 cite.
- **status:** fixed: the count names its files. OI-776 lands first (PR 699).

## Seat notes
- K1: result: same number on Home (home_screen.dart:718), Nutrition card/ring (hydration_card.dart:58, nutrition_screen.dart:344), Profile dot (waterGoalMetProvider), line, edit sheet (target minus stepsMl), history today (waterStepsProvider = the card's number). Differences, all stated by the plan: the rest-day sheet (rest_day_sheet.dart:8) says a rest day's number without steps (3.0 L while the card says 3.3 on a rest day of many steps), the history judges past days by stored steps. No server message or coach text states a water target (grep over supabase/functions and lib/features/ai_coach: only "leave out water targets" in summary_carry.ts:85). No calendar dot for water exists besides the Profile dot. One false sentence: finding 1.
- K2: result: borders right at from-1 / from / from+4999 / from+5000 for all four words (service test 8/8 green, read the code too); ceiling `min(5000, rest+training+more)` correct, cap applies after the steps; own target returned first, steps 0; no weight -> 70 kg default; unknown/null job -> desk border; negative steps -> 0. Junk: an `Infinity` row in the health box would throw in `steps[day]?.toInt()` (history) as it already does in `todayStepLogOf`; no writer can store one. No finding.
- K3: result: `waterStepsProvider` is an int Provider over `todayStepsProvider.select`, so the card, Home, dot and history hear a border only; `WaterDayLine` itself watches every step (one Text, intended: it prints the count). Midnight: `todayStepsProvider` is invalidated by day_rollover_service.dart:418 and `calendarWeekProvider` rebuilds today's plan day; sign-out: token `<anon>` guards in numbers, today, history; another account: token watched by numbers and steps. Latent trap: finding 2 (3).
- K4: result: sheet opens at `waterTargetProvider - waterTodayProvider.stepsMl`; with an own target stepsMl is 0 and target is the own number; at the ceiling the difference is the real add, so the number is rest+training. An untouched SAVE stores nothing. Today's steps never reach a stored target; the training day's 500 ml can (finding 3, existing behaviour). No separate undo exists besides RESET (`reset: true`), unchanged.
- K5: result: a past day is judged by `stepsByDay()[day]` (missing -> 0, no bonus) with today's `stepsFrom`; restore ticks rebuild through `waterNumbersProvider`; `StepsReread` raises do not signal the history (finding 5). Today's number is the card's.
- K6: result: sentences match the plan ("12,400 steps today: 300 ml more."), grouped() fixed for over a million; `stepsMl` is what is really added at the ceiling; the rest sentence is false at the ceiling (finding 1); one Text with a newline reads as one sentence on a screen reader and wraps under large text (no maxLines, the test pins 1.3 scale on the sheet title only).
- K7: result: keys `step_<IST day>` / `step_log` read identically by `stepsByDay` and `todayStepsOf` (both truncate with toInt); box healthBox, owner-scoped; `water_target_override_ml` untouched; cites of all changed lib files checked, fields stale (finding 4); `profile_target_recompute.dart:167` and onboarding keep storing the rest-day number only (cloud mirror, nothing reads it).
- K8: result: row 1 true (test covers 40..120 kg men, 3 jobs, 2 training, 0/300/500; women not covered, same rounding); row 2 true (stepsMl is ml minus the stepless target); row 3 true (history today = waterStepsProvider; past follows stored count); row 4 not checkable offline, OI-776 absent here (finding 6); row 5 true for the build counter, and "stepsByDay once a build: no test" is confirmed by finding 2 (1); row 6: `grouped` over a million tested, EDIT TARGET without bonus tested; "typed steps do not exist" nothing to check.
- K9: result: three breaks survive (finding 2): stepsByDay per day in the closure; `read` for `watch` in WaterDayLine; signed-out `stepsFrom: 0`. Unbroken runs: service 8/8, refresh 17/17, typing 13/13; copy of the water widget test 7/7 with break 2.

## Not done
- Not run: `test/features/profile/captains_log_test.dart` (read the added case only), and the full water widget test file itself (a copy of it was run under a probe name for break 2; deleted).
- Not checked: the live app, a device, screen reader behaviour (read from code), the plan-generator sweeps, `deno`, anything with the network; OI-776 / PR 699 content.
- 10 of 20 test runs used (3 baselines + typing + 3 breaks + 1 failed-to-compile probe + 1 probe + 1 widget-copy baseline line counted once).

## Triage

Six findings, none of them a P0 or P1. After this review and the second plan review only their answers changed; seven breaks of the answers, each red (57 tests of five files green without one).

## Tuning entry
- **2026-12-27** - blast-radius account - 6 findings; 0 false_alarm; tuning: add to the code-review skill that a sentence which states a difference between two day types (training/rest) must be checked at every clip (ceiling) of the number it compares, and that "once a build" claims need a call counter, not a comment.
