# The coach's injury swap reads the library's injury tags (OI-403)

Execution mode: inline. Blast radius: platform (the plan engine's file is touched, without a change of behaviour). App code only: no Edge Function, no migration, no change of `plan_generator.dart`.

## 1. What is wrong

`InjurySwapPlanner` (the coach's card "work around an injury") looks at muscles only. The library's `injury_contraindications`, by which every plan is built, it never reads. Two faults, both measured on the shipped library:

1. **It gives an unsafe substitute.** The first row of the category that names no affected muscle wins. Lower back: a leg exercise becomes a Front Squat (tagged `lower_back`). Chest: Dumbbell Shoulder Press (`shoulder`). Knee, ankle, hip: Running for a cardio exercise. Shoulder, wrist, lower back, upper back, chest: Surya Namaskar for a full-body exercise.
2. **It leaves unsafe exercises in the plan** when no muscle of the part is named on them: 80 of the 112 core rows for a lower back, 61 of the 217 push rows for a wrist. The plans made afterwards leave them out, because the injury is saved to the profile.

## 2. The rule

One function, `InjuryVocab.isContraindicated(row, injuries)`: the row's tags name one of the injuries. The plan's picks (`exercise_selector.dart`) and the library query (`queryV4`) had a copy each; both call it now, unchanged in what they answer.

In the planner:

- The injury is `InjuryVocab.coachPartToken(bodyPart)`, the token the same card saves to the profile (chest and upper back: shoulder; quad: knee; calf: ankle).
- **Out of the plan** goes a planned exercise that loads the part (as before) **or is tagged for it**. The library row decides when there is one.
- **A substitute** loads the part no more than before **and is tagged neither for this injury nor for one already in the profile**. An injury already in the profile swaps nothing by itself: the plan was built around it, or the user put the exercise there.
- Nothing safe left: the exercise is named on the card as before ("No substitute found for these. They stay in your plan").

An own exercise and a community copy carry no tags. They are judged by their muscles, as before: nobody has said they are unsafe, and the user chose them.

## 3. What it costs

Substitutes left in the whole library, worst cases: 6 of 32 full-body rows and 20 of 112 core rows for a lower back, 24 of 217 push rows for a chest. No part and category is left with none. For somebody with bodyweight only, six pairs have none (push for a shoulder; full body for shoulder, wrist, lower back, upper back and chest) and some have one; those exercises are named on the card.

## 4. Not changed

The card's words, the tool's text (`modifyWorkoutForInjury.ts`: "swaps exercises that load the affected body part for safe substitutes"), the equipment rule, one name per day, the travel workout (it goes through the generator and already read the injuries).

## 5. Tests

`test/contracts/coach_injury_swap_tags_behavioral_test.dart`, six, the last over the shipped library for all 13 parts. Breaks run, all red: the substitute's tags not read; the planned row's tags not read; the profile not read; the profile's injuries swapping by themselves; a part without a token of its own.
