---
paths:
  - "cardio_finisher.dart"
  - "finisher_safety.dart"
  - "finisher_show_context.dart"
  - "models.dart"
  - "plan_engine_flags.dart"
  - "plan_generator.dart"
  - "session_budget.dart"
  - "warmup_cooldown.dart"
---

# Cardio finisher and warmup / cooldown

## V4 Pipeline (MuscleSlot Architecture)

7. **Cardio Finisher** → (D) goal-aware default when no `cardioPreference` (`CardioFinisher._defaultForGoal`); kill-switch `disable_cardio_goal_default` (default ON); SoT `cardio_goal_default`; test `cardio_goal_default_test.dart`. **Unit 3C (OI-396, f3c9a6):** `CardioFinisher.plan` decides the finisher BEFORE sizing (d56; the `hasGymOverride` block sits before it, d75): any injury -> only Stationary Bike Sprints with gym cardio, none without (d74); under 60 resolved minutes the 4-minute mini HIIT (d76); the HIIT stores its 60 s round rest. Its `secondsByDay` goes into `SessionBudgetContext.finisherSecondsByDay`, so the allocator takes the finisher's time from those days only (d61); `attach(plan:)` copies it. No kill switch: `disable_cardio_finisher_shown` and its OFF paths were deleted by generator-killswitch-3a3c (OI-516, 2026-11-17); `CardioFinisher.debugReserve = false` is a TEST seam (the finisher built, its time not reserved) for gates that measure another unit. SoT `cardio_finisher_shown`.
8. **Warmup/Cooldown** → also auto-injects for custom templates. (D) Injury-filtered: `WarmupCooldownSelector.attach(injuries:)` DROPS a contraindicated move (drop-not-substitute, non-empty floor); kill-switch `disable_warmup_injury_filter`; sole proof `warmup_injury_filter_behavioral_test.dart`; SoT `exercise_injury_tags`. A day planned BEFORE the injury keeps its stored moves: every reader of a stored `warmup` / `cooldown` goes through `WarmupCooldownSelector.shownDay(row, FinisherShowContextReader.read().injuries)`, which leaves out the same moves (OI-770, `5e8c31`; SoT `warmup_shown_after_injury`). WU-2 gym-cardio gate: `generateV4` passes a flag-gated `hasGymEquipmentOverride` (effective, exclusion-subtracted equipment) to BOTH `WarmupCooldownSelector.attach` and `CardioFinisher.attach`; rides `disable_equipment_exclusions` (DEFAULT ON since 2026-08-05, LIVE); sole proof `wu2_gym_cardio_gate_behavioral_test.dart`. ⚠ `Phase.toMap` serializes days TWICE (`workouts` + `week_plans[].workout_days[]`) — plan-diff/byte-identical tests must handle BOTH.
