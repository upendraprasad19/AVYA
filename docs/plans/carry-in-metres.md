# A carry is asked for in metres (OI-760)

Branch `carry-in-metres` · tier M · execution mode: inline · diagnose `docs/diagnoses/2026-12-26-carry-asked-in-km-c76a0d.md`

## 1. What is wrong, for a person

The plan says "Farmers Carry · 40 meters". The box beside it says KM. Whoever types the 40 they just read stores 40 km. Nothing refuses it: a set may hold up to 300 km. The day, the history and the coach then say 40 km.

## 2. Facts (read 2026-12-26, `main` at 0580b254a)

| # | Fact | Where |
|---|---|---|
| F1 | Seven library exercises have the type `distance`. Six are planned in metres ("40 meters", "20-40 m", "30 meters each side"), one in km ("2 km", the walk on an incline treadmill) | `assets/data/exercise_library.json` |
| F2 | Three forms ask for the distance of a set: Train's card (one set row, two validators), the edit sheet (per set, and one row for an old log without its sets), the coach's Log workout sheet. All three ask in km | `set_input_row.dart`, `exercise_card.dart`, `edit_workout_log_sheet.dart`, `log_workout_sheet.dart` |
| F3 | Stored, synced and read is `distance_km`; where a stored distance is shown, `formatDistance` says metres under 1 km | `write_result.dart`, `cardio_format.dart` `formatDistance` |
| F4 | A planned distance is written on the screens as the plan's own text, by `plannedRepsText` or beside it. The coach is told the same text | Train's card, day preview, day sheet, exercise preview, the template builder's row; `ai_snapshot_builder.dart` |
| F5 | The captured values of a running workout are km and live in memory only; the box is filled from them again after a rebuild | `ActiveWorkoutNotifier` (`train_provider.dart`), `exercise_card.dart` `_initControllers` |

## 3. The change

1. **One answer, `asksMetres(type)`** in `log_exercise_logic.dart`: true for `distance`. The conversion both ways and the sentence about the bound follow it; the label and the digits of each form stand in the same case ('distance'), and each form has a test that pins label and stored value together. `distanceBoxKm` reads a box, `metresBoxText` fills one, `distanceMaxMessage` words the bound.
2. **The three forms** ask a `distance` exercise for whole metres (label M, six digits). A run (`cardio`) keeps MIN and KM.
3. **Stored stays km.** 40 typed is 0.04 km. No row, column, push, restore or record changes.
4. **The edit sheet** shows a stored 0.04 km as 40. A box nobody touched writes back what was stored, to the last digit, as every other box there does (an old row without its sets is summed to the metre first, as a run's always was).
5. **A plan in km is said in metres** ("2 km" becomes "2000 m") by `plannedRepsText`, in Train, in the day's sheet, on the coach's cards (template, new plan, goal, hotel) and to the coach. A bare number of a carry gets its unit the same way ("12 m"). Without it the walk would have the same fault the other way round: 2 read, 2 typed, 2 m stored.
6. **The template builder's row** said "40 meters reps" for a carry. A distance with a unit of its own stands without "reps" now.

**Weighed and not taken**

| Instead | Why not |
|---|---|
| The unit of each plan's text decides the unit of the box | An own exercise and a template carry no unit, so the box would change its unit from day to day; the edit sheet and an old log do not have the plan's text at all |
| Refuse a carry above, say, 1 km | Nobody can say where a carry ends: the same type holds a walk of 2 km. It would refuse what is true and let 0.9 km through |
| Change the library's row to "2000 m" | Phones that hold a plan already keep the old text; the one function serves them too |

**What this does not do.** Rows stored as 40 km before this stay as they are: nobody can tell a typing mistake from a real distance, and every account is a test account. The coach's chat takes a distance in words and the model turns it into km; the card shows it before it is saved. A bound that is broken is said in the unit of its box, in the edit sheet too ("up to 300000 m").

## 4. Who sees what

Day 1, week 1 and week 4 alike, free and PRO: whoever has a carry in the plan reads "40 meters" and types 40. The one walk planned in km reads "2000 m". An old row stored as 40 km opens in the edit sheet as 40000, where it can be put right.

## 5. Tests

From the typed number to the captured or stored value, for all three forms, with their labels: `log_exercise_card_test.dart` (both set paths, a rebuilt card), `edit_sheet_cardio_test.dart` and `edit_log_number_boxes_behavioral_test.dart` (per set, old row, untouched box), `log_workout_sheet_boxes_test.dart` (sheet to stored row), `log_exercise_logic_test.dart` (every seventh metre up to 300 km there and back, the plan's texts). Breaks: in the diagnose doc.
