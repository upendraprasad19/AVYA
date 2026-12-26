---
reviewed_at: 2026-12-24T02:20:00+05:30
staged_against: 794881d0f (base 25ad15fe3), PR 623
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, blast_radius_mismatch, guard_without_its_mirror, unawaited_no_error_sink, ship_dark_flag]
findings_count: 4
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal, CI was green on the reviewed commits (PR 623, head 5eeae03c1), and it runs again on the fixes before the merge
---

# Code Review — AS4a-2 "What's coming" (794881d0f)

Scope: `git diff 25ad15fe3 794881d0f`. Worktree used for context only; a copy was
mutated (6 mutants, all red). Gate-level things (record `bpass: pending`, CI) are the other seat's.

## Finding 1 — P2 — guard_without_its_mirror (C1, C5)
- **file:line:** lib/features/profile/services/captains_log.dart:276 (`progress: _progress(pattern.sessions, kPatternUsableSessions)`); lib/features/profile/services/captains_log_text.dart `_progressLine` (trainingDays arm); lib/core/copy/captains_log_copy.dart:81 (`trainingNeedsMore`)
- **claim:** The training-days count counts only ONE of the entry's two bars. `trainingPattern` (lib/features/train/services/training_pattern.dart:186-189) needs `sessions >= 6` AND `spanDays >= 21` (and a session in the last 14 days). While `sessions < 6` the card now says `5 of 6 training days.` with a bar at 83 %, and the old sentence `Shows from 6 training days spread over three weeks.` (the only place that said "three weeks") is gone. At 6 sessions in a week the count is "full": progress becomes null, the bar disappears and the old sentence returns. By hand, a daily trainer: day 5 sessions 5 span 5 -> (5,6) bar 5/6; day 6 sessions 6 span 6 -> confidence `low`, `idle` false (span < 21), progress null -> the bar vanishes exactly when the user reaches the number on the card, and the entry stays shut for 15 more days. So a list line says "5 of 6" and the entry does not come on the sixth session, for the most engaged users, in the first week, which is the sale the plan was written for. The plan (D1 table, "Null when 6 or more") chose this knowingly, but it did not weigh that the sentence it replaces is the only statement of the second bar, and the test (`captains_log_test.dart` ~line 100, `pattern(low, span: 20)` -> `progress` null) pins the vanishing instead of covering it.
- **verification:** `sed -n 182,190p lib/features/train/services/training_pattern.dart`; `grep -n "kPatternUsableSpanDays" lib/features/profile/services/captains_log.dart` (used only for `idle`, not for the count); mutant-free reading of `captainsLogTextOf(trainingDaysEntry(pattern(low, sessions: 5), null))`.
- **suggested-fix:** keep the three-weeks fact on the card while counting (a second line, or `5 of 6 training days, over three weeks.`), or count the span as its own `have of 21 days` once the sessions are full instead of dropping the bar.
- **status:** fixed: the entry names both counts (`5 of 6 training days, covering 5 of 21 days.`) and its bar follows the one further behind (`_furtherBehind`, shared with the burn). Six rows in `captains_log_test.dart`, days 3 and 10 in `captains_log_provider_behavioral_test.dart`; the mutants (the other count, the span not capped) are red.

## Finding 2 — P3 — sentence_dropped (C1, C5): sleep and steps do the same
- **file:line:** lib/features/profile/services/captains_log.dart:529 (`progress: usable ? null : _progress(fact.count, need)`); lib/features/profile/services/health_habits.dart:104-111
- **claim:** `usualSleep` also needs a night in the last 7 days; `usualSteps` also needs the `steps_reread_on` marker ("checked against your phone"). The count line (`9 of 14 nights.`, `9 of 10 days with steps.`) replaces the sentence that said so (`sleepNeedsMore`, `stepsNeedsMore`). A user at 13 of 14 whose last night is 8 days old gets 14 of 14 only with a fresh night, which the card no longer says. Smaller than Finding 1 (the missing night is the user's next night anyway; the marker is the app's job).
- **verification:** `sed -n 95,112p lib/features/profile/services/health_habits.dart`.
- **status:** fixed: the sentence of what the rule asks for stays under the count for usual sleep and usual steps; the mutant is red.

## Finding 3 — P3 — writer_reader_drift (docs) (C8)
- **file:line:** docs/architecture/athlete-state.md:177 ("A count is there only where days alone open the entry"); lib/features/profile/CLAUDE.md:29 ("Never count what does not open the entry by itself")
- **claim:** False for three of the five counted kinds: training days (needs a 21-day span and recency), usual sleep (a night in the last 7 days), usual steps (the marker). Only protein by meal, usual foods and the burn's first two gaps are opened by the counted days alone. Both statements are the rule a later author will follow, and the code breaks it in Findings 1 and 2.
- **verification:** compare with `trainingPattern` lines 182-195 and `_usualOf`.
- **suggested-fix:** state the truth ("the count is of days; another bar may still be shut when it is full") or fix the code per Finding 1.
- **status:** fixed: both statements say what the code does now.

## Finding 4 — P3 — count_goes_down_unexplained (C1, C2)
- **file:line:** lib/core/utils/weight_trend.dart:156-160, lib/features/profile/providers/daily_burn_provider.dart:36 (`sinceKey: goalChangeDayKey(p)`), lib/features/profile/services/captains_log.dart:380 (burn progress)
- **claim:** A goal change moves the window start to the goal day for every counted day of the burn: `9 of 14 food days and 5 of 8 weigh-ins` becomes `0 of 14 food days and 0 of 8 weigh-ins`, or a known burn goes back under WHAT'S COMING at 0. The card gives no reason (only the weight entry says "Counts from the day your goal was last set"). It matters once `enable_goal_change_stamp` is flipped on; the plan's "Limits" says only "the windows move on". Same class for nothing else in the diff.
- **verification:** `grep -n sinceKey lib/features/profile/providers/daily_burn_provider.dart lib/core/utils/weight_trend.dart`.
- **suggested-fix:** one line on the burn card when `sinceKey` shortened the window, or a line in "Limits" and in the ship-dark flip checklist for `enable_goal_change_stamp`.
- **status:** fixed: with a window the last goal change cut, the card says `Counts from the day your goal was last set.`; `captains_log_test.dart` at 56 and 55 days, and the real providers in `daily_burn_writer_to_reader_test.dart`; the mutant is red.

## Checked and clean (one line each, so the next seat need not redo them)
- C1 by hand, from the rule's code: (a) burn food 13, weigh-ins 7: 13*8=104 <= 7*14=98 false -> weigh-ins (7,8), words name both, bar 7/8; food 14 and ins 8..: both full -> `_progress` null for every gap that is not foodDays/weighIns (checked for 14/9, 15/8, 14/8). (b) foods lunch 6, dinner 6, snacks 3 -> tie keeps the earlier meal -> `6 of 7 days with lunch foods logged.`; at 7 `favouriteFoodsConfidence` is medium -> `noPattern` or `known`, count null. (c) protein: 2 full days + target -> (2,3); the 3rd makes `slotProteinAverages` non-empty and the fact usable, same list (`recentDays`) for count and fact. Burn windows are [56,42,28]; the first window has the largest counts, so `progress ??=` shows the widest.
- C2: singular/plural read right at 1 (all words use "N of M"); a user the burn is hidden from has no burn entry, so no weigh-in count (the weight entry's old sentence names no count); no line mentions PRO; before the restore the screen is behind `/restoring`.
- C3: `captainsLogAfterLook` read for every cell: baseline (stored null, known) -> no intro; stored null/empty, nothing known -> `{intro: today}`; news + `intro` of today -> `intro: read` in the same write; any other day -> intro gone; restart same day -> same card; `check()` once a day so an entry known after the intro's look waits for the next day (never both). Local note: the intro shows again on a second phone and after a reinstall (documented as once a sign-in).
- C4: the provider adds one `proteinFullDays` scan; a throw is inside the per-kind guard (`build` argument evaluated in `try`). `CaptainsLogNewsNotifier._show` compares by fields.
- C5: with the flag off Home never mounts the slot and the route is not reachable; the one non-flagged change is `proteinShortFact` -> `proteinFullDays` + `latestTarget(days)!`, same order and results for every input.
- C6: 320 x 2.0 is tested for `full`, `fast`, `empty` (empty holds the coming cards); header semantics tested; WardBar has no semantics, the count line carries it. P3 only: the heading is a raw `Text(AppTypography.mono)` beside an existing `WardEyebrow` widget (lib/shared/widgets/wardroom/CLAUDE.md row WardEyebrow); and the plan promised 320..430 wide, the tests have 320 (x2.0) and 800 (x1.0).
- C8: every other line of the docs of the diff matched the code (PROF-23, naming, SoT concept `captains_log_announced` constraints 2 and 6, ship-dark entry, plan D1-D4). The plan-review record's frontmatter `branch: as4a2-whats-coming` differs from the merged branch (`as4a3-burn-correction-input`, which has its own record): not read against the gate script here.

## C7 mutants (copy of the worktree; the tests of AS4a-2 only)
1. `captains_log.dart` `_burnProgress`: `food * kBurnMinWeighIns <= ins * kBurnMinFoodDays` -> `<` (grep -c 1). `captains_log_test.dart`: 1 red (`the burn follows the count that is further behind`).
2. `captains_log_announced.dart`: delete the line `if (captainsLogIntroOn(stored, today)) kCaptainsLogIntro: kCaptainsLogRead,` (grep -c 0). announced_test + announced_behavioral_test: 2 red.
3. `captains_log_screen.dart`: `Set<CaptainsLogKind>? _told;` -> `= {};` (grep -c 1). 1 red (`captains_log_news_slot_test.dart`, with the real providers the log tells Home ...).
4. `captains_log_news_provider.dart` `_show`: drop `state.intro != news.intro ||` (grep -c 1). 4 red.
5. same file `opened`: drop `kCaptainsLogIntro` from the written names (grep -c 1). 5 red.
6. `captains_log_entry_card.dart`: `progress.have > 0` -> `>= 0` (grep -c 1). 1 red (screen test, no bar at 0).
All six were reverted from `git show 794881d0f:<path>`. Baseline of `captains_log_test.dart`: 41 pass. No vacuous test found; the tests use fixed `_today` keys, the provider behavioral test uses `daysAgo` (IST). Gap: nothing pins the 21-day bar next to the count (Finding 1).

## Founder triage notes
All four taken. From the seat's clean list also: the heading is the shared `WardEyebrow`, and the layout test runs at 430 points as well as at 320.

## Tuning entry
- **2026-12-24** - blast-radius account - 4 findings (1 P2, 3 P3); 0 false_alarm; tuning: new sub-check for lens guard_without_its_mirror: when a diff REPLACES a "needs more" sentence by a count, list every bar the old sentence stated and check the count carries each one; a count of one bar that vanishes at full hides the others.

## Seat notes
Result lines:
- C1: 1 P2 (training count hides the 21-day span; vanishes at 6 of 6), 1 P3 (sleep/steps same), 1 P3 (goal change resets burn counts without words); three hand-worked cases clean.
- C2: clean in zero/one/many, hidden-burn, PRO; P3 "full day" unexplained (accepted by plan).
- C3: clean (all cells walked through the code and the behavioral tests).
- C4: clean.
- C5: clean for the flag off; with it on, the "needs more" sentences lose their second bar (Findings 1, 2).
- C6: P3 only (raw Text heading instead of `WardEyebrow`; 430 not tested).
- C7: 6 of 6 mutants red; no vacuous test; gap named in Finding 1.
- C8: 1 P3 (Finding 3).
Not done: no device or `flutter analyze` run (the other seat and CI own those); no full-suite run; did not run `captains_log_provider_behavioral_test.dart` or `captains_log_profile_row_test.dart` on the copy (read only); did not run the plan-review gate script on the record's branch name; did not test a 430-wide layout; the AS4a-3 commits were not reviewed.
