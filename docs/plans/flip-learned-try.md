# Switch on: TRY follows what was lifted (flip of `enable_learned_next_load`)

Programme: Captain's Log, wave 2 (`docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md`, AS5a). Built dark by `docs/plans/athlete-state-as5a1b-learned-try.md`; the ledger's old note (`docs/ship_dark_pending_review.yaml`, `enable_learned_next_load`) held the deletion list and the list for the founder. Status: v3, both reviews folded (sections 7 and 8). Tier platform (`lib/shared/repositories/plan_engine/**`). App only: no server change, no migration, no stored or synced value. Execution: inline, one worktree. It needs none of the other switch-ons.

**In one sentence.** The TRY line on the Train screen stops being "the first set plus 2.5 kg" and says what the plan's own rule says from the user's last sessions; LAST names the set it starts from; the switch goes.

**Goes in only after** the founder's word on section 1 (page "Captain's Log Switch-On", decision 10), quoted in the review record. A merge to `main` puts it live in the web app within minutes; the phone app has it with its next version. Two commits: T6 with its tests first, the switch-on second, so that the switch-on can be taken back alone, or both.

## 1. What a user sees
Bench press, 8 to 12 reps, the day's plan row asks 10. "Beginner" is somebody who said so and is in the first 120 days.

| Last session | Today, everybody | After | After, a beginner |
|---|---|---|---|
| 60 kg x 10, x 10, x 10 | TRY 62.5 x 10 | the same | the same |
| the same, from a template or a swapped exercise (no plan row) | TRY 62.5 x 10 | TRY 60 x 11, arrow level | TRY 62.5 x 10 |
| 60 kg x 8, x 7, x 6 | TRY 62.5 x 8 | TRY 60 x 9, level | TRY 62.5 x 10 |
| 60 kg x 6, once | TRY 62.5 x 6 | TRY 60 x 7, level | the same as "After" |
| 60 kg x 6, two sessions running | TRY 62.5 x 6 | TRY 58.8 x 10, arrow down | TRY 60 x 7, level |
| 20 kg x 12, then 60 kg x 8 | LAST 20 x 12, TRY 22.5 | LAST 60 x 8, TRY 60 x 9 | LAST 60 x 8, TRY 62.5 x 10 |
| squat 80 kg x 8 (range 5 to 8) | TRY 82.5 | TRY 85 | TRY 85 |
| dumbbell lunge 10 kg x 12 | TRY 12.5 | the same | the same |
| the lift not done for 22 days or more | LAST and TRY | LAST only | LAST only |
| a deload week | LAST and TRY | LAST only | LAST only |

Day 1: no history, no LAST and no TRY, as today. Week 1 on: from the second time a lift is done. Free and PRO alike, in every phase. From phase 2 the plan's own starting weights follow the same rule: a beginner under the range now holds there too, and a leg lift under 50 kg starts 2.5 kg heavier, not 5. For a beginner, and for somebody who trains legs only, that is the whole rise from one phase to the next on such a lift; TRY adds a step each time one is earned.

**For the founder, with my recommendation:**
- (a) The table's rule: yes.
- (b) LAST names the heaviest set, not the first, because otherwise it can read `LAST 20 x 12` over `TRY 60 x 9`: yes. The boxes are still filled from the first set, and the small arrow beside a weight still compares with it.
- (c) No TRY in a deload week, whose point is less: yes.
- (d) Leg lifts go up 5 kg from 50 kg on (TRY says 2.5 there today), and 2.5 kg below that: yes. The rule gave 5 kg to every leg lift, so a 10 kg lunge was asked to become 14 (its cap). Usual advice is a step of 2 to 10 percent (ACSM). From 50 kg on 5 kg is inside it, and from 25 kg on 2.5 kg is; below 25 kg every step a gym can load is bigger than that, for arms as for legs.
- (e) No look on a real phone before it is live in the web app: yes, because every row of the table runs through the real writer and provider in the tests, and the screens are drawn in them. The phone check comes with the next app version.

**The old note's list, each answered:** LAST of a warm-up over TRY of the top set: (b). The level and down arrows: the table. +5 kg on lower body: (d). The 22 days: the table. A beginner's long hold: a beginner is never sent down, so 60 x 4 stays at 60 until the range is reached; for 120 days at most. The ramping lifter's back-off: the heaviest set is judged, so 60, 70, 80 x 2 reads as 80 x 2 and asks for x 3. A deload's lower base, no 7.5 % cut between 8 and 21 days, the Cut accessory's ten reps above its range: section 6. The debug-build check before the flip: (e).

## 2. Facts (`main` at 6bddf9dd7)
- F1 The switch is read in `train_provider.dart` (`_getLastPerformance`) and `progression_resolver.dart` (`beginnerNeedsReps`), and by the dev panel. Its key is spelled in `plan_engine_flags.dart` alone.
- F2 `LastPerformanceData.suggestedWeight` (first set + 2.5 kg; an assisted lift - 2.5) has one reader, the TRY line. `triedRepsText` has one caller, the same line.
- F3 `lastWeight` and `lastReps` are the first set. Readers: the prefill and the overload arrow of the card, the LAST line, and `Last: 60.0kg x 10` in `expandable_day_card.dart`, a widget nothing builds today.
- F4 `nextLoad` is called by the resolver and by `_learnedTry`; both pass `beginnerNeedsReps: true` with the switch on. The server has no copy of it.
- F5 The week's word is already on the day the session was started from (`WorkoutDayData.weekMode`, from `weekModeForRow`): `Deload` for the plan's fourth week and for a hold's fourth. It belongs to the planned row: a deload day trained a week late still has it, and when a deload is lifted mid-week the rows before that day keep it.
- F6 A scheduled deload week lowers sets; the card's prefilled weight stays the last one.
- F7 The full step was 5 kg for every name with a leg word in it (`_isLowerBody`), whatever the weight. The app refuses a set above 500 kg (`weightAboveCeiling`), so a typing error is bounded there.

## 3. What is changed
**T1. The switch goes:** the getter, its key and its setter, `learned_next_load_toggle.dart`, the panel's button, method and import.
**T2. The old number goes:** `suggestedWeight`, `learned`, `triedRepsText`, `ExerciseLastTryLines.loggingType` (it had no other use). `learnedTry` null means no TRY line.
**T3. The beginner rule is the rule:** `nextLoad` loses `beginnerNeedsReps`.
**T4. LAST names the heaviest set:** `LastPerformanceData.topWeight` and `topReps`, from the rule's own `topSetOf` over the same row (on an assisted lift the set with the least help). Without a loaded set, or for a type without a load, the first set as before; a heaviest set stored without reps reads `× ?`, not `× 0`; a row without its sets gives neither line, as before. Read by the LAST line and by the unused day card. The prefill and the arrow keep the first set.
**T5. One gate for TRY:** `ActiveWorkoutData.showsTry(exercise)`: no session cut, and no deload week (`WorkoutDayData.isDeloadWeek`, the word of `weekModeLabel('deload')`). The card's two layouts and the media viewer ask it; before, each compared the factor itself.
**T6. The leg step:** `kFullLegStepFromKg = 50` in `next_load.dart`: the graded rule's full step on a lower-body lift is 5 kg from there and 2.5 kg below, counted from the weight it starts from (lowered after a gap: section 6). Its own commit. The small step of OI-730 stays under the full one. The old fixed rule behind `disable_graded_progression` keeps its 5 kg.
**Not changed:** the 22 days, what is stored or sent, the prefill, the overload arrow, the coach's Log workout sheet, `plan_generator.dart`.

## 4. Tests
| File | What happens |
|---|---|
| `learned_try_behavioral_test.dart` | the switch, its OFF case and the toggle's case go; new: which set LAST names (a warm-up first, no load, no reps, a row total, a type without a load) and `showsTry` for each week word, under a gap cut, and for each answer of the readiness check |
| `learned_try_line_test.dart` | the old arm's cases go; LAST's words from the heaviest set |
| `next_load_rule_test.dart` | the parameter goes; the "always adds" case becomes the beginner's rule; new: the leg step at 10, 49.5, 50 and 80 kg on each path, after a gap, and in the old fixed rule |
| `next_load_resolver_parity_test.dart` | still the frozen old resolver over every switch and profile, now with the two meant differences: outside a beginner's first months only a leg lift under the bar differs, by 2.5 kg exactly; a beginner's number is worked out for every range and 0 to 15 reps |
| `progression_resolver_graded_test.dart` | the beginner's case takes the rule: 7 of 8 to 12 holds, 8 adds |
| `assisted_lift_behavioral_test.dart`, `last_performance_refresh_behavioral_test.dart`, `readiness_checkin_behavioral_test.dart`, `exercise_header_tile_test.dart`, `exercise_media_viewer_test.dart` | the old field gives way to the rule's answer; the tile, the thumb and the viewer also hide TRY in a deload week |
| `prefill_exact_name_and_reps_ceiling_test.dart`, `prefill_reps_ceiling_card_test.dart` | the group of `triedRepsText` and the card's case of the old TRY go |
| `athlete_state_registry_test.dart` | the pin on the key's one file goes |

Mutants on a copy: LAST from the first set; the top set's reps from the first set; the deload gate; the gap cut and the readiness cut out of the gate; each of the three callers of `showsTry` back to the factor alone; the 22 days; the beginner's bar; a hold without the one more rep; the leg step at 51, at 0 and in the fixed rule; and in the parity test alone: a beginner who never adds, whose bar is one rep higher or gone, a leg step of 3.5 kg, the old step. 23 in all, all red. The plan-generator sweeps run on GitHub, because the plan engine changes; they pass no earlier weights, so no golden moves.

## 5. Documents
The ledger entry to `resolved:` with its review record (no other entry changes); `athlete-state.md` (the row of the next load), `functionality-flow.md` (TRAIN-48), `naming_conventions.md` (the switch's name is retired), `sot_registry.yaml` (two readers), `lib/features/train/CLAUDE.md`, `lib/shared/repositories/plan_engine/CLAUDE.md`, the design's flag line, OI-188's line and OI-707's (its AS5a part is finished). The phone checks for the next app version: TRY after a good, a weak and a ramped session, on a light leg lift, and in a deload week.

## 6. Limits and the way back
- A 2.5 kg step fits plates. It fits no weight stack that goes in fives, no kettlebell (16 kg gives 18.5) and no single pair of dumbbells. TRY has always said 2.5; new is that the plan's starting weight of a light leg lift says it too. The user takes the nearest weight there is, and the next TRY starts from what was logged.
- After a gap the bar is read from the lowered weight, so a hair can decide: a squat last done at 54.0 kg comes back at 52.5 and one at 54.1 at 55.0, and one at 52.5 comes back at 51.1. Coming back a little lighter is the point of that rule.
- The step goes by the lift's name. About 30 loaded leg lifts have no leg word in it (Step Up, Rack Pull, the cleans): they step 2.5 kg at every weight, as before; one ab lift has one (Legs Up Weighted Russian Twist) and now gets the smaller step.
- The one-rep-max cap can give a number no plate or dumbbell makes (5 kg x 8 gives 6.3), and so can the small step of OI-730 (20 kg gives 22), as the plan's starting weights do today.
- One odd heavy set moves LAST and TRY: a single at 100 kg after 80 x 10 reads `LAST 100 x 1, TRY 100 x 2`, and a typing error (100 for 10) reads as lifted until the user corrects the log. Today only an odd FIRST set does that. Accepted: the heaviest set is what the plan's rule has judged since AS5a-1a, and LAST shows the user which set it was.
- Somebody who lifts lighter on a tired day (the readiness cut) or in a deload week starts from that lighter day, as LAST does; TRY then asks for one more rep or a small step, and the user's own next log moves it back.
- After 8 to 21 days away TRY takes nothing off (the plan takes 7.5 % after a real break): the session's own cut hides TRY when the whole training paused, so this is a lift that was skipped while training went on.
- An isolation lift on a Cut or Maintain plan can ask for ten reps in a range that ends lower; doing them counts as the top.
- With a first set lighter than the heaviest, a box filled with 20 kg stands under LAST 60. The first set is what the user does first; the arrow compares the box with it, so a warm-up is not marked as a step down.
- Weights stored in a plan before the merge stay until the next plan is built.
- The way back is a revert of the second commit (TRY, LAST and the beginner's rule) or of both; no value of its own is stored, but a plan built in between keeps its starting weights until the next one.

## 7. Review 1 (2026-12-24, independent seat, on v1 and its draft): needs-changes; 0 P0, 3 P1, 6 P2, 4 P3
| # | Finding | What was done |
|---|---|---|
| F1 | the draft deleted the ledger's `enable_one_forecast` entry too | restored; the only entry that moves is this one |
| F2 | `progression_resolver_graded_test.dart` red | the case takes the new rule |
| F3 | two unused imports in tests | removed; the whole project is analysed before each round |
| F4 | the table was true only for a non-beginner with a plan row | a beginner's column and the row without a plan |
| F5 | boxes and arrow read the first set under a LAST of the heaviest | said to the founder in (b), reason in section 6 |
| F6 | one odd set moves both lines | accepted, section 6; the app's 500 kg limit is F7 of the facts |
| F7 | a 10 kg lunge would get TRY 14 | T6, decision (d) |
| F8 | parts of the old list were not answered | the list under section 1 |
| F9 | three of the seat's five breaks reddened nothing | the readiness part of the gate and the viewer in a deload week have cases; the day card has no caller, so no case |
| F10, F11, F13 | a doubled word, OI-707's old state, names missing in the plan | fixed |
| F12 | the deload word belongs to the planned row | fact F5 |

## 8. Review 2 (2026-12-24, another independent seat, on v2 and its draft): needs-changes; 0 P0, 1 P1, 4 P2, 4 P3
| # | Finding | What was done |
|---|---|---|
| F1 | 13 line ranges of the registry are stale, two gates fail | moved by the cite shifter right before the first commit, as in every landing; both gates run again there |
| F2 | T6 has no way back of its own | its own commit |
| F3 | (d) does not say what a light lifter, a stack or a kettlebell gets | (d) and section 6 |
| F4 | nobody asked the founder about the dropped device check | (e), and the page says that the web app has it at the merge |
| F5 | the parity test lets a wrong beginner's number pass | the number is worked out there; four breaks of it are red |
| F6 | the bar after a gap | section 6 |
| F7 | stale words in two comments and in OI-707; "nothing is stored" | fixed |
| F8 | `× ?` for a set without reps | named in T4 |
| F9 | leg lifts by name | section 6 |
