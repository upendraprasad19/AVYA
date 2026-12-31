# Plain words for an exercise's category, type and level (O19)

Founder, 2026-12-31: "Ok" to plain words in the exercise lists ("Push · Reps only · Beginner", "Full body"). Tier M (six files, one of the coach). No server, no database, one web build. Execution: inline, this worktree.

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
| Own-exercise sheet, type list (`create_custom_exercise_sheet.dart` `_loggingTypes`) | `Weight + Reps`, `Bodyweight Reps`, `Timed`, `Cardio`: the only plain words, a second set |

## 2. New

One pure file `lib/core/utils/exercise_words.dart`:

- `plainWord(Object? stored)`: trimmed, `_` to a space, first letter a capital, the rest as stored: `full_body` → `Full body`, `full_gym` → `Full gym`; null or empty → ''. `warmup` → `Warm-up`, `cooldown` → `Cool-down`.
- `loggingTypeWord(Object? stored)`: `weight_reps` → `Weight + reps`, `bodyweight_reps` and `reps_only` → `Reps only`, `weighted_bodyweight` → `Reps + added weight`, `timed` → `Timed`, `cardio` → `Time + distance`, `distance` → `Distance + weight`; null, empty → ''; anything else `plainWord`.
- `joinWords(List<String>)`: the non-empty ones with ` · ` between.

Every place of the table uses them. The swap sheet's missing type stays `weight_reps` (its rule today). The admin list keeps `Exercise` for a missing category and leaves a missing type out. The own-exercise sheet shows `loggingTypeWord` of its four types, so the list and the sheet say the same.

Only what is drawn changes: no stored value, no filter, no search, no `SwapExerciseData.detail` reader (nobody reads it; it gets the new line).

## 3. Tests

- New `test/core/exercise_words_test.dart`: every category, type and level of the real library asset and every type of `kLoggingTypes`-like lists gives a word without `_` and with a capital; the table above; empty and unknown.
- Swap sheet, add sheet, template picker and card, submissions, coach card: the real widget shows the plain words, and no text on it holds `_` (extended existing tests).
- A scan: no file under `lib/features` interpolates `['logging_type']` or `['category']` into a drawn text without the helper, as far as the forms of the table go.
- `custom_exercise_sheet_bounds_test.dart:195` taps `Weight + Reps`: new words.
- Narrow (320 dp, scale 2.0, real fonts): a swap row with `Full body · Distance + weight · Intermediate`.
- Breaks: each door put back once.

## 4. Docs

Rule row in `swaps-and-pickers.md` (a stored word is never drawn), naming (`exercise words`), slim row in the coach rule file only if one names the card's words, a diagnose-doc (`user sees code words`).

## 5. Reviews
