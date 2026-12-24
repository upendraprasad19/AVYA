---
paths:
  - "providers/device_pr_flags_provider.dart"
  - "providers/home_provider.dart"
  - "providers/pr_series_provider.dart"
  - "widgets/pr_snapshot.dart"
  - "widgets/pr_trend_sheet.dart"
---

# Personal records

## Single-source-of-truth contracts

| Concept | Writer | Reader (this dir) |
|---|---|---|
| `exercise_pr_series` (2026-11-25, plan `docs/plans/pr-strength-charts.md`) | none: derived from the exercise logs `WorkoutWriteService.logExercise` writes, nothing stored | `exercisePrSeriesProvider` (`providers/pr_series_provider.dart`) takes `allExercisePRsProvider` as its INPUT and returns the best value per workout day per exercise (`buildExercisePrSeries`, `lib/features/train/services/exercise_pr_series.dart`), valued by the SAME function as the PR (`exercisePrValueOfRow`) and in the PR's unit, so the chart peak is the PR. Every PR line is the RUNNING BEST (`prRunningBest`, it never dips; 592da4): the sparks draw it, and the sheet draws it as a step (carried on to today) above a muted line of the best set each day. `pr_snapshot.dart` draws a `WardSpark` on a tile (in the NUMBER row; only with 2+ days, a tile at least `kPrTileSparkMinWidth` wide and text scale up to `kPrTileSparkMaxTextScale`) and on every see-all row; a tap opens `PrTrendSheet` (range chips through the shared `weightTrendWindow`, the first PR day marked, reps on touch for weighted lifts). Free for every user, Hive only. The PR list also follows a completed restore (`restoreCompletedTickProvider`, c2f7d1). Tests `test/contracts/exercise_pr_series_writer_to_reader_test.dart`, `exercise_pr_series_provider_behavioral_test.dart`, `pr_list_follows_restore_tick_behavioral_test.dart`, `test/features/home/pr_trend_widgets_test.dart`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| Home and Train PR cards disagree | There is ONE card, `PrSnapshot`, over ONE reader (`allExercisePRsProvider` -> `loadAllExercisePRs`). Train passes `seeAll: PrSeeAll.button`; never add a second PR reader or a Train copy of the sheet (Train's key-lift grid, `loadKeyLiftPRs`, matched names by substring and printed "First logged!" on every tile; deleted). | `docs/diagnoses/2026-11-26-train-pr-card-second-reader-83e031.md`, `test/contracts/pr_card_unify_behavioral_test.dart` |
