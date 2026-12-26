---
reviewed_at: 2026-12-21T21:22:00+05:30
staged_against: e3326113a1c5dbd5544e6fc9c7e40b48e6f9fbc7
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, guard_without_its_mirror, unawaited_no_error_sink]
findings_count: 8
verdict: accepted
verdict_note: accepted by the author under the founder's delegation, after the delta pass and green CI on ce7a88134
---

# Code Review: AS2b1 Captain's Log (base 796ff6a5f, head e3326113a)

No P0, no P1. Two P2 test gaps, one P2 copy-drift risk, five P3. Flag-off behaviour (C4) is clean.

## Finding 1 - P2 - test_gap (retry path unproven)
- **file:line:** lib/features/profile/screens/captains_log_screen.dart:67-70; test/profile/captains_log_screen_test.dart:137-160
- **claim:** TRY AGAIN invalidates `nutritionHistoryProvider` and `captainsLogProvider`. The first call is the one that helps when the history provider itself threw (a plain `Provider` keeps its error until invalidated). The screen test overrides `captainsLogProvider` with a closure, and the provider test fails a kind with the `debugFailCaptainsLogKind` hook, so nothing makes `nutritionHistoryProvider` throw and then recover through the button. Dropping the `ref.invalidate(nutritionHistoryProvider)` line reddens nothing (reasoned from the test bodies, mutant NOT run). Plan D5 and T4 promise "rebuilds".
- **verification:** `grep -n "nutritionHistoryProvider" test/profile/captains_log_screen_test.dart test/contracts/captains_log_provider_behavioral_test.dart` (only reads and an exists check, never a throw).
- **suggested-fix:** one test with the real provider: override `nutritionHistoryProvider` to throw once, expect four failed entries, tap TRY AGAIN, expect the entries back.
- **status:** fixed. A screen test throws the food history, taps TRY AGAIN and sees the entries back; deleting the invalidate reddens it.

## Finding 2 - P2 - copy_vs_rule_drift
- **file:line:** lib/core/copy/captains_log_copy.dart:27-29, 31-33, 55, 64-66, 76-77 (and 71-72)
- **claim:** Each bar is written into a sentence as a literal: "6 training days spread over three weeks" (`kPatternUsableSessions` 6, `kPatternUsableSpanDays` 21), "last two weeks" (`kPatternRecentDays` 14), "two weeks of history" (the 14-day `medium` edge of `loggingConsistency`), "two or more different meals" (`kGoodLoggingDaySlots`), "three full days" (`kSlotMinDays`), "a week of days" (`kFavouriteMediumDays` 7), "three or more" (`kFavouriteMinDays`). Every sentence is true today. No test ties any of them to its constant (`grep -n "kPatternUsable\|kSlotMinDays\|kFavourite\|kGoodLoggingDaySlots" test/features/profile/captains_log_test.dart test/profile/*.dart` gives nothing). The plan and the athlete-state doc say the bars are proposals the founder confirms "with the screen's words before the flip", so a changed bar leaves the screen telling users a false number and no gate notices. This is the rule 25 class (a number the app states, a second copy of it).
- **verification:** change `kPatternUsableSessions` to 8 in a scratch copy and run the profile tests: all stay green.
- **suggested-fix:** a copy test that builds the expected number words from the constants (or a registry pin listing the seven constant-to-sentence pairs), so a bar change reddens the copy.
- **status:** fixed. A test builds every sentence from the constants (seven mutants of the bars, each red); the two-weeks bar of food logging is a literal in `loggingConsistency` and is asked of the rule itself.

## Finding 3 - P2 - test_gap (plan T3 cases missing)
- **file:line:** test/contracts/captains_log_provider_behavioral_test.dart:150-197
- **claim:** Plan T3 lists, while the provider is watched: a meal, a second workout on the same day, a coach-logged workout, a template or plan change (calls only), a restore and a day rollover. The file has four watched cases: a meal for an earlier day, workouts rewritten with the streak unchanged, a restore, disposal. A second workout on the same day, a coach-logged workout, the plan change and the day rollover are absent. The rollover is the case that moves `todayKey` (and with it the logging window, the favourites window and the training pattern); the plan says T3 holds it ("the rollover case is in T3"). Acceptance 4 and C1 rest on it.
- **verification:** `grep -n "rollover\|coach\|second" test/contracts/captains_log_provider_behavioral_test.dart` (no hit in a test body).
- **suggested-fix:** add the missing cases, with a fake clock for the rollover (`day_rollover_service` invalidation) and literal expected readings.
- **status:** fixed. Added: a second workout of one day and a coach-logged one (one refresh, streak unchanged; red without the calendar watch) and the day rollover through the real `runRolloverNow`. The rollover reaches the food data by three invalidates; the test is red only with all three gone (measured). A template or plan change alone rebuilds the log (the calendar moves) and alters no entry (they read completed sessions and food): a cost of about 19 ms, not a wrong text, so no test was added for it.

## Finding 4 - P3 - redundant_dependency (mutant survives)
- **file:line:** lib/features/profile/providers/captains_log_provider.dart:41
- **claim:** I deleted `ref.watch(restoreCompletedTickProvider)` (confirmed applied, `grep -c` 0) and ran `captains_log_provider_behavioral_test.dart`: 9 of 9 green. The restore test writes a food row, and `nutritionHistoryProvider` already watches the same tick, so the direct watch is never what rebuilds the log in that test. In production the calendar and history providers also rebuild on a restore, so the line looks redundant rather than wrong; if it is meant to cover a restore that changes workouts only, no test proves it.
- **verification:** mutant above.
- **suggested-fix:** either delete the line with a comment that the two providers carry the tick, or write the restore test with a workout row and a stub history.
- **status:** fixed. The line is removed: the food history already follows the restore tick.

## Finding 5 - P3 - stale_statement
- **file:line:** lib/features/train/services/training_pattern.dart:11; test/contracts/athlete_state_registry_test.dart:203-204 and 595-596
- **claim:** "No reader in lib/ yet: the Captain's Log screen (AS2) is the first." and "Until AS2 adds the first reader, none may occur ..." / "may mention one until AS2 adds the first reader" are now false: the reader landed in this commit and the same tests pin it. The author fixed the registry text and the test names but left these three comments. Source-grepped docs are a known trap, so the fix is a comment edit only.
- **verification:** `grep -rn "until AS2\|first reader\|is the first" lib test/contracts/athlete_state_registry_test.dart`.
- **suggested-fix:** reword to "its one reader is the Captain's Log (AS2b1)".
- **status:** fixed. The three comments name the reader.

## Finding 6 - P3 - failure_scope
- **file:line:** lib/features/profile/providers/captains_log_provider.dart:46-47, 56-59
- **claim:** Plan D5 says a failure in one fact must not empty the screen. All four entries read `history` (training days only for `history.todayKey`; logging, protein and foods for their data). One throw in `nutritionHistoryProvider` therefore fails all four, and four reports go out (one per kind). Training days could take its key from `istDateStr(DateTime.now())` and keep working. D4 chose "one day for all entries" on purpose, so this is a trade-off to confirm, not a defect.
- **verification:** read the provider; `late final history` is re-evaluated after a throw (Dart re-runs a failed late initializer), so each entry re-watches and re-throws.
- **suggested-fix:** state the trade-off in D5 or give the training entry its own key.
- **status:** accepted as is, now stated in the provider: one day for all entries, so a food history that cannot be read fails all of them. Each kind is reported once a run.

## Finding 7 - P3 - semantics_by_accident
- **file:line:** lib/features/profile/widgets/captains_log/captains_log_entry_card.dart (whole), test/profile/captains_log_screen_test.dart:176-187
- **claim:** "One semantics node a card" holds only because each child of the `ListView` is wrapped in a semantic boundary by the sliver. The card has no `Semantics(container: true)` / `MergeSemantics` of its own. AS2c plans to reuse the entries elsewhere (a Home card); outside a `ListView` the four texts and the chip become separate nodes and the test (which uses the list screen) will not say so.
- **verification:** `grep -n "Semantics" lib/features/profile/widgets/captains_log/*.dart` returns nothing.
- **suggested-fix:** wrap the card body in `MergeSemantics`.
- **status:** fixed. `MergeSemantics` on the card; the test draws the card outside a list and is red without it.

## Finding 8 - P3 - weak_margin (call_function_timeout_behavioral_test.dart)
- **file:line:** test/contracts/call_function_timeout_behavioral_test.dart:140-156
- **claim:** The widening is sound for the failure it cites (the 300 ms answer arriving after a 500 ms limit under load) and the test still proves what its name says: two requests, the re-send is not clipped by the first attempt's clock, the whole run ends at 300 + 10 + 1500 ms and never at the outer guard (the `lessThan(6000)` bound still fails a removed `.timeout`, which ends at the 8 s guard). But the margin that separates the per-attempt limit from the whole-loop mutant did not grow: correct about 1810 ms, mutant about 1500 ms, threshold 1650, so 150 ms each side, as before (650 against 500). Load only adds delay, so under the load that motivated the change the mutant can exceed 1650 and pass. Also an unrelated test edit inside a feature commit (blast radius of the commit is not changed, the history is).
- **verification:** arithmetic from lines 140-156 and `coldStartBackoffsOverrideForTest = [10, 20, 300]`.
- **suggested-fix:** answer the first request later (for example 1000 ms with a 1500 ms limit): correct about 2510 ms, mutant about 1500 ms, a 1 s gap. Or land it as its own test-only commit.
- **status:** fixed. The answer now comes after 1 s against a 2.5 s limit: 1.5 s to spare for a slow machine, and a limit around the whole loop ends 1 s early (red).

## Result lines

C1 provider: OK with notes. `late final history`/`logging` run inside `build` during the provider body, so `ref.watch` is legal and a dependency is recorded on every path that reads it; a failed entry re-evaluates on the next rebuild and recovers (test:200-221). The two early returns (anon, no owner) record only the token, the same shape as `goalReachedProvider`: a session that opens later without a token change stays null until the reader is disposed, which cannot happen while the router leaves the screen. autoDispose, account switch and sign-out are tested. No rebuild loop (nothing it watches watches it). Findings 3, 4, 6.
C2 entries against registry and D2: OK. Every cell of D2 matches `trainingDaysEntry`, `loggingDaysEntry`, `proteinMealEntry`, `favouriteFoodsEntry`; idle = at the bar and unusable, which only the 14-day recency cap can cause (`training_pattern.dart:195-198`); favourites window = `loggingConsistency` from..to, last day yesterday. The five registry rows name the provider and the tests that scan for readers.
C3 copy: every sentence is true for every input that reaches it (checked against the constants, `isGoodLoggingDay`, `slotProteinAverages` 3 full days, `kFavouriteMinDays`, windowDays 14 to 28 printed as N). Voice is Wardroom-plain, no price, PRO, upgrade or "!". Risk is drift only (Finding 2).
C4 flag off: OK. Profile card has three rows and Photos keeps `showBorder: false` (`CaptainsLogFlag.enabled` is false); the route redirects to `/profile`; `captainsLogProvider` is created only by the screen; no widget is added off. Only a stored `true` reads on; the one `debugSet` caller is the dev panel, whose route exists only under `kDebugMode`; the only generic `configBox` writer is `migrated_key.dart` with fixed keys; sign-out clears the box. A release build or a synced value cannot turn it on.
C5 screen: OK. `ListView` rows wrap, `FittedBox` on the chip, TRY AGAIN has a 48 dp floor, back arrow goes to `/profile` and a warm deep link stacks Profile beneath it. Retry untested (Finding 1); semantics by accident (Finding 7).
C6 tests: three P2/P3 gaps (Findings 1, 3, 4); call_function edit (Finding 8). Mutants: M1 deleted `ref.watch(restoreCompletedTickProvider)`, RUN, survived (9/9 green). M2 deleted `ref.invalidate(nutritionHistoryProvider)` from the retry button, NOT RUN, reasoned survivor. Others considered and judged covered by named tests: flag read `== true` (profile row test stores null/false/'true'/1), the 3-foods cut, the lowest-confidence rule, weekday joins, 12-hour text.
C7 docs: registry line ranges map correctly through the diff (app_router.dart +2 imports, +8 route: `_authRedirect` 749-867 and `postSessionRedirect` 901-912 match the file at head; `/confirm` 142-162 matches; screen.dart +2 imports: 247-268, 135-175, 359/360 consistent with base offsets; profile_content.dart ranges 107-115 and 71-226 sit above the edit at 353). Ship-dark entry, naming row, blast_radius rows, functionality-flow PROF-23, both CLAUDE.md edits: no false statement found except the stale comments of Finding 5.
C8 rule 25 / repository / setState / fonts / IST: OK except the number-in-copy drift (Finding 2). Provider reads the repositories; the dev-panel `setState` is local; text uses `AppTypography`; no clock in the pure files, IST key comes from `nutritionHistoryProvider`.

## Founder triage notes
Every finding has its status above. The delta pass (the same seat, on `ce7a88134`) found all eight closed and advised to accept; three mutants of its own were red. Its three P3 notes: the second-workout test now also asserts the training days; the plan-change note says it rebuilds; the plan says the restore watch is gone. Not done by the seat: no unmutated baseline, no rerun of the rollover test, no device check.

## Tuning entry
- **2026-12-21** - blast-radius platform - 8 findings; 0 false_alarm; tuning: none (new check suggested: a copy sentence that states a bar must be tied to its constant by a test).

## Seat notes

```yaml
diagnose_stanza:
  symptom: the Captain's Log screen (flag off by default) could state a false bar after a bar change, and several of its refresh and failure paths have no test that fails without them
  concept: athlete_state_registry (docs/architecture/athlete-state.md rows of the learned facts)
  writers:
    - { file: lib/core/copy/captains_log_copy.dart, method: trainingNeedsMore/loggingNeedsMore/proteinNeedsMore/foodsNeedsMore/foodsDetail, line: 27 }
    - { file: lib/features/profile/providers/captains_log_provider.dart, method: captainsLogProvider, line: 37 }
  readers:
    - { file: lib/features/profile/services/captains_log_text.dart, method_or_widget: captainsLogTextOf, line: 19 }
    - { file: lib/features/profile/screens/captains_log_screen.dart, method_or_widget: CaptainsLogScreen.build, line: 21 }
  hive_key_prefix: null
  hive_key_formula: null
  sync_methods: []
  restore_methods: [restoreCompletedTickProvider]
  cloud_table: null
  cloud_columns: [null]
  contract_test_path: test/contracts/captains_log_provider_behavioral_test.dart
  ist_handling:
    - { file: lib/features/nutrition/providers/nutrition_history_provider.dart, line: 115, fn: nutritionHistoryProvider (todayKey = istDateStr) }
  provider_invalidations: [nutritionHistoryProvider, captainsLogProvider, calendarWeekProvider, restoreCompletedTickProvider]
  telemetry_op_types:
    success: []
    failure: [captains_log_trainingDays, captains_log_loggingDays, captains_log_proteinMeal, captains_log_favouriteFoods]
  cross_account_guard: true
  forbidden_patterns_checked:
    - { pattern: "setState\\(.*captains", absent: true }
    - { pattern: "Hive\\.box\\(", absent: true }
    - { pattern: "kPatternUsable|kSlotMinDays|kFavouriteMinDays in test/ tied to copy", absent: true }
  proposed_fix: tie each copy number to its constant by a test, add the retry-with-throwing-history, rollover, second-workout, coach-workout and plan-change cases, and reword three stale comments; no product code change is needed for correctness
  regression_test_planned: [test/profile/captains_log_screen_test.dart, test/contracts/captains_log_provider_behavioral_test.dart, test/features/profile/captains_log_copy_bars_test.dart]
```

Not done:
- M2 (retry without the history invalidate) and any mutant of the copy constants were reasoned, not run.
- `call_function_timeout_behavioral_test.dart` was read, not run (the machine was loaded; its own mutants not re-run).
- No full-suite or analyze run (not allowed in the seat); `flutter analyze` result of the author is not verified by me.
- Screen-test, copy-test and profile-row test files were run by nobody in this seat; only `captains_log_provider_behavioral_test.dart` was run (once with mutant M1; the unmutated baseline was not run separately, the 9 green results come from the mutated copy).
- Dev panel UI of the toggle and the `userProfileProvider` invalidate were read only.
- `docs/plan-reviews/as2b-captains-log-screen.md` and the design-doc edits were not checked.
- A real device (text scale, warm deep link on Android back) was not exercised.
