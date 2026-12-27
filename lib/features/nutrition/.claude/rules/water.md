---
paths:
  - "providers/nutrition_history_provider.dart"
  - "providers/nutrition_provider.dart"
  - "screens/nutrition_screen.dart"
  - "services/water_day.dart"
  - "widgets/hydration_card.dart"
  - "widgets/hydration_ring_painter.dart"
  - "widgets/hydration_sheet.dart"
  - "widgets/water_day_line.dart"
  - "widgets/water_tracker.dart"
---

# Water

## What lives here

- `hydration_card.dart` — the water bar, one `WardGlassGrid` glass for each 375 ml of the day's target, and `water_day_line.dart` (why today's target is what it is).

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `water_logs` | `health_write_service.dart` `setWaterMl` (audit-fixwave F12 — was mis-named `logWater`, now deleted) | `hydration_card.dart` `WardGlassGrid`. |
| `water_target` | `water_target_service.dart` (worked out at read time from the profile; the user's own number in `userBox['water_target_override_ml']`) | `waterNumbersProvider` (a rest day's number and the own one; watches the three profile fields the rule reads and the restore tick, c8e4f1) -> `waterTodayProvider` (plus 500 ml when Home's week strip draws today as a training day, `services/water_day.dart`, plus `waterStepsProvider`: 250 or 500 ml for a day of many steps, which moves at a border and not with every step, AS8a) -> `waterTargetProvider`. The rule is the founder's of 2026-12-23 (SoT `water_target`); the job words are `lightly_active` / `very_active_job` (c1f7a3); "is today's water done" is ONE rule, `waterGoalMetProvider` (intake >= target), read by the Home water quick action and the Profile daily-goals dot (d2f7b8: the Profile dot used a fixed 3000 ml). |

## Tests pinning the rules here

- `test/contracts/water_logs_writer_to_reader_test.dart`
