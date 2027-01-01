---
paths:
  - "providers/day_swap_provider.dart"
  - "providers/train_provider.dart"
  - "repositories/workout_repository.dart"
  - "screens/active_workout/exercise_picker_sheet.dart"
  - "screens/active_workout/screen.dart"
  - "screens/active_workout/swap_sheets.dart"
  - "screens/template_builder_screen.dart"
  - "screens/train/week_rows.dart"
  - "services/picker_narrowing.dart"
  - "services/session_length.dart"
  - "services/swap_move_hint.dart"
  - "services/training_days_mover.dart"
  - "widgets/day_swap_allowance_line.dart"
  - "widgets/day_swap_drag_wrapper.dart"
  - "widgets/day_swap_row_trailing.dart"
  - "widgets/move_day_sheet.dart"
  - "widgets/exercise_swap_sheet.dart"
  - "widgets/picker_others_heading.dart"
  - "widgets/swap_confirm_sheet.dart"
  - "widgets/swap_picker_sheet.dart"
---

# Day swaps, exercise swaps and pickers, one name once per day

## Single-source-of-truth contracts

| Concept | Writer | Reader |
|---|---|---|
| `exercise_name_unique_in_day` (OI-358, `e6a4d9`) | **One name once per day**, by `exerciseNameKey` (`lib/core/utils/exercise_name_identity.dart`, the normalisation `exlogKey` hashes). `addExercise` / `swapExercise` return `SessionExerciseChange`, and every call site branches on it; `swapExerciseInDay`, `createTemplate` (on the RESOLVED names since OI-538 3d-ii: two names of one exercise are one name) and the builder refuse; `startWorkout`, `assignTemplateToDate` and the builder's load keep the first for rows that are already duplicated (restore, an old template). A nameless row is never dropped. | The name-keyed `_exerciseKeys` (`screen.dart`) and `exlogKey`. Pickers take `takenNames` and grey a row, never hide it; the writers are the real guard. A NEW door into a day's list goes through this rule. |
| `swap_own_numbers` (OI-762, `e41d80`) | **A swap keeps the slot's reps only while a planned "10" means the same for both exercises** (`SwapService.sameMeasure`: reps, a run's minutes, a hold's seconds, metres or km; a timed set over two minutes is no hold); else reps, rest and no weight come with the new exercise (`SwapService.ownPrescription`). The SETS stay the plan's, but a run (`SwapService.isRun`: minutes or km) and a timed exercise the library plans as one set without rest are one set, and what follows a run takes its own. One rule, three doors: `SwapService.swapExerciseInDay` (coach, injury swaps; the rest of an exercise counted in reps by OI-456), `SwapExerciseData.inSlotOf` (the picker in a session) and `createdInSlotOf` (a new exercise made there). A re-opened chat slot hands its planned set count over, but not between a run and anything else; `sessionSetsOf` counts a swapped slot's fewer rows as its plan | 45 seconds of a plank became 45 push-ups, four sets of a press four runs. A field copied from the outgoing row is a question: does it mean the same for the incoming one? (type, rest, sets and reps were each found one by one.) Test `test/contracts/swap_brings_its_own_numbers_behavioral_test.dart` |
| `day_swap_engine` | **`SwapService.swapDays` (`lib/core/services/swap_service.dart`) is the ONE entry point** (Train drag, ⇅ picker, Home long-press, coach `swapWorkoutDays`); every check re-runs at CONFIRM inside `WorkoutWriteService.swapScheduledDays`'s two-date lock. Counted (`DaySwapAllowance.recordSwap`) only after the write succeeds. Kill switch `disable_day_swap_train_ui` hides NEW-swap affordances on Train only. OI-348 P3: a missed past day pairs ONLY with today's rest day; the picker and the drag target both go through `DaySwapRules.pairLock`; a locked picker SOURCE shows `DaySwapCopy.sourceLockedLine` and no rows (switch `disable_missed_day_rescue`; test `missed_day_rescue_test.dart`, `swap_picker_rescue_test.dart`). SoT rows `day_swap_engine`, `day_swap_allowance`, `schedule_arrangement_stamp`: `lib/core/services/CLAUDE.md`. | `day_swap_provider.dart`, `week_rows.dart`, `SwapPickerSheet` / `SwapConfirmSheet`. |

## Common pitfalls

| Pitfall | How to avoid | Source |
|---|---|---|
| A hand-pick exercise list hides rows the user's equipment cannot do | A user adding or swapping BY HAND can pick any exercise (founder 2026-11-28): equipment only ORDERS the list. A hand-pick list goes through `PickerRows.arrange` (`lib/shared/repositories/picker_rows.dart`: their equipment first, one row per name), never `canPerform` / `canOfferInPicker`. What the APP picks still filters (generator, warm-up, finisher, `InjurySwapPlanner`); the swap write itself has no equipment check. Duplicate names stay refused. | 81a2dd, `custom_picker_capability_wiring_test.dart` plus one widget test per list |
| A chip sheet's search hides a match, or the two chip sheets disagree | The swap sheet and the add sheet narrow through ONE rule, `narrowPickerRows` (`services/picker_narrowing.dart`). Without a search the chip is a filter. WITH one it only decides the order: its matches first (`shown`), then every other match (`others`) under the one `PickerOthersHeading` (`IN OTHER CATEGORIES`): the app picks the swap sheet's chip itself, so what it hides reads as "not in the app" (O16, `c3a7e9`; the count line `N MORE … · SHOW ALL` of 2026-12-10 was not noticed). A query of only spaces is no search (`isPickerSearch`). The swap sheet's own exercises ignore the chip. No heading over nothing. The template builder and the coach swap sheet have no chips and keep their own search. | founder 2026-12-31, `test/widgets/picker_chip_narrows_search_test.dart`, `test/features/train/picker_narrowing_test.dart`, `exercise_name_unique_screen_test.dart` (add sheet) |
| A list shows a stored word (`bodyweight_reps`, `FULL_BODY`) | A stored category, logging type, level or equipment tier is never drawn: `plainWord`, `loggingTypeWord`, `joinWords`, `newExerciseWords` (`lib/core/utils/exercise_words.dart`), tiers `EquipmentVocab.tierLabels`. One set of words for the pickers, the builder, the own-exercise sheet, the review list and the coach's card. Draw only: what is stored, filtered or compared stays the stored word. | O19, `a4f1c6`, `test/core/exercise_words_test.dart` (with a scan of `lib/features`) |
