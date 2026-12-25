---
paths:
  - "providers/ai_coach_provider.dart"
  - "screens/ai_coach/destructive_intent.dart"
  - "services/coach_injury_profile.dart"
  - "services/regenerate_plan_planner.dart"
  - "services/tool_dispatcher.dart"
  - "widgets/compass_form_sheet.dart"
  - "widgets/diff_preview/diff_day_header.dart"
  - "widgets/diff_preview/goal_targets_preview.dart"
  - "widgets/diff_preview/phase_note.dart"
  - "widgets/diff_preview/regenerate_plan_diff.dart"
  - "widgets/diff_preview/switch_goal_diff.dart"
  - "widgets/log_workout_sheet.dart"
---

# Goal and plan edits by coach

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `coach_switch_goal_writes_targets` (OI-191, diagnose `b5d2e8`) | `_executeSwitchGoal(intent, ref)` captures `HiveUserSession.currentOwnerFullId` FIRST (nothing returns before the existing guards, so their message order stays), runs the plan-window sweep, then ONE `ProfileWriteService.patchProfileWith(..., stillOwner: owned)`: `goalChange(current, ...)` (`lib/features/profile/services/goal_change_patch.dart`, shared with Edit Profile) gives the new goal, the seeded target weight (only when the stored one cannot stand beside the goal) and the whole recomputed target set (only when the goal changed or a target was seeded; an incomplete profile writes goal and seed only), plus the audit stamps (`goal_changed_at`, `goal_changed_via`, `previous_goal`: written by the tool itself, local time and on every call, while `enable_goal_change_stamp` is OFF, the default; with it ON the profile writer stamps `goal_changed_at` in UTC and the tool writes the other two only on a real change of goal, `isGoalChange`: AS1b2, `lib/features/profile/CLAUDE.md`); `oldGoal` / `previous_goal` come from the LOCK-TIME profile. A `false` return (owner changed after the capture) clears the cached plan for the intent and returns a failure, nothing written. Right after the write, on every later outcome (a failed plan regeneration included): `invalidateProfileDerivedSurfaces(ref.invalidate)` and, when the goal or target changed, `PredictionService.refreshAfterProfileChange` (then `predictionProvider`). The success result also carries what the apply wrote beyond the goal (`target_weight_kg` when seeded, `daily_calories`, `protein_grams`) so the coach's next reply can say it. Test seams `ToolDispatcher.debugBeforeSwitchGoalProfileWrite` (after the sweep, before the write) and `PredictionService.debugPredict` (the prediction network call). Residue, stated: an owner flip DURING the sweep's own awaits is pre-existing and unchanged (the lock-time check catches the profile write). | `SwitchGoalDiff` mounts `GoalTargetsPreview` (target weight and daily calories / protein lines, "about" because the apply recomputes under the lock, in the user's unit (`units_metric`); words in `lib/core/copy/goal_change_copy.dart`) from the same `goalChange`. Tests `test/contracts/goal_target_weight_two_doors_behavioral_test.dart`, `test/ai_coach/goal_targets_preview_test.dart`; pins `oi189_plan_end_bound_behavioral_test.dart` (sweep before `patchProfileWith`, owner captured before the sweep), `prediction_refresh_outcome_wiring_test.dart`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| A goal tool's `z.enum` drifts from the `FitnessGoals` SoT | `switchGoal.newGoal` and `regeneratePlanBlock.goal` MUST both list exactly the SELECTABLE goals (`FitnessGoals.selectableTokens`: build_muscle, lose_fat, general_fitness; Unit 3B, d69: `strength` / `recompose` are stored legacy values only). Enforced by `scripts/check_goal_token_exhaustiveness.dart` Check 4 (`serverGoalEnumProblems`: tokens minus `kLegacyReachableOnlyGoalTokens`) + `ai_proxy_goal_enum_parity_test.dart`; the dispatcher guards via `FitnessGoals.isSelectable` BEFORE the cached-plan check, and `SwitchGoalDiff` / `RegeneratePlanDiff` refuse a non-selectable goal before planning, all with `FitnessGoals.notOfferedMessage`; the compass form's chips are the selectable list and its message names the goal by label (`compassSwitchGoalMessage`); both tools' `previewSummary` (shown verbatim on the confirm sheet, bar and card) name the goal through `_shared/tools/plan/goalLabels.ts` (`goalLabel`: Build / Cut / Maintain, pinned against `FitnessGoals.label` by the parity test). | diagnose a4f7e1 + ADR-0015 + 21da5f |

## Tests pinning the rules here

- `test/contracts/ai_proxy_goal_enum_parity_test.dart` (server goal enums == `FitnessGoals` tokens; dispatcher goal-guard symmetry).
