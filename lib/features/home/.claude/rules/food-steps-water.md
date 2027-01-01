---
paths:
  - "providers/home_provider.dart"
  - "screens/home_screen.dart"
  - "widgets/health_reconnect_slot.dart"
  - "widgets/nutrition_ring.dart"
  - "widgets/recent_food_logs.dart"
  - "widgets/today_workout_card.dart"
  - "widgets/water_quick_sheet.dart"
---

# Food, macros, steps and water on Home

## Home Screen Layout (Priority Order)

**Today's Workout Card — macro column (FUEL / PROTEIN / STEPS, `_MacroColumn` / `_MacroRow`, 2026-12-09, mockup `docs/mockups/2026-12-09-home-macro-column-v1.html`):** every number ends on ONE right edge (label `Expanded(flex 5)` + number `Expanded(flex 6)`, both `FittedBox` scale-down: a loose `Flexible` slot left slack and packed the number left; no `LayoutBuilder`, the card sits under `IntrinsicHeight`), the protein target has NO unit (`35/140`), bars are 6 px on the `line2` track, the FUEL bar alone turns `AppColors.warn` past its target (never red; protein past target stays gold), and the FUEL and PROTEIN rows (each an `Expanded` third, `InkWell`) call `onNutritionTap` (Home passes `context.go('/nutrition')`, the Meals quick action's route). The STEPS row calls `onStepsTap`: Home passes `showHealthSyncSheet(context)` (`lib/features/profile/widgets/health_sync_sheet.dart`, the SAME sheet as Profile's "Health Sync" row; it goes through the app's `ProviderContainer`, never a widget `ref`). All three Home call sites wire both taps (pinned). Each row is ONE semantics node (`Semantics` with `excludeSemantics`, as the DONE pill): a spoken label (`Fuel, 545 of 2123 kilocalories`), a button flag and a hint (`Opens Nutrition` / `Opens health sync settings`) only when it has a callback; the drawn glyph and `545/2123` are not read. Tests `test/widgets/today_workout_card_macro_column_test.dart`, `test/widgets/health_sync_sheet_open_test.dart`.

## Single-source-of-truth contracts

| Concept | Writer | Reader (this dir) |
|---|---|---|
| `nutrition_recent_logs_name` | `nutrition_write_service.logMeal` (name lives in `items[].name`, never top-level) | `home_provider` RecentFoodLogEntry → `NutritionReadService.deriveMealDisplayName` (shared SoT — was reading non-existent top-level `food_name`/`meal_name`/`name` → "Unknown"; Obs 2 8b3d4e). Home recent-logs date key = `istDateStr` (was device-local). |
| `diet_strategy_targets` on Home (2026-11-25, diagnose `c2a4e8`) | the stored target pack (`ProfileWriteService`) | `NutritionSummaryNotifier.build` calls `resolveNutritionTargets` (`lib/core/utils/nutrition_targets_resolver.dart`), the same resolver the Nutrition tab uses: stored pack, else recompute, else 2400 / 184 / 280 / 80. Home has NO fallback numbers of its own any more (it used 2000 / 120 / 250 / 65) and no one-day override read. Test `test/contracts/weekly_nutrition_follows_target_change_behavioral_test.dart`. |
| Home's numbers the coach repeats (OI-538 Landing 3b, c7d4e2) | none: rules over stored rows | Each rule is ONE pure function that the provider and the coach snapshot both call: freezes `shownStreakFreezes` / `streakFreezeCap` (`lib/core/utils/streak_freezes.dart`; also the Profile record and the freeze writer's cap), steps `todayStepsOf` (`today_steps.dart`; the legacy `steps_today` key is not read; the Profile tile reads the same row through `todayStepLogOf`, null = "no data"; `stepsAreKnown`: while the sync is off a 0 is no count, so Home says CONNECT and `today_steps` is null, OI-776), the week `stripWeek` (`calendar_day_status.dart`; `CalendarWeekNotifier` maps it to cells), the streak `currentStreak()`, targets `resolveNutritionTargets`. Never inline one of these again in a provider. Test `test/contracts/coach_snapshot_numbers_behavioral_test.dart`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| The STEPS row while the sync is off | It said "0/10k". `stepsTileNote` (`widgets/today_workout_card.dart`): CONNECT while it is off and there is no count (`stepsAreKnown`, which the coach's `today_steps` follows too: null, not 0), APP ONLY in a browser. Home also carries `HealthReconnectSlot` (rule: Profile, `health-notifications.md`). | OI-776, `c96907` |
| Steps/sleep showing stale data | Filter health data by BOTH date AND type (`step_log`, `sleep_log`). Legacy `steps_today` guarded by `stepsToday == null && steps_date == todayStr`. Chat-logged sleep read from `sleep_logs` list as fallback. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
