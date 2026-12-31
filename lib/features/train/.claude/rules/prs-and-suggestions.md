---
paths:
  - "providers/train_provider.dart"
  - "providers/workout_surface_invalidation.dart"
  - "repositories/workout_repository.dart"
  - "screens/active_workout/completion_sheet.dart"
  - "screens/active_workout/exercise_card.dart"
  - "screens/active_workout/exercise_last_try_lines.dart"
  - "screens/active_workout/exercise_media_viewer.dart"
  - "screens/active_workout/overload_indicator.dart"
  - "screens/active_workout/screen.dart"
  - "screens/train/exercise_preview_sheet.dart"
  - "screens/train/expanded_exercises.dart"
  - "services/exercise_pr_flags.dart"
  - "services/exercise_pr_series.dart"
  - "services/finish_pr_lines.dart"
  - "providers/finish_rank_provider.dart"
  - "providers/next_card_provider.dart"
  - "services/next_card.dart"
  - "providers/week_offer_provider.dart"
  - "widgets/week_offer_card.dart"
  - "widgets/next_workout_card.dart"
  - "widgets/rank_streak_row.dart"
  - "services/finish_moments.dart"
  - "services/finish_summary.dart"
  - "widgets/finish_medal.dart"
  - "services/log_exercise_logic.dart"
  - "widgets/edit_workout_log_sheet.dart"
  - "widgets/exercise_sparkline.dart"
  - "widgets/expandable_day_card.dart"
  - "widgets/workout_receipt_card.dart"
---

# Personal records, LAST and TRY lines, weight and reps prefill

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `exercise_personal_records` | **DERIVED — no dedicated writer.** No stored PR flag since OI-538 4e-i-b3-ii-b (`b3b2c9`): `logExercise` / `editLog` / `deleteLog` write rows only, and a row's PR state is the app's ONE PR rule `prFlagsOf` (`services/exercise_pr_flags.dart`, strict `>`) over the rows; old rows may still carry a stale `is_pr` that nothing reads (ban `exlog_is_pr_read_ban_test.dart`). `WorkoutRepository.loadAllExercisePRs` (workout_repository.dart:1033) computes best-per-set from `exlog_*` through `exercisePrValueOfRow` (`services/exercise_pr_series.dart`, the ONE per-row value rule, shared with the Home PR charts; on an equal value the earlier day wins, so the PR date is the first day the best was achieved). Units (OI-761): the PR list and the series show the unit of the exercise's latest dated row with a value (`exercisePrUnitOf`, `exercisePrRowsOf`); `prFlagsOf` compares within each unit, so a mark never depends on a later row in another unit. The AI `logPR` tool was **removed 2026-05-31** (derive-only surface, ADR-0012) — PRs are never AI-asserted, only computed from logged sets. | `PrSnapshot` (Home AND Train, 83e031; Train's key-lift reader `loadKeyLiftPRs` deleted), profile `rank_ladder` (PR-derived rank promotions). The FINISH banner and the badge PR count read the app's one PR rule over `WorkoutReadService.keyedExlogRows` (the one key predicate; NEVER filter on `type`, `81c4e2`): `PrFlag.beaten` (a day's PR strictly above what the PR list showed before that day, earlier days or the undated best; a first-ever log is a PR, not beaten). The banner is `finishPrRecords` / `finishPrLines` (`services/finish_pr_lines.dart`; the lines are the records printed; the finish screen's big headline reads the record from `ActiveWorkoutData.finishSummary`, the save-time count of what FINISH wrote) over `prFlagDetailsOfYielding` snapshots taken before the saves and after the last write: the records THIS session raised, per (name, day), never a day's record an earlier session or a coach log already set (P4); owner-checked, a failed scan gives no banner (`finish_pr_scan_failed`). The receipt's PR lines use `beaten` too (founder 2026-12-28: the share card lists records raised, never a first-ever lift). Every PR COUNT elsewhere (Train rows, PR list, coach `total_prs`, server `pr_count`, the push) means `isPr`, one per name per day (`countPrDays`) (the server's `getProgressSummary.pr_count` counts it that way through `_shared/pr_count.ts`, OI-602); only the badge unlock, the banner and the receipt's lines use `beaten` (OI-538 4e-i-b3-i, `b3e1a7`). Guard `exlog_type_field_read_ban_test.dart`. |
| `device_pr_rule_readers` (OI-538 4e-i-b2a-i, `4e2a1d`) | `prFlagDetailsOf` (`services/exercise_pr_flags.dart`, the same walk as `prFlagsOf`) -> `devicePrFlagsProvider` (`lib/features/home/providers/device_pr_flags_provider.dart`; watches the PR list, `builtAtMs`, `unavailable` when unreadable; no switch since 4e-i-b3-ii-a, `b3a2f7`) | The receipt's PR lines (`fromExerciseLogs(prFlags:)`; Home watches, the day sheet takes a getter, the completion sheet reads at the tap), the Train rows (`expanded_exercises.dart`, keyed by Hive key) and the preview sheet: the receipt lists a row whose `ruleFlagOf` is `beaten`; `DevicePrFlags.isPrOf` = the rule for a seen key written before the build, else not a PR until the next rebuild; `unavailable` (or a null getter) shows no PR line. The stored `is_pr` is never read (ban `exlog_is_pr_read_ban_test.dart`). A writer that changes an exlog row invalidates the PR list (the edit sheet through a container captured before its first await). Never read `log['is_pr']` in a new UI reader. Tests `test/contracts/device_pr_rule_*_test.dart`. |
| `active_workout_weight_prefill` (OI-353 / OI-173, founder 2026-11-21) | **No writer here; the Train screen reads the LAST LOGGED SESSION only.** `_getLastPerformance` (`train_provider.dart`, via `WorkoutReadService.logsForExercise`) gives the latest session's first set; `ActiveWorkout` rows are built with `weight: '0kg'` (`train_provider.dart`), so the plan's `suggested_weight` is never an input of the active workout (the phase preview shows it). | `exercise_card._initControllers`: weight prefill = last weight x `prefillLoadFactor` (`effectiveLoadFactor`; 1.0 on an assisted lift, OI-731), else BLANK (a new user or a first-time exercise logs their own comfortable weight, by decision: no cold-start estimate); reps = last reps, else the rep-range midpoint (`trainPlanReps` = `planRepsPrefill(...) ?? 8`, `services/log_exercise_logic.dart`, the card's ONE reps reader since PR 523's B-pass; the coach's Log workout sheet uses the same rule and leaves non-numeric plan reps blank, 3c-0 `7b3d9e`). The weight text is `formatWeightDisplayValue` (`lib/core/utils/weight_text.dart`). `exercise_last_try_lines.dart`: `LAST:` and `TRY:` need history. **LAST names the last session's heaviest set** (`topWeight` / `topReps`, the rule's own `topSetOf`; on an assisted lift the least help); without a load the best set of that row, by the type the row was logged under: its most reps, or a hold's longest time (`bestReps` / `bestSeconds`, words `lastLineText`; nothing for a run, a carry, an assisted lift or a row without its sets; O18, `e5c092`, test `last_line_text_test.dart`), `ExpandableDayCard`'s `Last:` too, a widget nothing builds today; the prefill and the arrow keep the FIRST set (`lastWeight` / `lastReps`). **TRY (AS5a-1b, on for everyone since `docs/plans/flip-learned-try.md`):** the number is the plan's own rule (`nextLoad`, `plan_engine/next_load.dart`) over this lift's logged sessions, from the heaviest set of LAST's row; hold asks one more rep up to the range's top, a new weight shows the card's reps (`tryRepsOf`); nothing from day 22 of the lift's own gap (OI-188). `_learnedTry` decides, `LastPerformanceData.learnedTry` carries it, null = no TRY. Whether TRY may stand at all is `ActiveWorkoutData.showsTry` alone: no session cut, no deload week. Never a second copy of either rule. **Refresh (AS5a-0, `9c4e7a`):** `lastPerformanceProvider` watches `authUserIdTokenProvider` (empty on `'<anon>'`, no box read) and `restoreCompletedTickProvider`; `_persistCompletion`'s `finally` and the edit sheet's batch invalidate it, as the coach paths' `invalidateWorkoutSurfaces` does. A new writer of exercise rows must invalidate it too (OI-376); a launch restore the full reload does not cover bumps the tick too (`b29c39`). LAST = the latest SAVED session. The active-workout readers (LAST/TRY lines, the arrow, the prefill) read `sessionLastPerformanceProvider`: after FINISH the session keeps each lift's pre-save LAST (`ActiveWorkoutData.lastBeforeSave`), so REVIEW WORKOUT compares with the session before, never with itself. The plan field stays in the engine for the AI coach log sheet only; do not wire it into Train without a new founder call. |
