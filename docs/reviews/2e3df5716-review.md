---
reviewed_at: 2026-12-28T14:13:07+05:30
staged_against: 2e3df571600ba7bb78e95d568ec1f0a9954a3001
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, unawaited_no_error_sink, missing_input]
findings_count: 5
verdict: pending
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
