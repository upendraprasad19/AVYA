---
paths:
  - "providers/train_provider.dart"
  - "screens/active_workout/coaching_content_panel.dart"
  - "screens/active_workout/exercise_card.dart"
  - "screens/active_workout/exercise_media_viewer.dart"
  - "screens/active_workout/finish_dialog.dart"
  - "screens/active_workout/screen.dart"
  - "screens/active_workout/warmup_cooldown_section.dart"
  - "screens/train/hero_cards.dart"
  - "screens/train/planned_expansion.dart"
  - "screens/train/screen.dart"
  - "services/active_workout_persistence.dart"
  - "services/chat_logged_exercises.dart"
  - "services/exercise_move_logic.dart"
  - "services/log_exercise_logic.dart"
  - "services/move_mode_controller.dart"
  - "services/session_length.dart"
  - "services/start_today_workout.dart"
  - "services/superset_persist_logic.dart"
  - "services/swap_move_hint.dart"
  - "services/unfinished_workout_codec.dart"
  - "widgets/readiness_sheet.dart"
  - "widgets/today_workout_card.dart"
---

# The active workout session: readiness, detraining, chat-logged sets, order, resume guard

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `exercise_coaching_content` (W3.6) | **Read-only display** — seeded library (`exerciseBox`) carries `coaching_cues`/`common_mistakes` (arrays), `breathing_cue`, `warmup_protocol`. `ExerciseRepository.getByExactName(name)` fetches by EXACT name (NOT substring `search`), then falls back to `name_aliases` (an exact name always wins; v12 46fc99). | ONE parser, `exerciseCuesOf` (`lib/shared/widgets/exercise_plate/exercise_cues.dart`: `;` split of cues, numeric-breathing guard, `toString()` for list items, never a hard cast), for THREE readers: `CoachingContentPanel` (collapsed-by-default "FORM & CUES", only on a row WITHOUT an animation), the plate sheet and the logging viewer (a row WITH an animation shows the four sections there, D4). The panel and the viewer resolve once in `initState`, never in `build()` (they rebuild ~1×/sec); the sheet resolves in its own `build` (not under the timer). Null map → nothing. FREE. **Server reader (OI-538 Landing 4e-iii, `server_form_cues_rule`):** the coach's `getFormCues` finds the row the same way (exact name, else an alias; no partial match) and parses it through `_shared/exercise_cues.ts`, the port of `exerciseCuesOf` (one fixture, `server_exercise_cues_parity_test.dart`). |
| `readiness_checkin` (⑥ W2.3) | **LIVE** (kill-switch `disable_readiness`). `readiness_sheet.dart` resolves sleep via `HealthReadService.sleepHoursForDate` → `sleepAxisFromHours` (>6.5h→0, 4.5-6.5→1, <4.5→2); null → ask, with a nudge that calls `syncSleepOnly()`, **never `syncToHive()`** (steps+weight dialog). | `train_provider.startWorkout`: RED drops ONE isolation set (`_applyReadinessSetDrop`) and cuts compound PREFILL (`_readinessLoadFactor`) via `effectiveLoadFactor` — SHARED with ⑦b, never delete. Feeds `deload_evaluator`. Behavioral: `readiness_checkin_behavioral_test.dart`, `readiness_sleep_axis_test.dart`. |
| `session_detraining_cut` (⑦b) | **Session-only. LIVE** (`disable_session_detraining_cut`). `startWorkout` sets `sessionDetrainingFactor = detrainingFactorForGap(...)`, **threaded through `copyWith`** (else the 1×/sec timer reverts it). Bands shared with ⑦a in `lib/core/utils/detraining.dart`. | `exercise_card._initControllers` scales ONLY the last-logged-weight prefill (never the ⑦a-decayed prescribed weight); `screen.dart` resume banner when `factor < 1.0`. Behavioral: `session_detraining_cut_test.dart`. |
| `active_workout_logged_in_chat` (1c, OI-491) | **Session-only snapshot.** `startWorkout` fills `ActiveWorkoutData.loggedInChat` (flag-gated, `resolveSessionDate`, outer + per-row guards; `services/chat_logged_exercises.dart`, accept `isChatLoggedRow` = `coach_logged` or `source == ai_coach`) plus ONE introduced-name read in `swapExercise` / `addExercise`; `reopenChatLogged` / `keepChatLogged` (shared `hasCheckedRow`). The coach's sets never enter `checkedSets`, so FINISH saves only new rows. | `isExerciseDone` (chat-done first), `workingSetCounts` (`coachCount` both sides), `finishGuard`, `finishBlockedLine`, the card (LOGGED IN CHAT, KEEP AS LOGGED). Detail `docs/architecture/train-detail.md`. Tests `active_workout_logged_in_chat_behavioral_test.dart`, `log_exercise_card_logged_in_chat_test.dart`. |
| `active_workout_exercise_order` | **Session-only** (the stored `schedule_<date>` order never changes). ⇅ on the card header → `MoveModeController` (`services/move_mode_controller.dart`, screen-owned) → pure `moveExerciseInSession` (`services/exercise_move_logic.dart`: slide, then remap EVERY index-keyed field: `checkedSets`, `warmUpSets`, `setInputValues`, `suggestedInputs`) → the ONE writer `ActiveWorkoutNotifier.applyExerciseMove` (refuses while `_completing`/saved/complete, or a result not computed from the CURRENT state, `basedOn`; clears superset-grouping mode). UNDO = the inverse with `requireMovable: false`, and leaves move mode. A new index-keyed field MUST join the remap. Superset groups persist by IDENTITY (`superset_persist_logic.dart`); `swapExercise` keeps the slot's group. | `exercise_card.dart` (role-routed header taps), `screen.dart`. Behavioral: `active_workout_exercise_order_behavioral_test.dart`, `active_workout_superset_persist_behavioral_test.dart`, `move_mode_controller_behavioral_test.dart`, `test/features/train/swap_move_*_test.dart`. |
| `unfinished_workout` (`6f2d9a`) | **On the phone, never history.** The notifier's `state` setter writes the whole session to `UnfinishedWorkoutStore` on every change (typing: next tick; not during a save). `build()` / `restoreDraft()` bring it back PAUSED; the workout screen calls `ensureRunning()`. Saved under the day it STARTED. After midnight it lives 3 h from the last LOG (`dropIfOver`, called by LOG, COMPLETE and `DayRolloverObserver.checkUnfinishedWorkout`). A new session field goes in `unfinished_workout_codec.dart`. | Home's `UnfinishedWorkoutSlot`; RESUME labels ask `isSessionOf(day)`; the streak side: core `streak-rank-phase.md`. Tests `unfinished_workout_{session,hold}_behavioral_test.dart`, `unfinished_workout_slot_test.dart`. |
| `active_workout_resume_guard` (`e8f4a1`) | **Session-only.** `ActiveWorkoutData.hasInProgressSession` (derived getter) gates the ONE writer every START button shares, `ActiveWorkoutNotifier.startWorkout` (unconditional reset). `beginWorkoutWithReadiness` awaits `showResumeOrDiscardGuard`: RESUME leaves the session; DISCARD runs `cancelWorkout()` (removes the stored workout, releasing a held day), `ActiveWorkoutPersistence.clearState()`, then `startWorkout()`. | `hero_cards.dart`, `planned_expansion.dart`, `today_workout_card.dart` (label → `RESUME`), and Home's calendar day sheet (`day_detail_sheet.dart`, through `home_screen._startTodayWorkout`; 7c3e91). Every file that spells a START/RESUME label is listed in `test/contracts/start_button_inventory_test.dart`: a new START button goes in that inventory with its route. Behavioral: `active_workout_resume_guard_behavioral_test.dart`, `day_detail_sheet_start_behavioral_test.dart`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| WarmupCooldownSection RangeError | `didUpdateWidget` resets `_checked` list when `widget.exercises.length` changes. Always guard list length on rebuild. | (relocated 2026-05-18 — see docs/diagnoses/INDEX.md, a local build: CLAUDE.md §4.1.5) |

- **How a set is logged (first month 4):** in a new account's first week (`inFirstWeek`) the first-use box "On every exercise" gets the line `FirstWeekCopy.howToLog` (only with the LOG button), and after it "How this works" opens the box again. Everybody else sees the box as before, once. Test `test/features/train/first_week_help_test.dart`.
