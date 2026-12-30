---
reviewed_at: 2026-12-31T00:42:00+05:30
staged_against: c96fb4c48
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, test_passes_for_wrong_reason, layout_at_large_text]
findings_count: 4
verdict: accepted
---

# Code Review — c96fb4c48 (`git diff origin/main...HEAD`, web check screen fixes)

## Finding 1 — P2 — layout_at_large_text
- **file:line:** lib/shared/widgets/wardroom/ward_phase_block.dart:80 (the title's `maxLines: 1`), with :103 (START chip) and :96 (weeks label)
- **claim:** Phase I is still cut on the plan screen. At 320 px wide and text scale 1.3, `FOUNDATION` is ellipsised. At scale 2.0 `FOUNDATION` is cut at 320, 360 and 412 px, and `WEEKS 1–4` at 320 and 360. At 3.0 other rows are cut too. The Phase I row also carries the START chip, which takes the width. The plan (section 3) says nothing is cut at 320-412 px and large text. The new test (test/wardroom/ward_phase_block_test.dart:127) pumps one width at scale 1.0 and checks only that the weeks label is below the title, so it cannot see this.
- **verification:** probe in a private copy with the real DMSans, Fraunces and JetBrainsMono files, four `WardPhaseBlock` rows inside 22 px side padding, `didExceedMaxLines` per text. 320/1.3: {FOUNDATION}. 320, 360/2.0: {FOUNDATION, WEEKS 1–4}. 412/2.0: {FOUNDATION}. Nothing is cut at scale 1.0, or at 1.3 from 360 px.
- **suggested-fix (not tried):** move the START chip into the tag `Wrap`, so the title has the whole column, or let the title take two lines. Add a test with loaded fonts (`test/core/app_fonts_test.dart` shows how) and `expectWhole` at 320/1.3 and 320/2.0.
- **status:** fixed

## Finding 2 — P3 — layout_at_large_text
- **file:line:** lib/features/train/widgets/workout_receipt_sheet.dart:114 (the AMEND LOG `Row`), panel padding at :59
- **claim:** At 320 px and text scale 3.0 the AMEND LOG row overflows by 25 px on the right. The new panel's 12 px side padding takes 24 px from a row whose label is not `Flexible`. On origin/main the same probe overflows by 0.6 px. No overflow at 1.0 to 2.0 on 320x568, 360x640 or 360x800, and DISMISS and the share button stay on screen at every size tried. The plan promised a large-text test of this sheet and there is none.
- **verification:** probe on the HEAD sheet and on `git show origin/main:` of the same file.
- **suggested-fix (not tried):** wrap the `AMEND LOG` text in `Flexible` with `textAlign: TextAlign.center`, and add the planned large-text test.
- **status:** fixed

## Finding 3 — P2 — test_passes_for_wrong_reason
- **file:line:** test/contracts/web_check_screens_test.dart (whole file); unguarded lines: lib/features/train/screens/train/week_rows.dart:231 and :309, rest_day_sheet.dart:39 and :49, lib/features/profile/screens/week_recap_screen.dart:285, lib/features/profile/widgets/captains_log/captains_log_entry_card.dart:70, lib/features/onboarding/screens/plan_screen.dart:229
- **claim:** Five shipped changes have no test that notices their removal (CLAUDE.md §4.4 rule 21): the Workout list's "Joined later" row, the rest sheet's joined-later version, the recap's spoken "joined later", the burn bar heading, and the FREE / PRO tags. The founder saw the Workout list case first. Also, `HitTestBehavior.opaque` and the full width of DISMISS are not asserted: the test reads only the height (not mutated).
- **verification:** in a private copy all five were broken at once (label branch made `false`, `joinedLater: false` passed to the sheet, spoken branch deleted, heading under `if (false)`, `tag: null`, tips under `if (true)`). Each edit was confirmed by grep. `web_check_screens_test.dart` passed 9 of 9, and the 37 test files that name these screens or widgets passed 603 of 603.
- **suggested-fix:** widget tests for the week row and rest sheet with a `pre_onboarding` row, the recap strip's semantics label, the entry card with a `dailyBurn` progress, and a pump of `PlanScreen`'s phase rows.
- **status:** fixed

## Finding 4 — P3 — plan_vs_diff
- **file:line:** docs/plans/web-check-screens.md:52-55
- **claim:** The plan says one behavioural test per item in `test/contracts/` and one diagnose-doc per fix. There are four diagnose-docs. The plan screen (O10, including the cut titles) and the removed RPE box (O4) have no diagnose-doc and no test in `web_check_screens_test.dart`. RPE is covered by `test/profile/reports_screen_large_text_test.dart`. The plan screen's headline, fourth row and free line have no test at all.
- **verification:** `git diff origin/main...HEAD --stat`; `grep -rnwE "PlanScreen|planWhatIsFree|planLongHaulWhat" test` shows no test that pumps the screen.
- **suggested-fix:** add the plan-screen test with the one for finding 1, and a diagnose-doc for the cut titles.
- **status:** fixed

## Checked, no finding
- Burn card sentence: all five goal tokens, unknown and null goal; target equal to, above and below both the stored and the rounded burn; null, non-number and unreadable inputs. `plannedTargetOf` reads the same base pack as Nutrition, and a diet strategy does not change calories.
- Days named: `titleOf` callers (swap picker, coach snapshot), `workoutDayDataFromScheduleRow` (current and past weeks), the unfinished-session codec, Home's strip (already read the reason), Home's day sheet. The hold rows show `Rest`, but a hold never covers the pre-onboarding week.
- No new Hive write, cloud write, catch that hides a failure without a stated fallback, unawaited future or secret in the diff.

## Dispositions

accepted by the author under the founder's delegation of 2026-12-16.

1. Fixed: START moved under the title into the tag line; the plan screen is pumped at 320 px with the app's Fraunces at 1.3 and 2.0, with all three of the app's families loaded. (Two header rows reported as overflowing were a false alarm of the test font, the other families not being loaded; both are as on main.)
2. Fixed: AMEND LOG is Flexible; the large-text test now collects overflow reports, and removing the Flexible turns it red.
3. Fixed: a test for each of the five; breaking all five turned four tests red (one test covers the row and the sheet).
4. Fixed: diagnose-docs e1b74d (plan screen) and c38a0f (RPE box), with their tests.

Delta check of the plan and diff (184a3dcb8), one P2 (the receipt test could not fail) and three P3: all four answered in the following commit.

## Founder triage notes

## Tuning entry
- **2026-12-31** - blast-radius account - 4 findings; 0 false_alarm; tuning: none. A layout claim in a plan was checked with the real font files; the test font and a single width hid it.
