# Plain words for an exercise's category, type and level (O19)

Founder, 2026-12-31: "Ok" to plain words in the exercise lists ("Push · Reps only · Beginner", "Full body"). Tier M (nine files, two of the coach). No server, no database, one web build. Execution: inline, this worktree.

## 1. Today

Stored words stand on the screen as they are stored.

| Where | Reads today |
|---|---|
| Swap sheet, library row (`exercise_swap_sheet.dart` `_buildDetail`) | `push · bodyweight_reps · beginner` |
| Swap sheet, own row (same file) | `Custom · Push · weight_reps`; without a category `Custom ·  · weight_reps` |
| Add sheet, badge (`active_workout/exercise_picker_sheet.dart`) | `FULL_BODY` (a chip draws capitals) |
| Template builder, picker row (`template_builder_screen.dart` `_formatType`) | `push · WEIGHT REPS` |
| Template builder, card (`widgets/exercise_card.dart` `_formatLoggingType`) | chips `FULL_BODY`, `BODYWEIGHT REPS` |
| Community submissions, admin list (`submissions_screen.dart`) | `Push · weight_reps`; without a type `Push · ?` |
| Coach card for a new exercise (`tool_confirm_card.dart`) | `push · full_gym` |
| Coach line after the tap (`intent_terminal_pill.dart` `textFor`, the server's `previewSummary`) | `Applied: Create custom exercise: X (push, full_gym)` |
| Own-exercise sheet, type list (`create_custom_exercise_sheet.dart` `_loggingTypes`) | `Weight + Reps`, `Bodyweight Reps`, `Timed`, `Cardio`: the only plain words, a second set |
| Own-exercise sheet, EDIT of an exercise the coach made | the category box is EMPTY: the coach stores `pull`, the list holds `Pull` (and has no `calisthenics`, `indian_traditional`, `weighted_bodyweight`, `distance`); a debug build throws |

## 2. New

One pure file `lib/core/utils/exercise_words.dart`:

- `plainWord(Object? stored)`: trimmed, `_` to a space, first letter a capital, the rest as stored: `full_body` → `Full body`, `full_gym` → `Full gym`; null or empty → ''. `warmup` → `Warm-up`, `cooldown` → `Cool-down`.
- `loggingTypeWord(Object? stored)`: `weight_reps` → `Weight + reps`, `bodyweight_reps` and `reps_only` → `Reps only`, `weighted_bodyweight` → `Reps + added weight`, `timed` → `Timed`, `cardio` → `Time + distance`, `distance` → `Distance + weight`; null, empty → ''; anything else `plainWord`.
- `joinWords(List<String>)`: the non-empty ones with ` · ` between.
- `newExerciseWords(Map payload)`: `Pull · Full Gym`, for the coach card and its line.
- `EquipmentVocab.tierLabels`: Edit Profile's four words (`Bodyweight Only`, `Home Dumbbells`, `Basic Gym`, `Full Gym`) move there from `_equipmentOptions` of `edit_profile_screen.dart`, which then points at it. Onboarding's own shorter words stay.
- `withStored(List<String> items, String stored)`: the list of a dropdown with the stored value in it: in the place of the item it equals ignoring case, else added at the end. The sheet keeps the stored value as it is, so an unchanged save writes what was there.

Every place of the table uses them. The line after the tap is rebuilt on the phone from the payload for `create_custom_exercise` alone (`Create custom exercise: X (Pull · Full Gym)`); the server text is unchanged, and so is the coach's own record of the action (`coach_action_log`, read by the model, not drawn). The swap sheet's missing type stays `weight_reps` (its rule today). The admin list keeps `Exercise` for a missing category and leaves a missing type out. The own-exercise sheet shows `loggingTypeWord` of its four types, so the list and the sheet say the same.

Left alone, said on purpose: the filter chips (already plain, and compared as filter values), `ExerciseDisplay` (says "Back" for pull, its own rule), `Timed` (the box beside it says SEC), and capitals in every chip (`FULL BODY`).

Only what is drawn changes: no stored value, no filter, no search, no `SwapExerciseData.detail` reader (nobody reads it; it gets the new line).

## 3. Tests

- New `test/core/exercise_words_test.dart`: every category, type and level of the real library asset and every type of `kLoggingTypes`-like lists gives a word without `_` and with a capital; the table above; empty and unknown.
- Swap sheet, add sheet, template picker and card, submissions, coach card: the real widget shows the plain words, and no text on it holds `_` (extended existing tests).
- A scan of `lib/features`: no `replaceAll('_', ' ')` and no `['logging_type']` / `['category']` inside a string interpolation, outside the helper (named exceptions with a reason). It cannot see a local variable; the widget tests cover those doors.
- Edit of a coach-made exercise: the real sheet opened on `pull` / `weighted_bodyweight` shows `Pull` and `Reps + added weight`, and an unchanged SAVE keeps both stored values.
- The pill: `Applied: Create custom exercise: X (Pull · Full Gym)`; another tool's line word for word as before.
- `custom_exercise_sheet_bounds_test.dart:195` taps `Weight + Reps`: new words.
- Narrow (320 dp, scale 2.0, real fonts): a swap row with `Full body · Distance + weight · Intermediate`.
- Breaks: each door put back once.

## 4. Docs

Rule row in `swaps-and-pickers.md` (a stored word is never drawn) and one line each in the coach's `cards.md` and the profile file that loads for `submissions_screen.dart`, naming (`exercise words`), a diagnose-doc (`user sees code words`).

## 5. Reviews

**Round 1** (context-blind, 0173427f2): one P1 (the coach's line after the tap), one P2 (equipment words the app has already), P3s. Folded, with one fault found while checking its remark on the dropdown (the empty category box). Not taken: "Cardio" as the word of the type `cardio` (the box asks how a set is logged; the category says cardio), "load" for "weight" (the box says KG).
