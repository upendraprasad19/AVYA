# Coach and app use one rule (rule 25): the surfaces table

Root `CLAUDE.md` §4.4 rule 25: a coach tool, coach text or server function that states a number or rule the app shows
reuses the app's rule. This doc lists every coach tool (`registry.ts` `ALL_TOOLS`) and every Edge Function directory
against the app rule it states. `test/contracts/coach_one_rule_registry_test.dart` keeps it complete and honest.

## What a row means

- **Surface**: `tool:<name>` (one coach tool) or `fn:<dir>` (one Edge Function directory). Every surface has at least
  one row; a surface that states several rules has one row per rule.
- **States**: what the surface tells the user or the coach.
- **App rule** / **Port**: the app's Dart symbol and the server's `_shared/` symbol, each as `<full repo path>`
  `<symbol>`, or `-`.
- **Fixture**: the shared JSON fixture under `supabase/functions/_shared/testdata/` that both sides' tests read, or `-`.
- **Status**:
  - `pinned`: the surface's own code imports the Port symbol, a Deno test of the port imports it and reads the
    fixture, and a Dart test calls the App symbol and reads the same fixture. The guarantee is the compilers': renaming
    or deleting either symbol breaks a test, and the test reds while the name is unique among the Dart test's imports.
    A surface that also states a rule of its own carries that rule as a separate row.
  - `test:` + a path: an existing parity test pins the rule (a constant, a text, or a rule reached through a helper the
    surface does not import directly). Self-attested; read at every §4.12 review.
  - `OI-<n>`: an open defect on the board (`docs/audit/open_issues.md`); its `- **Surfaces**:` line lists the surface.
    Closing the OI turns the registry test red until this row changes in the same PR.
  - `own:` + a doc path + a reason: a number only the server states, or a difference the server cannot close; the doc
    is where it was decided. Self-attested.
  - `none:` + a reason: the surface states nothing the app shows (admin, payment plumbing, telemetry, storage). It is
    the surface's only row. Self-attested.
- Port aliases: `LADDER` = `kRankLadder`, `GATES` = `kRankGates` (`_shared/rank_engine.ts`); a surface may import
  either name.

The rows describe the texts with `DISABLE_COACH_PARITY_TEXT_RULES` off. Coach prose (the captain manual, prompts) is
never `pinned`. This doc is the coverage index; `docs/sot_registry.yaml` stays the contract (rule 21). Constants both
sides state (prices, plan days, day swaps, the referral, the body-composition interval) are pinned by
`test/contracts/server_constants_parity_test.dart` (OI-538 4f-ii), including the SQL copies in migrations 161 and 182
(`redeem_referral_atomic`, migration 182, holds no day literal: it takes the caller's `p_days`).

The test's stated limits (it says them in its header): the TS side uses `tsStringLiterals` / `tsCodeOnly`; the Dart
side is line based, so a symbol inside a string on a code line counts; an imported but unused symbol keeps a row
`pinned`; the check proves a test names the fixture and the symbol, not that each fixture case is asserted.

Plan and measurement: `docs/plans/2026-12-01-coach-parity-l4.md` (4f-i, 4f-ii).

## The table

| Surface | States | App rule | Port | Fixture | Status |
|---|---|---|---|---|---|
| `tool:getProgressSummary` | nutrition on-target days of the window | `lib/features/nutrition/providers/nutrition_history_provider.dart` `buildNutritionHistoryData` | `supabase/functions/_shared/on_target.ts` `nutritionWindow` | `supabase/functions/_shared/testdata/on_target_fixture.json` | pinned |
| `tool:getProgressSummary` | workout adherence (completed of planned training days) | `lib/features/train/repositories/workout_repository.dart` `WorkoutRepository.getWorkoutAdherence` | `supabase/functions/_shared/adherence.ts` `workoutAdherence` | `supabase/functions/_shared/testdata/adherence_fixture.json` | pinned |
| `tool:getProgressSummary` | training volume (kg) of a logged exercise | `lib/core/utils/exercise_volume.dart` `volumeOfSetMaps` | `supabase/functions/_shared/set_rows.ts` `volumeOfLog` | `supabase/functions/_shared/testdata/volume_fixture.json` | pinned |
| `tool:getProgressSummary` | weight change over the window | `lib/core/utils/weight_change.dart` `weightChangeOver` | `supabase/functions/_shared/weight_change.ts` `weightChangeOver` | `supabase/functions/_shared/testdata/weight_change_fixture.json` | pinned |
| `tool:getProgressSummary` | pr_count (PRs in the period, one per exercise per day) | `lib/features/train/services/exercise_pr_flags.dart` `prFlagDetailsOf` | `supabase/functions/_shared/pr_count.ts` `countPrRows` | `supabase/functions/_shared/testdata/pr_count_fixture.json` | pinned |
| `tool:getProgressSummary` | pr_count of a log pushed by an app build older than the one-rule PR push (OI-538 4e-i-b1) | - | - | - | own: `docs/plans/coach-one-rule-batch2.md` the server counts the flag the app pushed; re-deriving every flag from all history inside a windowed tool is the app's job, done at the next push of that log |
| `tool:getNutritionHistory` | nutrition days and on-target judgement of past dates | `lib/features/nutrition/providers/nutrition_history_provider.dart` `buildNutritionHistoryData` | `supabase/functions/_shared/on_target.ts` `nutritionWindow` | `supabase/functions/_shared/testdata/on_target_fixture.json` | pinned |
| `tool:getExerciseHistory` | PR value per exercise (best of the history) | `lib/features/train/services/exercise_pr_series.dart` `exercisePrValueOfRow` | `supabase/functions/_shared/pr_value.ts` `bestOf` | `supabase/functions/_shared/testdata/pr_value_fixture.json` | pinned |
| `tool:getExerciseHistory` | training volume (kg) per session | `lib/core/utils/exercise_volume.dart` `volumeOfSetMaps` | `supabase/functions/_shared/set_rows.ts` `volumeOfLog` | `supabase/functions/_shared/testdata/volume_fixture.json` | pinned |
| `tool:getExerciseHistory` | progression note (the journey line: first log to the standing PR, all history) | `lib/features/home/widgets/pr_trend_sheet.dart` `prJourneyLine` | `supabase/functions/_shared/pr_journey.ts` `prJourneyNote` | `supabase/functions/_shared/testdata/pr_journey_fixture.json` | pinned |
| `tool:getPRTimeline` | PR values over time (best of each exercise) | `lib/features/train/services/exercise_pr_series.dart` `exercisePrValueOfRow` | `supabase/functions/_shared/pr_value.ts` `bestOf` | `supabase/functions/_shared/testdata/pr_value_fixture.json` | pinned |
| `tool:getPRTimeline` | progression note (the journey line: first log to the standing PR, all history) | `lib/features/home/widgets/pr_trend_sheet.dart` `prJourneyLine` | `supabase/functions/_shared/pr_journey.ts` `prJourneyNote` | `supabase/functions/_shared/testdata/pr_journey_fixture.json` | pinned |
| `tool:getPromotionStatus` | rank ladder (rungs and gates) | `lib/core/services/rank_ladder_data.dart` `kRankLadder` | `supabase/functions/_shared/rank_engine.ts` `kRankLadder` | `supabase/functions/_shared/testdata/rank_ladder_fixture.json` | pinned |
| `tool:getPromotionStatus` | service weeks = service days / 7 from onboarding | `lib/core/services/rank_rules.dart` `rankServiceDaysOf` | `supabase/functions/_shared/rank_engine.ts` `rankServiceWeeksOf` | `supabase/functions/_shared/testdata/rank_weeks_fixture.json` | pinned |
| `tool:getPromotionStatus` | days since the last workout (IST days) | `lib/core/services/rank_rules.dart` `daysSinceLastWorkoutIst` | `supabase/functions/_shared/rank_engine.ts` `daysSinceLastWorkoutIst` | `supabase/functions/_shared/testdata/rank_gap_fixture.json` | pinned |
| `tool:getPromotionStatus` | completion rate over the rank window | `lib/features/train/repositories/workout_repository.dart` `WorkoutRepository.completionRateOverWindow` | `supabase/functions/_shared/schedule_completion.ts` `completionRateOverWindow` | `supabase/functions/_shared/testdata/completion_fixture.json` | pinned |
| `tool:getPromotionStatus` | unmet gates for the next rank | `lib/core/services/rank_service.dart` `RankService.testUnmetGates` | - | `supabase/functions/_shared/testdata/rank_unmet_gates_fixture.json` | test: `test/contracts/server_rank_rules_parity_test.dart` |
| `tool:getPromotionStatus` | streak is current (fresh) for the streak gate | `lib/features/train/repositories/workout_repository.dart` `WorkoutRepository.currentStreak` | - | - | test: `test/contracts/server_push_day_rules_parity_test.dart` |
| `tool:getFormCues` | form cues of an exercise | `lib/shared/widgets/exercise_plate/exercise_cues.dart` `exerciseCuesOf` | `supabase/functions/_shared/exercise_cues.ts` `exerciseCuesOf` | `supabase/functions/_shared/testdata/exercise_cues_fixture.json` | pinned |
| `tool:getFormCues` | cues of a name shared by a community row and a bundled row | - | - | - | OI-611 |
| `tool:suggestMeal` | food type of the user (diet preference) | `lib/core/constants/food_types.dart` `foodTypeOf` | `supabase/functions/_shared/food_types.ts` `normalizeFoodType` | `supabase/functions/_shared/testdata/food_type_vocabulary.json` | pinned |
| `tool:suggestMeal` | diet strategy of the user | `lib/core/constants/diet_strategies.dart` `dietStrategyOf` | `supabase/functions/_shared/diet_strategies.ts` `normalizeDietStrategy` | `supabase/functions/_shared/testdata/diet_strategy_vocabulary.json` | pinned |
| `tool:suggestMeal` | serving unit of a food (g or ml) | `lib/core/services/custom_food_rules.dart` `customFoodServingUnit` | `supabase/functions/_shared/serving_unit.ts` `servingUnitOf` | `supabase/functions/_shared/testdata/serving_unit_fixture.json` | pinned |
| `tool:suggestMeal` | which foods pass the food type and the strategy carbs cap | - | - | - | OI-599 |
| `tool:suggestMeal` | whether the user's own saved foods are offered, and which are left out (food type judged from the name, no cuisine tag, the newest 200 only) | - | - | - | own: `docs/plans/coach-suggest-own-foods.md` the app has no suggestion list (its food search lists own foods first); the founder decided on 2026-12-06 that the coach offers them (OI-623); the food type of an own food is judged from its name only (the same class as OI-599), an own food has no cuisine tag so an Indian-only request offers none, and only the newest 200 saved foods are read |
| `tool:suggestMeal` | the values of one serving of an own food (whole numbers, from the per-100 values and the serving grams) | `lib/core/services/custom_food_rules.dart` `customFoodStdFields` | `supabase/functions/_shared/saved_foods.ts` `ownFoodServingValues` | `supabase/functions/_shared/testdata/own_food_serving_fixture.json` | pinned |
| `tool:suggestMeal` | an own food's blank protein, carbs or fat is unknown, never 0 (such a food is no protein-target hit and is left out under a carbs cap) | `lib/core/services/custom_food_rules.dart` `customFoodValueKnown` | `supabase/functions/_shared/saved_foods.ts` `ownFoodCandidatesOf` | `supabase/functions/_shared/testdata/saved_food_fixture.json` | pinned |
| `tool:suggestMeal` | own food values the app cannot write (a serving of 0, below 0 or over 10000, a per-100 value over 100) or a row with only serving values (the stated divergences of the two fixtures) | - | - | - | own: `docs/plans/coach-suggest-own-foods.md` the app cannot write those values and its rule has no range check; the server reads such a serving as none and such a value as unknown, and says whole numbers where the app may show a legacy decimal |
| `tool:logSet` | accepted weight, reps and sets (reps 1-60 per set, weight up to 500 kg, at most 20 sets) | `lib/features/train/services/log_exercise_logic.dart` `logSetBoundsError` | `supabase/functions/_shared/log_set_bounds.ts` `logSetBoundsError` | `supabase/functions/_shared/testdata/log_set_bounds_fixture.json` | pinned |
| `tool:createCustomExercise` | accepted name length, categories and logging types | - | - | - | OI-604 |
| `tool:createCustomExercise` | default sets, reps and duration bounds (1-10 sets, 1-60 reps, 5-3600 s; reps equal a logged set's `kLogRepsMax`, OI-689 closed) | `lib/core/services/custom_exercise_rules.dart` `kCustomExerciseDefaultBounds` | - | - | test: `test/contracts/custom_exercise_bounds_parity_test.dart` |
| `tool:createCustomTemplate` | accepted name length and the duplicate-name trim | - | - | - | OI-604 |
| `tool:shortenWorkout` | accepted target minutes (10-120) | - | - | - | OI-604 |
| `tool:modifyWorkoutForInjury` | severity changes no swap (the coach text says so) | `lib/features/ai_coach/services/injury_swap_planner.dart` `InjurySwapPlanner.plan` | - | - | test: `test/contracts/coach_injury_severity_one_rule_test.dart` |
| `tool:logMealByText` | how a logged meal is confirmed (the description) | - | - | - | OI-601 |
| `tool:logMealByText` | a saved food's name as the user typed it (the match key) | `lib/core/services/custom_food_rules.dart` `customFoodNameKey` | `supabase/functions/_shared/saved_foods.ts` `loadSavedFoodCandidates` | `supabase/functions/_shared/testdata/saved_food_fixture.json` | pinned |
| `tool:logMealByText` | which of protein, carbs and fat a saved food has no value for (the unknown marker) | `lib/core/services/logged_unknown_rules.dart` `unknownOfCustomFoodRow` | `supabase/functions/_shared/saved_foods.ts` `loadSavedFoodCandidates` | `supabase/functions/_shared/testdata/saved_food_fixture.json` | pinned |
| `tool:logMealByText` | a resolved item's numbers are whole numbers; a saved food with only serving values and no serving grams is not computable | - | - | - | own: `docs/plans/saved-food-values.md` the server states whole numbers (the app's AI items are whole too) and cannot read a `_std`-only food with no serving grams, which the app reads as known; decided in the plan's rounds 1 and 2 |
| `fn:streak-guardian` | today's strip status (training, rest, done) | `lib/core/utils/calendar_day_status.dart` `stripWeek` | `supabase/functions/_shared/strip_day.ts` `stripDayStatusOf` | `supabase/functions/_shared/testdata/strip_day_fixture.json` | pinned |
| `fn:streak-guardian` | per-day vetoes from the cloud statuses (done, moved, ghost days) | - | - | - | own: `docs/diagnoses/2026-12-04-coach-adherence-one-rule-4e2b7d.md` the cloud week rows lag a day edit; the server overlays the per-day statuses the app already holds locally |
| `fn:morning-alert` | today's strip status (training, rest, done) | `lib/core/utils/calendar_day_status.dart` `stripWeek` | `supabase/functions/_shared/strip_day.ts` `stripDayStatusOf` | `supabase/functions/_shared/testdata/strip_day_fixture.json` | pinned |
| `fn:morning-alert` | per-day vetoes from the cloud statuses (done, moved, ghost days) | - | - | - | own: `docs/diagnoses/2026-12-04-coach-adherence-one-rule-4e2b7d.md` the cloud week rows lag a day edit; the server overlays the per-day statuses the app already holds locally |
| `fn:workout-window-closing` | today's strip status (training, rest, done) | `lib/core/utils/calendar_day_status.dart` `stripWeek` | `supabase/functions/_shared/strip_day.ts` `stripDayStatusOf` | `supabase/functions/_shared/testdata/strip_day_fixture.json` | pinned |
| `fn:workout-window-closing` | per-day vetoes from the cloud statuses (done, moved, ghost days) | - | - | - | own: `docs/diagnoses/2026-12-04-coach-adherence-one-rule-4e2b7d.md` the cloud week rows lag a day edit; the server overlays the per-day statuses the app already holds locally |
| `fn:streak-guardian` | the streak is current | `lib/features/train/repositories/workout_repository.dart` `WorkoutRepository.currentStreak` | `supabase/functions/_shared/streak_fresh.ts` `streakIsCurrent` | `supabase/functions/_shared/testdata/streak_fresh_fixture.json` | pinned |
| `fn:streak-guardian` | invented statistics and milestone numbers in push copy | - | - | - | OI-607 |
| `fn:morning-alert` | the streak is current | `lib/features/train/repositories/workout_repository.dart` `WorkoutRepository.currentStreak` | `supabase/functions/_shared/streak_fresh.ts` `streakIsCurrent` | `supabase/functions/_shared/testdata/streak_fresh_fixture.json` | pinned |
| `fn:morning-alert` | invented statistics and milestone numbers in push copy | - | - | - | OI-607 |
| `fn:streak-guardian` | who gets the streak push (a live streak of 7+ days, as the app's "streak at risk" coach card; founder 2026-12-16) | `lib/features/ai_coach/services/streak_risk_rule.dart` `streakRiskEligible` | `supabase/functions/_shared/streak_risk.ts` `streakRiskEligible` | `supabase/functions/_shared/testdata/streak_risk_fixture.json` | pinned |
| `fn:morning-alert` | yesterday's nutrition on target | `lib/features/nutrition/providers/nutrition_history_provider.dart` `buildNutritionHistoryData` | `supabase/functions/_shared/on_target.ts` `nutritionWindow` | `supabase/functions/_shared/testdata/on_target_fixture.json` | pinned |
| `fn:evaluate-rank-promotions` | streak is current (fresh) for the streak gate | `lib/features/train/repositories/workout_repository.dart` `WorkoutRepository.currentStreak` | - | - | test: `test/contracts/server_push_day_rules_parity_test.dart` |
| `fn:evaluate-rank-promotions` | rank ladder (rungs and gates) | `lib/core/services/rank_ladder_data.dart` `kRankLadder` | `supabase/functions/_shared/rank_engine.ts` `kRankLadder` | `supabase/functions/_shared/testdata/rank_ladder_fixture.json` | pinned |
| `fn:evaluate-rank-promotions` | service weeks = service days / 7 from onboarding | `lib/core/services/rank_rules.dart` `rankServiceDaysOf` | `supabase/functions/_shared/rank_engine.ts` `rankServiceWeeksOf` | `supabase/functions/_shared/testdata/rank_weeks_fixture.json` | pinned |
| `fn:evaluate-rank-promotions` | days since the last workout (IST days) | `lib/core/services/rank_rules.dart` `daysSinceLastWorkoutIst` | `supabase/functions/_shared/rank_engine.ts` `daysSinceLastWorkoutIst` | `supabase/functions/_shared/testdata/rank_gap_fixture.json` | pinned |
| `fn:evaluate-rank-promotions` | completion rate over the rank window | `lib/features/train/repositories/workout_repository.dart` `WorkoutRepository.completionRateOverWindow` | `supabase/functions/_shared/schedule_completion.ts` `completionRateOverWindow` | `supabase/functions/_shared/testdata/completion_fixture.json` | pinned |
| `fn:evaluate-rank-promotions` | total workouts on the promotion row and in the ceremony text (the stored count) | `lib/core/services/rank_service.dart` `RankService.totalWorkoutsDone` | `supabase/functions/_shared/rank_engine.ts` `storedTotalWorkouts` | `supabase/functions/_shared/testdata/stored_total_workouts_fixture.json` | pinned |
| `fn:future-prediction` | completion rate behind the forecast adherence | `lib/features/train/repositories/workout_repository.dart` `WorkoutRepository.completionRateOverWindow` | `supabase/functions/_shared/schedule_completion.ts` `completionRateOverWindow` | `supabase/functions/_shared/testdata/completion_fixture.json` | pinned |
| `fn:weekly-recalc` | completion rates the recalc reads | `lib/features/train/repositories/workout_repository.dart` `WorkoutRepository.completionRateOverWindow` | `supabase/functions/_shared/schedule_completion.ts` `loadCompletionRates` | `supabase/functions/_shared/testdata/completion_fixture.json` | pinned |
| `fn:pr-detection` | PR value of the detected PR | - | `supabase/functions/_shared/pr_value.ts` `loadExerciseValues` | - | test: `supabase/functions/_shared/pr_value_load_test.ts` |
| `fn:i-see-you-callout` | PR value in the bad-sleep PR callout | - | `supabase/functions/_shared/pr_value.ts` `loadExerciseValues` | - | test: `supabase/functions/_shared/pr_value_load_test.ts` |
| `fn:i-see-you-callout` | which night is "last night" for the sleep hours | - | - | - | OI-595 |
| `fn:protein-gap-alert` | the day's protein target (target history as of the day) | `lib/features/nutrition/providers/nutrition_history_provider.dart` `buildNutritionHistoryData` | `supabase/functions/_shared/on_target.ts` `historyAsOf` | `supabase/functions/_shared/testdata/on_target_fixture.json` | pinned |
| `fn:protein-gap-alert` | food type for the quick fix | `lib/core/constants/food_types.dart` `foodTypeOf` | `supabase/functions/_shared/food_types.ts` `normalizeFoodType` | `supabase/functions/_shared/testdata/food_type_vocabulary.json` | pinned |
| `fn:plateau-alert` | plateau notice (flat compound lifts) | `lib/shared/repositories/plan_engine/plateau_scan.dart` `PlateauScan.flatCompoundLifts` | `supabase/functions/_shared/plateau_scan.ts` `plateauNoticeText` | `supabase/functions/_shared/testdata/plateau_scan_fixture.json` | pinned |
| `fn:plateau-alert` | compound status of a name shared by a community row and a bundled row | `lib/shared/repositories/exercise_repository.dart` `ExerciseRepository.getByExactName` | - | - | OI-610 |
| `fn:weekly-report` | weight change of the week | `lib/core/utils/weight_change.dart` `weightChangeOver` | `supabase/functions/_shared/weight_change.ts` `weightChangeOver` | `supabase/functions/_shared/testdata/weight_change_fixture.json` | pinned |
| `fn:weekly-report` | nutrition on-target share of the week | `lib/features/nutrition/providers/nutrition_history_provider.dart` `buildNutritionHistoryData` | `supabase/functions/_shared/on_target.ts` `onTargetShare` | `supabase/functions/_shared/testdata/on_target_fixture.json` | pinned |
| `fn:weekly-report` | plateau notice (flat compound lifts) | `lib/shared/repositories/plan_engine/plateau_scan.dart` `PlateauScan.flatCompoundLifts` | `supabase/functions/_shared/plateau_scan.ts` `plateauNoticeText` | `supabase/functions/_shared/testdata/plateau_scan_fixture.json` | pinned |
| `fn:weekly-report` | diet preference line | `lib/core/constants/food_types.dart` `foodTypeOf` | `supabase/functions/_shared/food_types.ts` `dietPreferenceLine` | `supabase/functions/_shared/testdata/food_type_vocabulary.json` | pinned |
| `fn:weekly-report` | diet strategy line | `lib/core/constants/diet_strategies.dart` `dietStrategyOf` | `supabase/functions/_shared/diet_strategies.ts` `weeklyReportDietStrategyLine` | `supabase/functions/_shared/testdata/diet_strategy_vocabulary.json` | pinned |
| `fn:weekly-report` | supplement card doses | - | `supabase/functions/_shared/captain_manual.ts` `DIET_SUPPLEMENTS_MANUAL_PASSAGE` | `supabase/functions/_shared/testdata/supplement_card.json` | test: `supabase/functions/_shared/captain_manual_diet_supplements_test.ts` |
| `fn:weekly-report` | PRO-only report (free users get none), `supabase/functions/weekly-report/index.ts` | - | - | - | test: `test/contracts/weekly_report_pro_gate_writer_to_reader_test.dart` |
| `fn:weekly-report` | sessions, adherence, invented defaults, send time, promotion bounds | - | - | - | OI-592 |
| `fn:weekly-report` | the week number (the program week the sync projects into user_progress.current_week) | `lib/core/services/workout_schedule_read_service.dart` `WorkoutScheduleReadService.currentWeekColumnProjection` | - | - | test: `test/contracts/program_week_projection_behavioral_test.dart` |
| `fn:weekly-report` | compound status of a name shared by a community row and a bundled row | `lib/shared/repositories/exercise_repository.dart` `ExerciseRepository.getByExactName` | - | - | OI-610 |
| `fn:weekly-report` | hold week signalled by week_number > 4 | - | - | - | own: `docs/plans/2026-12-01-coach-parity-l4.md` the cloud has no is_hold column, so the server reads the hold from the week number |
| `fn:weekly-recap-ready` | the week number in the recap push (the projected program week) | `lib/core/services/workout_schedule_read_service.dart` `WorkoutScheduleReadService.currentWeekColumnProjection` | - | - | test: `test/contracts/program_week_projection_behavioral_test.dart` |
| `fn:weekly-recap-ready` | hold week signalled by week_number > 4 | - | - | - | own: `docs/plans/2026-12-01-coach-parity-l4.md` the cloud has no is_hold column, so the server reads the hold from the week number |
| `fn:ai-proxy` | cart audit reply shape | `lib/features/nutrition/widgets/cart_auditor_section.dart` `CartAuditorSection` | `supabase/functions/_shared/cart_reply.ts` `cartBodyFor` | `supabase/functions/_shared/testdata/cart_reply_fixture.json` | pinned |
| `fn:ai-proxy` | a saved food's name as the user typed it (the match key) | `lib/core/services/custom_food_rules.dart` `customFoodNameKey` | `supabase/functions/_shared/saved_foods.ts` `loadSavedFoodCandidates` | `supabase/functions/_shared/testdata/saved_food_fixture.json` | pinned |
| `fn:ai-proxy` | which of protein, carbs and fat a saved food has no value for (the unknown marker) | `lib/core/services/logged_unknown_rules.dart` `unknownOfCustomFoodRow` | `supabase/functions/_shared/saved_foods.ts` `resolveSavedFoodItems` | `supabase/functions/_shared/testdata/saved_food_fixture.json` | pinned |
| `fn:ai-proxy` | a resolved item's numbers are whole numbers; a saved food with only serving values and no serving grams is not computable | - | - | - | own: `docs/plans/saved-food-values.md` the server states whole numbers (the app's AI items are whole too) and cannot read a `_std`-only food with no serving grams, which the app reads as known; decided in the plan's rounds 1 and 2 |
| `fn:ai-proxy` | free chat messages per day | `lib/core/constants/app_constants.dart` `AppConstants.freeAiMessagesPerDay` | `supabase/functions/_shared/ai_limits.ts` `FREE_CHAT_DAILY_CAP` | - | test: `test/contracts/ai_message_limit_parity_test.dart` |
| `fn:ai-proxy` | supplement card doses (captain manual) | - | `supabase/functions/_shared/captain_manual.ts` `DIET_SUPPLEMENTS_MANUAL_PASSAGE` | `supabase/functions/_shared/testdata/supplement_card.json` | test: `supabase/functions/_shared/captain_manual_diet_supplements_test.ts` |
| `fn:ai-proxy` | scan + cart daily budget wording (captain manual) | - | - | - | OI-593 |
| `fn:ai-proxy` | a bottle of water in ml (write-claim prompt) | - | - | - | OI-591 |
| `fn:ai-proxy` | where the coach reads adherence (`supabase/functions/_shared/captain_manual.ts` adherenceSignal: the app's own count in snapshot.workout_adherence_4w, never the cadence of logged workouts) | - | - | - | test: `supabase/functions/_shared/captain_manual_adherence_test.ts` |
| `fn:ai-proxy` | the user's age in the coach snapshot (the app computes an age three ways) | - | - | - | OI-692 |
| `fn:ai-proxy` | an unknown protein, carbs or fat in a logged meal, left out of its number (captain manual unknownValues, meals_today rows), `lib/features/ai_coach/services/ai_snapshot_builder.dart` | - | - | - | test: `test/contracts/coach_meals_today_unknown_marker_test.dart` |
| `fn:ai-proxy` | the free day-swap allowance in the coach's routing line | `lib/core/services/day_swap/day_swap_allowance.dart` `DaySwapAllowance.freeLimit` | `supabase/functions/_shared/day_swap_routing.ts` `DAY_SWAP_FREE_FALLBACK_LINE` | - | test: `test/contracts/server_constants_parity_test.dart` |
| `fn:compute-coach-signals` | plateau_risk_score (written NULL, stripped by the app) | - | - | - | OI-606 |
| `fn:consume-day-swap` | how far ahead a week may be swapped (8 weeks on both sides; founder 2026-12-16) | `lib/core/services/day_swap/day_swap_rules.dart` `swapHorizonOf` | `supabase/functions/consume-day-swap/logic.ts` `validateWeekStart` | `supabase/functions/_shared/testdata/day_swap_horizon_fixture.json` | pinned |
| `fn:expiry-reminder` | days left on the subscription, and its words (the Home banner's) | `lib/core/utils/days_until_expiry.dart` `daysUntilExpiryAt` | `supabase/functions/_shared/days_until_expiry.ts` `daysUntilExpiryAt` | `supabase/functions/_shared/testdata/days_until_expiry_fixture.json` | pinned |
| `fn:validate-promo` | the discounted price of a promo code | - | - | - | none: returns the stored discount_pct, a database value; the price is the pinned discountedPaise rule (OI-608) |
| `fn:restore-user-snapshot` | none | - | - | - | none: restores the user's own cloud rows to the device; states no number or rule |
| `tool:regeneratePlanBlock` | none | - | - | - | none: weeks 1-12, days 3-6 and the goals are the app planner's own clamps and choices |
| `tool:scheduleTemplate` | none | - | - | - | none: pairs dates with the app's template planner; its 14-date cap is an input limit the app never shows |
| `tool:switchGoal` | none | - | - | - | none: the goals, labels and the 4-week default come from the app's planner and shared goal labels |
| `tool:generateHotelWorkout` | none | - | - | - | none: days 1-7 bodyweight; the app's hotel planner applies the same clamp |
| `tool:requestCompletionTile` | none | - | - | - | none: asks the app to run its own decideCoachDay and show its own tile; states no number |
| `tool:rescheduleWeek` | none | - | - | - | none: the Monday week and nearest-free-day move are the app planner's own rule |
| `tool:swapExercise` | none | - | - | - | none: the app builds the swap preview; the 200-character reason cap is an input limit only |
| `tool:swapWorkoutDays` | none | - | - | - | none: the same-week rule is the app swap engine's, which re-validates every swap |
| `fn:admin-dashboard-data` | none | - | - | - | none: founder-only dashboard; nothing shown to a user (its price literals are pinned by `test/contracts/server_constants_parity_test.dart`) |
| `fn:admin-verify-payment` | none | - | - | - | none: retired stub that answers 410 to every call |
| `fn:admin-wipe-storage` | none | - | - | - | none: retired stub that answers 410 to every call |
| `fn:ai-proxy-pro` | none | - | - | - | none: deprecated stub that answers 410 and points old installs to ai-proxy |
| `fn:alert-critical-notify` | none | - | - | - | none: founder-ops alert text; no user-facing number or rule |
| `fn:clean-orphan-media` | none | - | - | - | none: storage cleanup of old free-tier chat media; no text states its 30 days |
| `fn:compute-admin-metrics-daily` | none | - | - | - | none: nightly founder metrics snapshot; nothing shown to users |
| `fn:daily-snapshot` | none | - | - | - | none: extracts profile facts from chat into the app's own enums; states no number |
| `fn:delete-account` | none | - | - | - | none: builds the same confirmation token as the app and states no number of its own |
| `fn:founder-digest` | none | - | - | - | none: founder-only Telegram digest (its price literals are pinned by `test/contracts/server_constants_parity_test.dart`) |
| `fn:get-community-review-items` | none | - | - | - | none: reviewer queue listing of submitted rows; states no rule |
| `fn:log-client-error` | none | - | - | - | none: client error telemetry intake; shows the user no number or rule |
| `fn:promote-community-item` | none | - | - | - | none: its approval vote threshold is never shown by the app |
| `fn:re-engagement` | none | - | - | - | none: the message states no number; its silence trigger is never shown |
| `fn:revenuecat-reconcile` | none | - | - | - | none: store reconcile plumbing; nothing shown to a user |
| `fn:revenuecat-webhook` | none | - | - | - | none: store event mirroring; nothing shown to a user |
| `fn:rolling-context` | none | - | - | - | none: nightly summary of coach chat for later prompts; states no number |
| `fn:telegram-admin-bot` | none | - | - | - | none: founder-only bot (its price literals are pinned by `test/contracts/server_constants_parity_test.dart`) |
| `fn:verify-subscription` | none | - | - | - | none: returns the Play display fields the client stores; no number of its own |
| `fn:video-render-trigger` | none | - | - | - | none: queues a render job; no user-visible rule |
| `fn:video-status` | none | - | - | - | none: deprecated stub that answers 410 |
| `fn:ai-media-proxy` | free photo analyses and PRO daily image / video caps | - | - | - | own: `docs/plans/2026-12-01-coach-parity-l4.md` only the server enforces and words these caps; the app shows its reply |
| `fn:ai-media-proxy` | a bottle of water in ml (write-claim prompt) | - | - | - | OI-591 |
| `fn:ai-media-proxy` | workout logging types in the media prompt | - | - | - | OI-604 |
| `fn:assess-body-composition` | once every 30 days | - | - | - | own: `docs/plans/2026-12-01-coach-parity-l4.md` the server alone enforces the interval; the app shows its next_allowed_at |
| `fn:assess-body-composition` | the 30 days in the app's own fallback text in `lib/features/profile/screens/edit_profile_screen.dart` when no next_allowed_at comes back | - | - | - | test: `test/contracts/server_constants_parity_test.dart` |
| `fn:assess-body-composition` | the age, weight, height and gender the estimate is prompted with (the profile's own; an absent one is unknown) | `lib/features/profile/services/body_composition_stats.dart` `bodyCompositionStatsOf` | `supabase/functions/_shared/body_stats_line.ts` `bodyStatsLine` | `supabase/functions/_shared/testdata/body_composition_stats_fixture.json` | pinned |
| `fn:assess-body-composition` | stats sent by an app build older than OI-614 (an invented 70 kg, 170 cm, male, 25 for a profile that lacks them) | - | - | - | own: `docs/plans/coach-one-rule-batch2.md` the server cannot tell an invented value from a stored one; closed by the next app build |
| `fn:compute-coach-signals` | dropout risk and upgrade probability scores | - | - | - | own: `docs/plans/2026-12-01-coach-parity-l4.md` server-only scores read only by re-engagement; the app shows none |
| `fn:create-razorpay-order` | order attempts per hour | - | - | - | own: `docs/plans/2026-12-01-coach-parity-l4.md` the server alone limits orders; the app relays its text |
| `fn:create-razorpay-order` | plan prices in paise (monthly and yearly, and which plan each price means) | `lib/core/constants/app_constants.dart` `AppConstants.monthlyPriceInr` | `supabase/functions/create-razorpay-order/index.ts` `MONTHLY_PAISE` | - | test: `test/contracts/server_constants_parity_test.dart` |
| `fn:create-razorpay-order` | the discounted price of a promo code | `lib/core/utils/promo_price.dart` `discountedPaise` | `supabase/functions/_shared/promo_price.ts` `discountedPaise` | `supabase/functions/_shared/testdata/promo_price_fixture.json` | pinned |
| `fn:razorpay-webhook` | plan prices in paise (monthly and yearly, and which plan each price means) | `lib/core/constants/app_constants.dart` `AppConstants.monthlyPriceInr` | `supabase/functions/razorpay-webhook/index.ts` `MONTHLY_PAISE` | - | test: `test/contracts/server_constants_parity_test.dart` |
| `fn:razorpay-webhook` | plan days (30 monthly, 365 yearly) on the plain path in `supabase/functions/razorpay-webhook/index.ts` | `lib/core/services/payment_end_estimate.dart` `estimatePaidEndDate` | - | - | test: `test/contracts/server_constants_parity_test.dart` |
| `fn:razorpay-webhook` | the discounted price of a promo code | `lib/core/utils/promo_price.dart` `discountedPaise` | `supabase/functions/_shared/promo_price.ts` `discountedPaise` | `supabase/functions/_shared/testdata/promo_price_fixture.json` | pinned |
| `fn:verify-payment` | plan prices in paise (monthly and yearly, and which plan each price means) | `lib/core/constants/app_constants.dart` `AppConstants.monthlyPriceInr` | `supabase/functions/verify-payment/index.ts` `MONTHLY_PAISE` | - | test: `test/contracts/server_constants_parity_test.dart` |
| `fn:verify-payment` | plan days (30 monthly, 365 yearly) on the plain path in `supabase/functions/verify-payment/index.ts` | `lib/core/services/payment_end_estimate.dart` `estimatePaidEndDate` | - | - | test: `test/contracts/server_constants_parity_test.dart` |
| `fn:verify-payment` | the discounted price of a promo code | `lib/core/utils/promo_price.dart` `discountedPaise` | `supabase/functions/_shared/promo_price.ts` `discountedPaise` | `supabase/functions/_shared/testdata/promo_price_fixture.json` | pinned |
| `fn:redeem-referral` | referral PRO days and the signup window | `lib/features/profile/providers/referral_eligibility_provider.dart` `ReferralEligibility.computeDaysRemaining` | `supabase/functions/redeem-referral/index.ts` `DAYS_GRANTED` | - | test: `test/contracts/server_constants_parity_test.dart` |
| `fn:consume-day-swap` | the weekly swap allowance (free 1, PRO 3) | `lib/core/services/day_swap/day_swap_allowance.dart` `DaySwapAllowance.freeLimit` | `supabase/functions/consume-day-swap/index.ts` `FREE_LIMIT` | - | test: `test/contracts/server_constants_parity_test.dart` |
| `fn:revenuecat-sync` | checks per hour | - | - | - | own: `docs/plans/2026-12-01-coach-parity-l4.md` the server alone limits store checks; the app relays its text |
| `fn:future-prediction` | weight, lift and streak forecasts | - | - | - | own: `docs/plans/2026-12-01-coach-parity-l4.md` no reader in the app or the coach today; a reader added later changes this row |
| `fn:weekly-recalc` | detected experience score and the total workouts floor | - | - | - | own: `docs/plans/2026-12-01-coach-parity-l4.md` the score is server-only; the floor counts completed IST days as the app does |
| `fn:proactive-coach-promotion` | sessions logged in the promotion message | - | - | - | own: `docs/plans/2026-12-01-coach-parity-l4.md` it quotes the stored total the app shows; only the cloud copy can lag |
| `fn:proactive-coach-promotion` | rank display names in the promotion message | - | - | - | OI-615 |
| `fn:streak-guardian` | planned exercises left today (the 9 pm partial-day count, `supabase/functions/_shared/partial_day_count.ts`, reached through `loadPartialDays`) | `lib/features/train/services/coach_day_completion.dart` `plannedExerciseLoggedName` | - | `supabase/functions/_shared/testdata/partial_day_count_fixture.json` | test: `test/contracts/partial_day_count_parity_test.dart` |
| `fn:workout-window-closing` | planned exercises left today (the 8 pm partial-day count, `supabase/functions/_shared/partial_day_count.ts`, reached through `loadPartialDays`) | `lib/features/train/services/coach_day_completion.dart` `plannedExerciseLoggedName` | - | `supabase/functions/_shared/testdata/partial_day_count_fixture.json` | test: `test/contracts/partial_day_count_parity_test.dart` |
| `fn:morning-alert` | within 2 kg of the goal weight | - | - | - | OI-607 |
| `fn:streak-guardian` | within 2 kg of the goal weight | - | - | - | OI-607 |
| `fn:morning-alert` | target weight reached (the near-goal line is not sent to a user who has reached the target; asked about the snapshot's profile weight) | `lib/features/onboarding/target_weight_check.dart` `targetReached` | `supabase/functions/_shared/target_reached.ts` `targetReached` | `supabase/functions/_shared/testdata/target_reached_fixture.json` | pinned |
| `fn:streak-guardian` | target weight reached (the near-goal line is not sent to a user who has reached the target; asked about the snapshot's profile weight) | `lib/features/onboarding/target_weight_check.dart` `targetReached` | `supabase/functions/_shared/target_reached.ts` `targetReached` | `supabase/functions/_shared/testdata/target_reached_fixture.json` | pinned |
| `fn:morning-alert` | the newest PR of the 7 days ending yesterday, from the app-built snapshot | - | `supabase/functions/morning-alert/message.ts` `recentPrLine` | - | test: `supabase/functions/morning-alert/index_test.ts` |
| `fn:weekly-report` | stored streak weeks and total workouts in the report prompt | - | - | - | own: `docs/plans/2026-12-01-coach-parity-l4.md` it quotes the stored current_streak_weeks and total_workouts_done the app keeps; only the cloud copy can lag |
