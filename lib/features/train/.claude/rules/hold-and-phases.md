---
paths:
  - "providers/phase_build_running_provider.dart"
  - "providers/preview_plan_provider.dart"
  - "providers/train_provider.dart"
  - "screens/graduation_screen.dart"
  - "screens/phase_roadmap_screen.dart"
  - "screens/preview_workout_screen.dart"
  - "screens/train/empty_states.dart"
  - "screens/train/phase_unlock_card.dart"
  - "screens/train/plan_header.dart"
  - "screens/train/screen.dart"
  - "widgets/advance_choice_sheet.dart"
  - "widgets/hold_chip_group.dart"
  - "widgets/hold_roadmap_strip.dart"
  - "widgets/keep_training_phase1_action.dart"
  - "widgets/phase2_preview_card.dart"
  - "widgets/phase_generating_card.dart"
  - "widgets/plan_expired_card.dart"
  - "widgets/week_selector.dart"
---

# Hold weeks, phases, locked weeks and graduation

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `hold_display_read_path` | Display half of the free-tier hold (writer `holdWeek()` stamps `is_hold` + `hold_ordinal`). `WorkoutScheduleReadService.holdWeeks()` / `holdOrdinalForDate()` / `holdWeekSessionProgress()` + pure `isDeloadHold(n) = n % 4 == 0` (never persisted). | `holdStatusProvider` is the **single branch point** (`HoldStatusData.empty` for a user with no covered hold; always on since Unit 3D-b, OI-175: the `enable_hold_weeks` flag and `redoWeek4` are deleted). A hold row counts only while `plan_start <= date <= plan_end` (the covered rule). ⚠ **Hold chips must NEVER drive `selectedWeekProvider`** (hold rows are `week = 4 + ordinal`; `CurrentPlanData.weeks` stops at 4). Behavioral: `hold_display_read_path_test.dart`. |
| `hold_week_identity` (OI-60) | `WorkoutScheduleReadService.weekIdentity()` → `WeekIdentity` = `weekInPhase` **XOR** `holdOrdinal` (never a projected `4 + ordinal`, `c9f4a2`); `getCurrentWeekNumber()` clamps to `[1,4]`. `activeHoldWeeks()` / `activeHoldOrdinalFor()` are the production entry points (no gate since Unit 3D-b). | `weekIdentityProvider` (widgets; must `ref.watch`, never call the singleton from `build()`); labels via pure formatters in `lib/core/utils/hold_week_labels.dart`. Do NOT branch inputs where the clamped 4 is HONEST (journey `/4` bar, roadmap %). Behavioral: `hold_week_identity_behavioral_test.dart`. |
| `hold_week_materialization` (Unit 3D-b, OI-175, d57) | `WorkoutScheduleWriteService.holdWeek()` → `HoldWeekOutcome {written, alreadyHolding, inFlight, noPlan, failed}`: the double-tap guard (a covered hold dated this week or later), orphan rows of an earlier crash in the gap deleted (planned) or un-stamped (completed), a completed target row kept with the three hold stamps, a failed row write stops before `plan_end` moves and puts every touched row back (`_rollBackHoldRows`: raw `is_hold` readers skip the covered rule; the cloud half of a delete is OI-174); ONE plan push, only on `written`. `runFreeTierRepeatWrite` is the ONE write both callers share. | `PlanExpiredCard._handleHoldWeek` (one snackbar per outcome; `phase_1_cycle_repeat_started` only on `written`) and `keepTrainingPhase1` (graduation; on `written` invalidates `currentPlanProvider` / `selectedWeekProvider` / `todayWorkoutProvider` through the container captured before the await). Tests `hold_week_d57_behavioral_test.dart`, `test/features/train/hold_week_callers_test.dart`. |
| `hold_week_marker` (Unit 3D-b, d80) | `SelectedWeekNotifier` (`SelectedWeek {week, picked}`; `select` sets picked; every invalidation resets it) | `weekChipLit` (`week_selector.dart`): during a hold the default W chip is NOT gold (only today's H chip is); a picked W chip is. The current phase's group only; `_WeekChip.isLit` drives the date sub-label too. The card word stays the row's copied stamp (H1-H3 Peak, H4 Deload, a lifted deload Baseline). Test `test/features/train/week_selector_hold_marker_test.dart`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| A phase label past XII reads "13" | Phases do not stop at XII. Every numeral goes through `phaseRoman` -> `toRoman` (`lib/core/utils/roman_numeral.dart`); `_phaseRoman` / `_roman` are delegates kept by name; no other numeral table under `lib/`. Paywall token for the phase doors: `PaywallSheet.phaseProgressionFeature`. | a2f144, `phase_roman_single_source_test.dart` |
| Phases II and III invisible to free users | Week selector spans 12 weeks (3 phases), PHASE I / II (PRO) / III (PRO) headers, lock glyph on weeks 5–12 for free users; tapping a locked week → `/train/preview?phase=II&week=5&day=1` (`previewPlanProvider` → `PlanGenerator.instance.generateV4()` with the user's real profile). Free users see UPGRADE TO PRO + cross-link to `/train/roadmap`. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |
| Phase Unlock card surfaces from Monday of Week 4 | Gate is `plan.currentWeek != 4 \|\| DateTime.now().weekday < DateTime.thursday` — surfaces from Thursday of Phase Week 4 (LOCAL weekday, not IST). COPY gate stays on `completionRate >= AppConstants.phaseUnlockCompletionRate`. | `test/contracts/phase_unlock_card_thursday_gate_test.dart` |
| Graduation Phase 2 preview hardcoded `5 DAYS/WEEK` | `Phase2PreviewCard` dry-runs `PlanGenerator.instance.generateV4` with the real profile (pure; failure emits `graduation_phase2_preview_failed`). | `test/contracts/graduation_phase2_preview_dynamic_test.dart` |
| Graduation unlock logic living in the screen | The generate + `commitPhaseAdvance` + repeat-nudge block is **`runGraduationPhaseAdvance` in `lib/shared/services/pro_phase_advance.dart`**; the screen is UI only (pre-lock abort and `ref.invalidate(phaseRepeatNudgeProvider)` stay there). Returns a 4-case outcome enum. | `test/contracts/pro_phase_advance_behavioral_test.dart` |
| A PRO user paging ahead into a not-yet-generated future PHASE sees a generic empty state | `isFutureUngeneratedPhase` + `futurePhaseUnlockCopy` (`lib/core/utils/hold_week_labels.dart`) in `empty_states.dart`'s `_buildEmptyWeek`. Diagnose `c4f9a1`. | `hold_week_labels_test.dart`, `train_phase_lock_empty_state_test.dart` |
| A PRO user whose phase EXPIRED sees "Complete Phase III to unlock Phase IV" on the W5 chip (`plan.currentWeek` is clamped to 4) | `showsTrainHeroSlot` shows `PhaseGeneratingCard` on any chip when PRO + `isPhaseExpired()`; `emptyWeekUnlockCopy` returns null for them. The build itself is `ensureProPhaseAfterRestore` (`lib/core/services/CLAUDE.md`). Diagnose `d9b3e7`. While that build runs the card has a `preparing:` state (nothing to tap); only HOME passes it, from `phaseBuildRunningProvider` (OI-646, `lib/features/home/CLAUDE.md`); Train does not read the signal yet (OI-647). | `hold_week_labels_test.dart`, `pro_phase_ensure_current_behavioral_test.dart` |
