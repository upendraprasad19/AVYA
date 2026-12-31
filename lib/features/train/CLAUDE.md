---
scope: train
parent: ../../../CLAUDE.md
created: 2026-05-18
updated: 2026-12-26
status: active
---

# Train (Active Workout + Templates) — Local Rules

> This file is auto-loaded by Claude Code when working under `lib/features/train/`.
> Root CLAUDE.md (../../../CLAUDE.md) contains process invariants and a pointer index.

## What lives here

`lib/features/train/` owns the 🏋️ Train tab — the active workout flow, phase
plan, week selector (12 weeks / 3 phases), exercise swap, template builder, and
the receipt + edit log sheets that complete the post-workout loop.

Screens:

- `screens/train/screen.dart` — phase plan + week selector + today's workout + completed-day expanded view.
- `screens/active_workout/screen.dart` — live logging UI driven by `logging_type` (see below).
- `template_builder_screen.dart` — user-built workout template (free: 7 at a time, `services/template_limit_gate.dart`; PRO: no limit).
- `screens/phase_roadmap_screen.dart` — 12-week phase roadmap (added Test #2).
- `screens/preview_workout_screen.dart` — locked-week real workout preview (Test #2 / Q7).

Widgets: `workout_receipt_card.dart` (canonical reader for receipts),
`workout_receipt_sheet.dart`, `edit_workout_log_sheet.dart` (single edit
surface — 4 entry points route through it), `warmup_cooldown_section.dart`,
`set_input_row.dart`, `swap_picker_sheet.dart`.

Service layer: `WorkoutWriteService` (single writer for `exlog_*` + `wlog_*`
Hive rows + cloud) + `WorkoutScheduleService` (routes scheduled-workout writes
through the WriteService — APK Test #16.2 / E).

## Rules by topic

The rules of this folder are split: each topic file loads by itself when one of its code files (the `paths:` at its top) is read or edited.
Looking for a concept, or working without that automatic loading: open the file. A NEW code file, or a rule that names one, goes through `test/scripts/rule_topic_files_test.dart`.
A NEW file belongs to no topic yet: read the topic it will belong to BEFORE writing it, its rules for new code included.

| Topic file | Concepts and pitfalls in it |
|---|---|
| `.claude/rules/logs-and-completion.md` | `exercise_logs_read_path`; `workout_completion_status`; `coach_day_completion_rule` (1b, OI-490, `24e630`); `workout_completion_bookkeeping` (OI-379, `0ebfcb`); `hive_field_name_exlog`; "Rogue `exlog_*` key formula on restore" |
| `.claude/rules/receipt-and-edit.md` | `workout_receipt_rendering`; `workout_log_edit_surface`; `edit_log_number_boxes` (number-field 3c-2c, `5c9e1a`); "Receipt shows wrong exercises after a multi-session day"; "Edit log saves but volume / PR doesn't update" |
| `.claude/rules/prs-and-suggestions.md` | `exercise_personal_records`; `device_pr_rule_readers` (OI-538 4e-i-b2a-i, `4e2a1d`); `active_workout_weight_prefill` (OI-353 / OI-173, founder 2026-11-21) |
| `.claude/rules/set-logging.md` | `duration_controller_seeding_leak` (e8f95e); `active_workout_set_logging`; `set_row_number_boxes` (number-field 3c-2a, `e5b1c8` / `7e3d5b` / `b8e4d2`); `finish_duration_boxes` (number-field 3c-2b, `d6c2f4`); `active_workout_finish_panel`; "Warm-up sets counted in completedSets"; "An input controller seeded with a copy-pasted value from an unrelated field" |
| `.claude/rules/active-session.md` | `exercise_coaching_content` (W3.6); `readiness_checkin` (⑥ W2.3); `session_detraining_cut` (⑦b); `active_workout_logged_in_chat` (1c, OI-491); `active_workout_exercise_order`; `active_workout_resume_guard` (`e8f4a1`); `unfinished_workout` (`6f2d9a`); "WarmupCooldownSection RangeError"; "How a set is logged" |
| `.claude/rules/swaps-and-pickers.md` | `exercise_name_unique_in_day` (OI-358, `e6a4d9`); `swap_own_numbers` (OI-762, `e41d80`); `day_swap_engine`; "A hand-pick exercise list hides rows the user's equipment cannot do"; "A chip sheet's search hides a match, or the two chip sheets disagree"; "A list shows a stored word (`bodyweight_reps`, `FULL_BODY`)" |
| `.claude/rules/templates-and-custom.md` | `workout_templates`; `custom_exercises_mutations`; `custom_exercise_default_bounds` (number-field 3c-2d, `9b4f2e`; SoT `train_number_field_bounds`) |
| `.claude/rules/train-screen.md` | `session_set_budget` display (B2, ON since 2026-11-02); `cardio_finisher_shown` (Unit 3C, OI-396, f3c9a6); `scheduled_workouts_mutations`; `week_completion_check`; `past_week_in_place` (train-history-sheet-style); `week_character_display` (was `phase_arc_display`, train-header-b2); "A past Phase week lists only some of its days, or a past group's later weeks have no chip"; "Past completed phases invisible after unlock" |
| `.claude/rules/hold-and-phases.md` | `hold_display_read_path`; `hold_week_identity` (OI-60); `hold_week_materialization` (Unit 3D-b, OI-175, d57); `hold_week_marker` (Unit 3D-b, d80); "A phase label past XII reads "13""; "Phases II and III invisible to free users"; "Phase Unlock card surfaces from Monday of Week 4"; "Graduation Phase 2 preview hardcoded `5 DAYS/WEEK`"; "Graduation unlock logic living in the screen"; "A PRO user paging ahead into a not-yet-generated future PHASE sees a generic empty state"; "A PRO user whose phase EXPIRED sees "Complete Phase III to unlock Phase IV" on the W5 chip (`plan.currentWeek` is clamped to 4)" |
| `.claude/rules/training-facts.md` | The training hour; The usual training weekdays; The chosen training days; Session changes; Sets a week per muscle |

## Single-source-of-truth contracts

### Logging types (drives Active Workout UI)

| logging_type | UI Shows |
|---|---|
| `weight_reps` | Weight (kg) + Reps + Sets |
| `bodyweight_reps` | Reps + Sets (no weight input) |
| `weighted_bodyweight` | Added Weight + Reps + Sets |
| `timed` | Sets + Duration (seconds) + rest timer |
| `cardio` | Duration (decimal min, stored as seconds — `cardioMinutesToSeconds`, OI-389 D2) + Distance (km) |
| `distance` | Distance in whole metres (stored km, OI-760) + load |

## Tests pinning the rules here

- `test/contracts/`: `exercise_logs_read_path_writer_to_reader_test`, `exlog_key_canonical_test`, `exlog_migrator_handles_rogue_shapes_test`, `edit_log_field_normalization_test`, `edit_log_id_injection_test`, `edit_workout_log_sets_field_contract_test`, `exercise_personal_records_writer_to_reader_test`, `custom_exercise_writer_to_reader_test`, `workout_completion_status_writer_to_reader_test`, `workout_templates_writer_to_reader_test`, `duration_seconds_aggregate_populated_test`, `coaching_content_test`, `hold_week_labels_test` (also `phaseRoman`/`isFutureUngeneratedPhase`/`futurePhaseUnlockCopy`), `train_phase_lock_empty_state_test`.
- `test/train/duration_controller_seeding_writer_to_reader_test.dart` (source-grep, presence only) + `test/workout_write_service/aggregate_reflects_cleaned_sets_test.dart` (BEHAVIORAL, canonical `behavioral_test_path` for `duration_controller_seeding_leak`).

## See also

- `lib/shared/repositories/plan_engine/CLAUDE.md` — plan generator V4 + the core-list pool (the only picker since Unit 1B-F).
- `lib/features/home/CLAUDE.md` — Today's Workout Card + receipt entry point.
- `lib/core/services/CLAUDE.md` — `WorkoutWriteService` + sync fan-out.
- `docs/architecture/train-detail.md` — moved-out history, provenance and full test inventory for this file.
- `docs/reference/exercise-library.md` — exercise_library Hive box (movement patterns, suitable_for, equipment_needed).
