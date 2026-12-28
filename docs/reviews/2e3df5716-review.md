---
reviewed_at: 2026-12-28T14:13:07+05:30
staged_against: 2e3df571600ba7bb78e95d568ec1f0a9954a3001
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, unawaited_no_error_sink, missing_input]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); third look converged at 2726c0e48
---

# Code Review — reports-order (1a438fb38..2e3df5716)

No P0 and no P1. The route move, the log's "covered is not read" guard, and the row's refresh all do what the plan says. Five findings, none blocks the merge on its own; the first is the one to fix before it.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** lib/features/profile/screens/profile/profile_content.dart:310-322 (the `onViewReport` and `onUpgradeTap` closures handed to `WeeklyReportCard`)
- **claim:** The free first report and the paywall are wired here, and the code moved in this diff, but no test fails when the wiring is broken. The new row test hands the card its own callbacks, so it cannot see this file. Harm (d): a lost `markViewed()` gives every free user the full report with no limit.
- **verification:** Two breaks on my own copy, put back after the run. (1) Delete the `if (!firstReportViewed) { ...markViewed(); }` block. (2) Change `onFree: () => showPaywallSheet(...)` to `onFree: () => context.go('/profile/reports')`. Both applied together; I ran `profile_screen_layout_test`, `reports_section_consolidated_test`, `captains_log_profile_row_test`, `weekly_report_card_large_text_test`, `purchase_surfaces_mode_none_test`, `gate_coverage_test`, `purchase_literal_inventory_test`: 78 tests, all passed. `grep -rn "first_report_viewed\|markViewed" test` finds only `safety/config_to_user_migration_test.dart`. `test/contracts/weekly_report_video_and_refresh_issue78_test.dart:226` pins the gate of the Reports SCREEN, not these closures.
- **suggested-fix:** A widget test on the real Profile screen (the rig of `captains_log_profile_row_test.dart`): open the row; tap VIEW FULL REPORT as a free user with no first report, expect `first_report_viewed` true and `/profile/reports`; open again, expect the paywall and no navigation. Break both again and see them red.
- **status:** fixed: `test/profile/weekly_report_row_on_profile_test.dart`, the real screen; both breaks are red now

## Finding 2 — P3 — guard_without_its_mirror
- **file:line:** lib/features/profile/screens/progress_review_screen.dart:131
- **claim:** `onOpenLog` changed from `context.push` to `context.go` and no test notices. With `push` the stack becomes [profile, log, review, log] and back from that log leads to the review instead of Profile. The plan does not name this change.
- **verification:** Break on my copy: `context.go('/profile/captains-log')` to `context.push('/profile/captains-log')`. `progress_review_screen_test` and `captains_log_profile_row_test`: 37 passed. Same result for the log's own row (`captains_log_screen.dart:121`, `go` to `push`): green (`progress_review_screen_test`, `captains_log_profile_row_test`, `captains_log_screen_test` ran with that and a second break; only the second break's test went red).
- **suggested-fix:** In `progress_review_screen_test`, tap the log button, expect the log, press its back arrow, expect Profile; add the same for the log's row.
- **status:** fixed: the plan names it, `progress_review_screen_test` presses the link and goes back; the break is red. The log's own row: `push` and `go` lead to the same stack there, nothing to pin

## Finding 3 — P3 — writer_reader_drift
- **file:line:** lib/features/profile/providers/weekly_report_data_provider.dart:34-42
- **claim:** `perLoggedDay` indexes `calories[i]` and `protein[i]` by the length of `series`: a longer `series` throws RangeError while the open row builds; a NaN in either list counts as a food day (`NaN <= 0` is false) and the tile prints "NaN"; a negative calories value with positive protein is counted and summed. Today the provider always builds seven equal, finite lists, so this is latent. The public method has a pure test only for equal lengths and finite values.
- **verification:** Read the loop; `grep -rn perLoggedDay lib test` shows two callers (the card) and the one test. Not run.
- **suggested-fix:** Loop to `min` of the three lengths, count a day only when `calories[i] > 0 || protein[i] > 0` (a NaN then falls out), skip non-finite values; add the cases to the pure test.
- **status:** fixed: the method is gone, the averages are the app's own (`weekOnTarget`)

## Finding 4 — P3 — blast_radius_mismatch
- **file:line:** lib/features/profile/widgets/weekly_report_card.dart:163,177 (the big number of CALORIES and PROTEIN)
- **claim:** Today counts in the mean "with what is logged so far". After a breakfast of 300 kcal the tile reads, for a user who ate 2000 on each of six days, 1757 KCAL PER DAY; it climbs through the day. A user can read it as "my week is falling". The plan states this on purpose (founder's "yes" covered the mean, not the partial day), so I file it as a question for the founder, not a defect. Harm (c).
- **verification:** Arithmetic on `perLoggedDay`; the row test `opened again it shows what was logged in between` pins 1975 for 2100 and 1850 (today's 1850 included).
- **suggested-fix:** Either keep and say so in the diagnose-doc, or leave today out of the mean while at least one earlier day has food.
- **status:** fixed: today is not in the average, as in the History screen and the weekly AI report; the tiles say so

## Finding 5 — P3 — writer_reader_drift
- **file:line:** lib/core/services/.claude/rules/streak-rank-phase.md:41; docs/architecture/services-detail.md:44; test/contracts/day_rollover_provider_invalidation_writer_to_reader_test.dart:76; lib/core/services/day_rollover_service.dart:494; docs/sot_registry.yaml (weekly_report_data `class_constraints`, "invalidate manually after mutation")
- **claim:** OI-267 is closed in this diff, but five places still say its write-time leg is open ("`weeklyReportDataProvider` write-time leg open on OI-267", "remains open on OI-267", "the still-open write-time invalidation gap", "filed as OI-267"). The test comment sends a reader to `docs/audit/open_issues.md`, where the entry no longer is. The registry's `class_constraints` still tells a reader to invalidate by hand.
- **verification:** `grep -rn "OI-267" . | grep -v closed_issues` and `sed -n` at each line.
- **suggested-fix:** One sentence each: closed 2026-12-28 by the row asking anew (`ed1410`); point the test comment at `closed_issues.md`.
- **status:** fixed: all five places

## Seat notes
E1 No hunk under lib/ does more than the plan says. Names kept: routes `progressReview`, `progressReviewList`, `captainsLog`; `WeeklyReportCard` and its five parameters; `onViewReport`/`onUpgradeTap` closures verbatim (only moved); `markViewed` stays at one call site. `needsPaywall ? onUpgradeTap : onViewReport` equals the old `isPro || !hasFirstReport` branch. Two changes the plan does not list: `onOpenLog` push to go (finding 2) and the PRO chip shown only when the row is ready (before: also with `usageWeeks < 1`; no user can have a first report viewed at week 0 in practice).
E2 Nothing outside the app links to the old address. `grep "profile/progress-review"` over lib, supabase/functions, web, test: only the new `/profile/captains-log/progress-review` forms, plus old plans, reviews and diagnoses (history). The coach's text says "Profile, Reports, Captain's Log" (`_shared/captains_log_prompt.ts:31,95`): still true, the log is the first row of REPORTS. No coach text, push payload (`weekly-recap-ready` sends `/profile/reports`, which still exists) or Home copy names the review's old place.
E3 Probe test of my own (put away): the log under a review from Home, log data null, then arriving while covered, then `go('/profile/captains-log')`, then log to review to log again. Result: `opened` is called 0 times while covered, once after uncovering, and stays at once after the round trip. The plan's test covers the first leg only; the late-data leg and the round trip hold too. Break `_told` never stored: green (`captains_log_screen_test`, 16 passed): the repeats call `opened` with nothing new, which stores nothing, so it is harmless.
E4 `isEmpty` unchanged. The only reader of the series is `_SparkGrid` (two calls); the contract tests read the lists, not the new method. Other lengths, NaN and negatives: finding 3. A day with calories logged and protein 0 counts for the protein mean as 0 (the test pins it).
E5 The provider still watches `authUserIdTokenProvider` and returns the empty series in the `<anon>` window; the card's post-frame `invalidate` is guarded by `mounted`. Sign-out leaves the shell, so `_open` does not survive into another account. The day rollover already invalidates the provider (`day_rollover_service.dart:495`) and the open row watches it. A closed row watches nothing: the row test's last assertion (3 reads, not 4) holds it. Not run on a device. `_content` is drawn whenever `_open`, also if `usageWeeks` fell to 0 meanwhile (no arrow, not closable): latent, `usageWeeks` is derived from the signed-in user.
E6 Eleven breaks of mine, each put back (`git status` clean). Red: TickerMode guard dropped in `didChangeDependencies` (1 test); `_toggle` no longer invalidates (1); free first report lost in the button (1); `&&` to `||` in `perLoggedDay` (3); review back to `/profile` (2); Home's notice sent to the log (1); the list's back to `/profile` (1). Green: both closures of finding 1; `onOpenLog` push (finding 2); the log row's `go` to `push`; `_told` never stored (harmless, E3).
E7 `functionality-flow.md` PROF-07 and PROF-28, the three rules files and the registry line ranges are true to the code: `app_router.dart` cites 766-884 and 918-929 match the +2 shift (hunks -566,15 and +571,17); `weekly_report_card.dart` 98-134 is `_content`; the provider shifts are +12. Stale: finding 5. `docs/plans/reports-order.md` says "Twenty-one breaks on a copy, each red": I could not check that. The OI-267 entry in `closed_issues.md` is complete and `open_issues.md` holds none CLOSED. The diagnose-doc's writer line 91 for `logMeal` is the doc comment's line (the method is at 98), the same as the registry's range start.

Not done: no full suite and no device (the row, the tabs and the Home notice were not seen live); did not run `weekly_report_video_and_refresh_issue78_test` or the tests of the coach (no change there); did not check the 21 breaks of the plan; a modal sheet over Profile does not switch `TickerMode`, so a log made inside a sheet over Profile with the row open would not refresh the tiles (I found no such sheet on Profile; `edit_profile_screen` is a full route); `go_router` 17.2.3 `route.dart:1697` wraps each branch in `TickerMode(enabled: isActive)`, so the tab leg holds. 2 of the 14 test runs unused.

## Founder triage notes
<filled in by founder during triage>

## Tuning entry
- **2026-12-28** - blast-radius account - 5 findings; 0 false_alarm; tuning: none; a moved callback pair (markViewed, paywall) that the new widget test feeds its own stubs needs its own test on the real screen.

## Second look (e728148695586339ef9f664e0d854aadb6f88c71)

Verdict: needs-changes, but only small things: no P0, no P1, one P2 that is a false sentence in the plan (and a real lag behind it), two P3. The listener is sound: it is cancelled on every rebuild and on sign-out, and a closed box ends the stream by itself.

### S1 — P2 — the food numbers do not follow "every log, whoever writes it" (writer_reader_drift)
- **file:line:** lib/features/profile/widgets/weekly_report_card.dart:86 (`ref.watch(weekOnTargetProvider)`), lib/features/nutrition/providers/nutrition_history_provider.dart:~134-141 (`weekOnTargetProvider` watches the token, `restoreCompletedTickProvider`, `dailyNutritionProvider`, `macroTargetsProvider`, never the box); docs/plans/reports-order.md section 1 table ("follow every log, whoever writes it (screen, sheet, coach, sync, restore)")
- **claim:** The curve follows the box, the number follows other providers. Any writer that puts a nutrition row into `nutritionBox` and does not invalidate `dailyNutritionProvider` or bump the restore tick moves the curve and leaves the number. The exact ways: the rows `_restoreNutritionLogs` / `_restoreNutritionLogsLegacy` put one by one (`lib/core/services/sync/sync_nutrition.dart:900, 910`; the tick comes only at the end of a restore and, for the launch restore, only under `launchRestoreTellsScreensEnabled && streakReckonUserGateEnabled`, `sync_service.dart:2255-2262`), and `_pullNutritionLogs` (`sync_service.dart:3579`, behind `restore_nutrition_launch_pull`, off by default). Every UI, coach-tool and write-service path I read invalidates the daily provider, so those are fine. A log for another day than the selected one is fine too, as long as it goes through them. The plan's sentence is therefore false for the two numbers, and the diagnose-doc repeats it.
- **verification:** Probe of my own (real Hive, put away): both providers listened to; `nutritionBox.put('nlog_<yesterday>-1', {date, total_calories: 1500, total_protein: 90, meal_type: lunch})`, one `pumpEventQueue`. Result: curve `[0,0,0,0,0,1500,0]`, `avgCalories` null, `completeDays` 0. A complete day is 300 kcal (no target) or a quarter of the target, `nutrition_history.dart:~250-262`.
- **suggested-fix:** Either make `weekOnTargetProvider` also depend on the box (the same three-box listener, one shared helper), or change the plan's and the diagnose-doc's sentence to say that the numbers follow the nutrition providers (screen, coach, restore tick) and the curves follow the box. A behavioural test that writes a raw row and reads both.
- **status:** fixed (answers below)

### S2 — P3 — unawaited_no_error_sink (a claim the test does not prove)
- **file:line:** lib/features/profile/providers/weekly_report_data_provider.dart:56-57 ("A restore of a thousand rows is one build, not a thousand"); docs/plans/reports-order.md section 2; test/contracts/weekly_report_data_behavioral_test.dart (the `putAll` step, `builds < 3`)
- **claim:** False for the way a restore writes: one awaited `put` per row. `invalidateSelf` rebuilds between two awaits, and each build scans the three boxes. With the row open (the provider has a listener) the cost is one full read of the three boxes per row. The test uses `putAll`, which emits all events in one stretch, so it is green for the wrong reason.
- **verification:** Probe (put away): a listened provider counting builds, 40 awaited `nutritionBox.put`: 39 builds. The same with nobody listening: 0 builds for 10 puts, one when read afterwards (so a closed row costs nothing). `closeAll()` with a live listener took 8 ms; after `openForUser` the same user's next write reached the series (the token flips to `<anon>` and back, so the listeners are made again).
- **suggested-fix:** Coalesce: let the listener mark a flag and invalidate once per frame or per 200 ms (a `Timer` cancelled in `onDispose`), or at least drive the test with awaited puts and a bound that fails on N builds, and strike the sentence.
- **status:** fixed (answers below)

### S3 — P3 — guard_without_its_mirror
- **file:line:** lib/features/profile/widgets/weekly_report_card.dart:62 (`build`) vs :86 (`_content`)
- **claim:** "The provider is watched only while the row is open" is held for the series and not for `weekOnTargetProvider`. A later change that watches it in `build` makes every opening of Profile (closed row too) read all rows of the nutrition box, the water, the training days and the target history, and again on every meal logged, and no test notices.
- **verification:** Break on my copy: `ref.watch(weekOnTargetProvider);` as the first line of `build`. `weekly_report_row_opens_test`, `weekly_report_row_on_profile_test`, `weekly_report_card_large_text_test`: 8 passed. (The row test asserts `_reads == 0` for the series only, and overrides the week provider with a constant.)
- **suggested-fix:** In the "closed at first and nothing read" test count the builds of `weekOnTargetProvider` too (a counting override), expect 0 while closed.
- **status:** fixed (answers below)

L1 All five are answered, none of the "fixed" is wrong. F1: `weekly_report_row_on_profile_test` drives the real screen; with `markViewed` removed it is red (1 test). F2: the plan names the change now (section 2 last bullet), `progress_review_screen_test` pops to Profile; `push` is red there. F3: `perLoggedDay` is gone (`grep` finds none). F4: today never counts (`countsFor` is `isComplete`, today is `inProgress`), the note's "N full days" is `completeDays` and equals the `n` of `averageOf` for both metrics. F5: the places were checked by grep; none says open any more, and the registry's `class_constraints` was reworded. Only the sentence in S2 and the table cell in S1 are new falsehoods.
L2 Listener left behind or missing: none found. Sign-out and account change flip the token, the build re-runs and `onDispose` cancels the three subscriptions; with nobody listening the first write ends the listening and builds nothing (0 builds probe); a closed box ends its stream (`closeAll` 8 ms, no waiting), and the next `openForUser` rebuilds. `box.watch()` on a closed box throws `HiveError`, but `.values` threw there before, in the same place, and the `<anon>` guard and the sign-out window tests (`signed_out_provider_rebuild_behavioral_test`) still hold; the loop is behind the guard. Rebuild loop: none, nothing in the build writes a box. A close that waits for the listener: no (broadcast controller). Number against curve: S1. Cost while open: S2. A paused watcher (Profile under another tab) invalidated by a write: a probe with a plain provider showed no exception, so the open Riverpod bug of the OI board (offstage watcher) did not show here; not proof for the real card.
L3 Seven breaks, each put back. Red: `onDispose(writes.cancel)` removed (3 tests, the unrelated wlog tests too, through a late invalidation of a disposed container); `workoutBox` dropped from the list (1); the note counts `daysLogged` for `completeDays` (2); `markViewed` removed (1); `onOpenLog` back to `push` (1); the three-box loop moved above the `<anon>` guard (3 of the sign-out window tests). Green: `ref.watch(weekOnTargetProvider)` in `build` (S3).
Not done: no device; no run of the plan's "21 breaks"; no check that the ended listening is made again in the 40 ms between a rebuild and the next write (the probe with a listener shows later writes arrive, 39 of 40 builds); the OI board's offstage-watcher assertion was probed once only, with a stand-in provider; `weekOnTarget` itself I read, I did not break it (its test `nutrition_on_target_card_test` pins four days of both averages). Tests run: 9 of 12.

### Answers to the second look
- **S1:** `weekOnTargetProvider` listens to the food log too (`rebuildAfterWrites`); the contract test writes a meal as a sync does and reads curve and average.
- **S2:** writes within a quarter of a second count as one; the test writes forty rows one after the other.
- **S3:** the closed-row test counts the averages' builds; the break is red.

## Third look (2726c0e48a2c5c1b858ad52954db5f48492e886c)

Verdict: converged. No P0, P1 or P2. Two P3, both about what no test pins. Every answer in the plan-review record's "Round 2" table that I could run is true.

### T1 — P3 — guard_without_its_mirror (the timer's cancel is not pinned)
- **file:line:** lib/shared/providers/after_box_writes.dart:21-26 (`soon?.cancel()` in `onDispose`)
- **claim:** Without the cancel, a write made within 250 ms before the provider is disposed (sign-out, account change, the screen leaving, a test container disposed) leaves a `Timer` that then calls `ref.invalidateSelf` on a disposed ref: an uncaught `StateError` out of a timer, in release a Crashlytics report. Both users (`weeklyReportDataProvider`, `weekOnTargetProvider`) are exposed. No test notices.
- **verification:** Break on my copy: delete `soon?.cancel();`. `weekly_report_data_behavioral_test` and `weekly_report_row_opens_test`: 14 passed. Probe of my own with the break applied (put away): a provider using `rebuildAfterWrites`, one `nutritionBox.put`, `container.dispose()`, wait 400 ms inside `runZonedGuarded`: the zone got "Cannot use the Ref of Provider<int> after it has been disposed".
- **suggested-fix:** In the contract test, "nobody looks" style: write, dispose the container at once, wait `kBoxWritesGatheredFor + 100 ms`, expect no error in a guarded zone.
- **status:** answered below

### T2 — P3 — writer_reader_drift (a reopened box is followed only after a restore tick)
- **file:line:** lib/features/profile/providers/weekly_report_data_provider.dart:~59 (`ref.watch(restoreCompletedTickProvider)`); lib/core/services/hive_user_session.dart:~455-465 (`_repairClosedBoxes` reopens a closed box of the current owner with `_openRoot`)
- **claim:** Both providers re-listen when the token flips or the restore tick moves. The repair path reopens a box of the SAME owner and bumps neither, so the listeners stay on the dead instance and the series is not worked out after writes until the next day rollover or tick. Reading this from the code; I did not run a repair. The window is small (a box closed under a live session is rare) and the series still works out correctly at the next rebuild.
- **verification:** Read the two files; the test "a box closed and opened again" closes a box, then moves the tick by hand, so it proves the tick, not the repair path.
- **suggested-fix:** Either say in the doc comment that only a restore is covered, or let the repair path bump the tick (it is the one place that reopens without an owner change).
- **status:** answered below

M1 S1: answered, `weekOnTargetProvider` calls `rebuildAfterWrites` on the food log; the contract test writes a row as a sync does and reads curve and average; without the line it is red (break B3). S2: writes within 250 ms count as one; forty awaited puts give 1 to 3 builds; with the gathering at zero it is red. S3: the closed-row test counts `weekOnTargetProvider` builds as `(_reads, _averages) == (0, 0)`; my old break (a watch in `build`) is red now. The six findings of Round 2: averages and builds as above; the labels are AVG CALORIES / AVG PROTEIN with units KCAL and G (read in `weekly_report_card.dart`, tested by text; the fonts at 320 px I did not see); the five tests exist and run green; the box close and reopen is covered only through the tick (T2); the old address redirects, both pages (red when the target is wrong, break B4). No answer is false; two statements I cannot check: "looked at in the app's fonts at 360 and 320 px" and "WORKOUTS broke inside a word before".
M2 No timer fires on a closed box in a harmful way: the first write starts one `Timer`, `invalidateSelf` with nobody looking works nothing out (0 builds, the contract test "nobody looks"), with a listener it rebuilds and the old closure's cancel runs; sign-out flips the token, which disposes the closure and cancels the timer (the case without the cancel is T1). `box.watch()` runs after the `<anon>` guard in both providers, and the 7 sign-out-window tests plus the whole baseline of 7 files (336 tests) passed, no pending-timer failure. `weekOnTargetProvider` on the Reports screen (`reports_screen.dart:596`) now also rebuilds 250 ms after any nutrition-box write while that screen is built, besides the daily-provider rebuild: one more cheap pass, harmless. Redirects (`app_router.dart:589-595`): `progress-review` and `progress-review/all` under `/profile` send to the same names under `/profile/captains-log/`, which no old route matches, so no loop; a signed-out user meets the top-level `_authRedirect` first (it runs before a route redirect, and again on the new address), so goes to sign-in, and a cold load goes through the splash as for any address (`coldStartRedirectFor`); the query string is dropped, nobody sends one.
M3 Five breaks (one repeated), each put back, `git status` clean: timer cancel removed (green, T1); gathering 250 ms to 0 (red, 1); `restoreCompletedTickProvider` watch dropped from the series (red, 1); redirect target fixed to the review for both pages (red, 1); `rebuildAfterWrites` removed from `weekOnTargetProvider` (red, 1); `ref.watch(weekOnTargetProvider)` in the row's `build` (red, 1). Only the first stays green.
Not done: no device; the repair path of T2 not run; the labels and the double text size not seen; the offstage-watcher assertion of the OI board not probed against the new helper; `weekOnTarget`'s own arithmetic not broken. Tests run: 8 of 8.

### Answers to the third look
- **T1:** a contract test writes, disposes at once and waits; the break is red.
- **T2:** not changed. While somebody is in the app a box is closed and reopened by a restore, which ticks, or by the repair before a new phase is written. After the second the tiles are old until the next restore or midnight, as every other provider that reads that box is; the closed box itself is the fault that is reported there (`hive_session_reopen_repaired`).
