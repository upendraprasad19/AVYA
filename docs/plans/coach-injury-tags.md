# The coach's injury swap reads the library's injury tags (OI-403)

Execution mode: inline. Blast radius: platform (the plan engine's file is touched, without a change of behaviour). App code and one sentence of a coach tool's text (live with the next deploy of `ai-proxy`, which needs its own go). No migration, no change of `plan_generator.dart`.

## 1. What is wrong

`InjurySwapPlanner` (the coach's card "work around an injury") looks at muscles only. The library's `injury_contraindications`, by which every plan is built, it never reads. Two faults, both measured on the shipped library:

1. **It gives an unsafe substitute.** The first row of the category that names no affected muscle wins. Lower back: a leg exercise becomes a Front Squat (tagged `lower_back`). Chest: Dumbbell Shoulder Press (`shoulder`). Knee, ankle, hip: Running for a cardio exercise. Shoulder, wrist, lower back, upper back, chest: Surya Namaskar for a full-body exercise.
2. **It leaves unsafe exercises in the plan** when no muscle of the part is named on them: 80 of the 112 core rows for a lower back, 61 of the 217 push rows for a wrist. The plans made afterwards leave them out, because the injury is saved to the profile.

## 2. The rule

One function, `InjuryVocab.isContraindicated(row, injuries)`: the row's tags name one of the injuries. The plan's picks (`exercise_selector.dart`) and the library query (`queryV4`) had a copy each; both call it now, unchanged in what they answer.

In the planner:

- The injury is `InjuryVocab.coachPartToken(bodyPart)`, the token the same card saves to the profile (chest and upper back: shoulder; quad: knee; calf: ankle).
- **Out of the plan** goes a planned exercise that loads the part (as before) **or is tagged for it**. The library row decides when there is one.
- **A substitute** loads none of the part's muscles (as before) **and is tagged neither for this injury nor for one already in the profile**. An injury already in the profile swaps nothing by itself: the plan was built around it, or the user put the exercise there.
- Nothing safe left: the exercise is named on the card as before ("No substitute found for these. They stay in your plan").

A planned row whose id the library no longer has is judged by the library row of its name. A planned own exercise carries no tags and is judged by its muscles, as before: the user chose it. One the user has deleted since, with the name of a library row, is judged by that row.

**Which substitute.** The first row of the box won: a Bench Press became whatever stood first, and 27 of 100 substitutes were rows the plan would never pick (review 1: Front Lever Hold, Pistol Squat, Power Clean). Now the candidates are ranked by rules the app already has:

1. never a skill, an olympic lift, a jump, a conditioning drill or jogging on the spot (Mountain Climbers carry no tag for a knee, Spot Jogging none for a hip), and never a community copy: it carries no tags, so nothing says it is safe;
2. first a core row for the user's level (`CoreListSelector.isCoreAtOrEasier` with the profile's `fitness_experience`), then the rest of the library;
3. among those the same kind as the exercise that leaves: strength for strength, mobility for mobility, cardio for cardio;
4. among those the same movement;
5. among those the substitutes curated for the injury (`InjurySubstitutes`), then what is counted in the same unit, then the library's order.

## 3. What it costs

Rows left by muscles and tags in the whole library, among the smallest: 4 of 32 full-body rows for an upper back, 6 of 32 for a lower back, 16 of 217 push rows for a shoulder, 20 of 112 core rows for a lower back. No part and category is left with none. For somebody with bodyweight only, six pairs have none (push for a shoulder; full body for shoulder, wrist, lower back, upper back and chest) and some have one; those exercises are named on the card. Measured over the 136 beginner rows, one at a time: with a gym nothing is left without a substitute.

What the last two rules cost and bring, counted over every core row and all 13 parts, one planned exercise at a time (beginner): with bodyweight only 73 of 839 stay without a substitute (63 before those rules), with dumbbells 18 (8 before), with a gym none; an exercise of another discipline comes in 50, 35 and 44 times (75, 128 and 69 before), another unit 499, 167 and 202 times (582, 408 and 393 before). Of what is left the most are jumps and drills that become strength. A Barbell Thruster still becomes Surya Namaskar for a knee: no other full-body row is safe.

Chest and upper back are saved as `shoulder`, which tags 339 of 872 rows, so more of a day leaves for them than for the other parts: review 1 counted, over 24 plans, 20 of 96 days for an upper back and 10 of 96 for a chest where four of five exercises go (0 before). The plans made after the injury is saved do the same, and the card lists every exchange before the user confirms.

## 4. Not changed

The card's words, the equipment rule, one name per day, the travel workout (it goes through the generator and already read the injuries).

## 5. The coach's sentence

`modifyWorkoutForInjury.ts` said that exercises "that load the affected body part" are swapped. It now adds "and those marked unsafe for that injury". The old words stay behind the switch of the parity texts (`parity_text_legacy.ts`).

## 6. Tests

`test/contracts/coach_injury_swap_tags_behavioral_test.dart`, ten: the tags of the planned row and of the substitute, the parts without a token, the profile, nothing safe left, the ranking with the level from the key the app writes, what a trainer would not hand out, a planned row found by its name, the rule's letters, and the shipped library for all 13 parts. `exercise_name_unique_in_day_behavioral_test.dart`: a community copy is never offered. Deno: the pair of texts.

Breaks run by the author in the first version, all red: the substitute's tags not read; the planned row's tags not read; the profile not read; the profile's injuries swapping by themselves; a part without a token of its own. For the ranking they are in the diagnosis.
