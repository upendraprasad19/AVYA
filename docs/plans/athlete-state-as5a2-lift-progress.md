# AS5a-2: how each lift moves, as a Captain's Log entry (plan v3.1, converged)

Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` section 3 ("Progression rate per lift", bar proposal "3 sessions of the lift") and AS5a. Founder go for AS5a: 2026-12-22 ("5a"). Built on `79532d9a1`. Execution mode: inline, worktree and branch `as5a2-lift-progress`. Tier L (`plan_engine/**` is platform). Dark behind the existing `enable_captains_log` (OFF: nothing creates the provider, so no line of the entry runs; D1's refactor of the history loop is live plan code and is identical by proof, and the plan-generator sweeps run in CI): no new switch, no migration, no deploy, nothing stored, nothing sent.

**One sentence.** For up to three lifts logged often enough to compare, the most logged first: the best set of the last 4 weeks beside the best set of the 4 weeks before, and whether that is up, steady or down.

## What is there today (verified at `79532d9a1`)

- `sessionMaxE1rm` (`lib/core/utils/e1rm.dart`): a logged session's best estimated one-rep max (Epley: weight and reps together). It returns the number only, not the set.
- `buildE1rmByDate` (`plan_engine/e1rm_history.dart`): per stored exercise name, the best of each day. Three readers in `lib/`: the deload scan, titration, the plateau scan. The server twin is `_shared/plateau_scan.ts`.
- `PlateauScan.flatCompoundLifts` (`plateau_scan.dart`) is the ONE plateau rule: a compound library lift within 5% over 3 or more sessions spanning 28 days or more, inside 63 days. The coach's insight and the weekly report say it to the user.
- Every exlog row written by the app carries `logging_type`, for library and custom lifts (`WorkoutWriteService.logExercise`). `getByExactName` reads the library box only.
- Nothing says how a lift moved. The TRY line says what to do next.

## D1. One history loop, now with the set

- `e1rm.dart`: `BestSet? sessionBestSet(Map log)` = `({double weight, int reps, double e1rm, double heaviest, bool fromSets})`: the body of `sessionMaxE1rm` with the winning set kept, the session's heaviest weight, and whether it came from `sets` (false: the older top-level pair, whose reps are a sum). Two sets with an equal estimate: the heavier, then the first; the number is the same. `sessionMaxE1rm(log)` becomes `sessionBestSet(log)?.e1rm`.
- `e1rm_history.dart`: `buildBestSetByDate(box, {cutoff, bool Function(Map row, BestSet best)? where})`, the body of the loop, `where` asked after the casts and the cutoff and handed the set the loop has just found; `buildE1rmByDate` maps it to the numbers. No second loop and no second Epley. Behaviour of the three plan readers is identical: proven by an oracle test that holds the two old bodies, frozen, over generated rows (sets with ties, zero, negative, string and NaN numbers, negative reps, no `sets`, `sets` without a load, a row with a non-String date that throws in both).

## D2. The rule

New pure file `lib/shared/repositories/plan_engine/lift_progress.dart` (beside the history it reads; AS5c will read it from the generator, which must not import a feature):

`LiftProgress? liftProgressOf(Map<String, BestSet> bestByDay, String todayKey, {required bool plateaued})`

- Window: today and the 55 days before it, two halves of 28 days. A key that is no day (`parseDayKey`) or lies outside, the future included, is skipped.
- Each half is reduced to its BEST set by estimate. Deload weeks, light and bad days are low and cannot win. 28 days is one phase of the plan, so with steady training each half holds one deload; the rule does not depend on it.
- `change = late.e1rm / early.e1rm - 1`.
- `usable` needs 2 or more days in each half **and** the larger count at most twice the smaller: the best of many days beats the best of few by chance alone (flat lift, 2% spread, 2 days against 8: "up" in 22% of runs). Else `notEnoughData`. `high` from 4 in each half, else `medium`.
- The bar: 4% when the halves' day counts differ by at most one, else 6% (the leftover advantage of the larger half).
- Movement: `up` when `late.e1rm > early.e1rm * (1 + bar)` and the best set's weight did not fall; `down` when `late.e1rm < early.e1rm * (1 - bar)` and the late half's HEAVIEST weight of any day is not above the early half's; else `steady`. So no lift is "down" beside a weight PR of these weeks (the PR rule ranks the heaviest set), and a lighter set with many reps is never "up". `steady` whenever `plateaued`: this entry never says a lift moves while the plateau insight says it does not.

**Why 4% and 6%** (simulation: noise only, 20,000 runs a cell, one deload week in four at x0.8 with a random offset). A lift that does not change is called up / down in this share of cases:

| days early, late | 2% spread | 3% spread | a true +6% is found (2% spread) |
|---|---|---|---|
| 2, 2 (bar 4%) | 11 / 11 | 19 / 19 | 69 |
| 4, 4 (4%) | 4 / 4 | 11 / 11 | 75 |
| 8, 8 (4%) | 2 / 1 | 7 / 6 | 81 |
| 2, 3 (4%) | 14 / 4 | 25 / 10 | 79 |
| 2, 4 (6%) | 8 / 0 | 16 / 2 | 67 |
| 4, 2 (6%) | 0 / 7 | 2 / 15 | 33 |
| 4, 8 (6%) | 1 / 0 | 7 / 1 | 67 |

One more rep at a weight is about 2.5%, 60 to 62.5 kg is 4.2%. The real spread is not measured (no live users yet). What bounds an error: the card shows the two sets themselves, so it states a fact even when the word is by chance. All numbers are proposals under OQ-AS2, on the founder's list.

## D3. Which lifts

`liftsProgress(Box workoutBox, String todayKey)` in a second file, `lift_progress_reader.dart` (the rule's file stays pure), the one reader of the box for this fact: `buildBestSetByDate(box, cutoff: today - 55, where: ...)`. A row counts when:

- the ROW's own `logging_type` is `weight_reps`, `weighted_bodyweight` or missing (read as weighted, as the PR rule does). `logExercise` and the restore always write one; `weighted_bodyweight` comes only from older or restored rows. No library look-up; custom lifts count; a renamed or removed library row changes nothing;
- its best set is `fromSets`: the top-level pair of a restored row holds the SUM of its reps (`sync_workout.dart`), which would read as a huge set;
- its name does not hold the whole word `assisted`, any case (there the number is help, not load): a new `isAssistedLift(name)`, which OI-731 takes over. "Unassisted" stays in.

Then `plateaued` = the name is in `PlateauScan.flatCompoundLifts()`, asked once and only when some lift is usable. It keeps `change` per lift for AS5c.

Percentages are NOT shown. On a weighted pull-up (+5 to +10 kg), a band (12 library rows) or a light dumbbell (one step is 20%) a percentage misleads; the two sets are true for all of them.

## D4. The entry

`CaptainsLogKind.liftProgress`, after `trainingDays`. The THREE usable lifts with the most session days in the window (tie: the later last day, then the name), never the flattering ones.

| State | When | Text |
|---|---|---|
| known | one or more usable lifts | a line a lift, below |
| needsMore | a lift of D3 was logged in the window, none usable | `Shows once you log a weighted lift about as often in each of the last two four-week blocks, two days or more in each.` |
| absent (null) | none was | left out (the AS2d4 rule) |
| failed | a throw | as the others |

- up: `Bench Press: up, from 60 kg × 10 to 62.5 kg × 10`
- down: `Bench Press: down, from 62.5 kg × 10 to 60 kg × 9`
- steady: `Bench Press: steady at 62.5 kg × 10`; when the two sets differ, both: `Bench Press: steady, 60 kg × 10 then 70 kg × 5`
- a set with no reps (0 or less): the weight alone. Weights always in kg, as the LAST line; up to two decimals, no trailing zeros (61.25 stays 61.25).
- detail: `Up to three lifts. Your best set, weight and reps together, of the last four weeks beside the four weeks before.`

Title `LIFT PROGRESS`; on Home "lift progress". Confidence: the lowest of the lifts shown. No praise, no verdict, no advice. "Down" is as plain as "up"; on the founder's words list: whether "down" needs a line of context, for a Cut, after a break and in a deload week. `noPattern` does not occur.

## D5. The provider

One arm in `captainsLogProvider`, today from `istTodayStr()` as sleep and steps, so an unreadable food history does not touch it. No new signal: `calendarWeekProvider` is refreshed by the finish, the edit sheet, the coach and chat logs and the day swap. Cost: two walks of the workout box, plus the plateau scan's library look-ups, when the log opens and at Home's daily look.

## Limits, stated

A lift logged under two accepted spellings (three weighted library rows have an alias) is two lifts here, as in the plateau, deload and titration scans. A set with a slipped digit is shown as logged until it leaves the window. Two logs of a lift on one day are one day. Epley overstates very high reps. A user back after a month reads needsMore. A row whose date or name is not text makes the entry `failed` (every writer stores text; the plan's scans have the same limit). A plateau lift whose best rose under 5% reads steady.

## Tests (each red before the code)

- `test/contracts/best_set_history_parity_test.dart`: D1's oracle.
- `test/plan_engine_v4/lift_progress_test.dart` (pure): 1, 2, 3, 4 days a half; 2 against 4 and 5; 4% against 6%; day 27 / 28, 55 / 56, tomorrow, a timestamp key; the edges both ways (50 to 52, 100 to 96, one gram either side); heavier with fewer reps, lighter with more; 90 x 10 against a 105 x 1 day and an 85 x 10 day (steady); an equal estimate keeps the heavier set; a deload in either half; best, not middle, of a half; plateaued wins, for a non-compound name too; empty.
- `test/contracts/captains_log_lift_progress_behavioral_test.dart`: real `logExercise` rows through `captainsLogProvider`: up, steady, down, needsMore, absent, their exact lines; four lifts, order and tie; an unusable lift trained most is passed over; custom, `weighted_bodyweight` and a missing type count; assisted, bodyweight, timed, a row without `sets` and one whose `sets` hold no load do not; "Unassisted" does; a set without reps; a compound the plateau rule calls flat while its best rose 4.5%; account switch; a broken food history; a new workout rebuilds it.
- Existing: `captains_log_provider_behavioral_test`, `captains_log_announced_test`, `captains_log_test`, `captains_log_news_slot_test`, `captains_log_screen_test` list or count kinds (each is run and repaired); the signed-out and day-rollover tests are run; the card with the three longest library names at 320 dp and text scale 2; `athlete_state_registry_test.dart`: `liftsProgress(` has ONE caller, `liftProgressOf(` one, the reader's file, the importers of `fact_confidence.dart`.
- Mutants: every clause of D1 to D4.

## Docs

`docs/architecture/athlete-state.md` (rule and fact rows), the design's section 3 row, `docs/naming_conventions.md`, `docs/sot_registry.yaml` (`e1rm.dart` and history entries, a reader of the exercise logs), `docs/architecture/coach-one-rule.md` (`fn:future-prediction` says "no reader in the app": this entry reads the past and forecasts nothing, so the row stands; one clause says so), `plan_engine/CLAUDE.md`, `lib/features/profile/CLAUDE.md` (its "a new kind needs a title only" is corrected), the `enable_captains_log` ledger entry (words, bars), `functionality-flow.md` (its list of entries), the context budget, OI-731, `docs/plan-reviews/as5a2-lift-progress.md`.

## Not in this landing

Any use by the plan, the TRY line or the proposals (T4 is AS5c). A coach twin: the coach does not read the Captain's Log yet (AS6). OI-731's fix.

## Review log

Round 1 (v1, seats A and B, both `needs-changes`: A 3 P1, 5 P2, 5 P3; B 1 P1, 6 P2, 5 P3):

| Finding | Answer |
|---|---|
| A, B P1 `getByExactName` never finds a custom lift | D3: the row's own type, no library |
| A P1 a renamed library row splits a lift | stated limit, shared with the three plan scans; testers only before launch |
| A P1 the best of 8 days against the best of 2 | D2: at most twice as many |
| A P2 the quoted percentages mix two spreads and two directions | D2, restated a direction at a time |
| A P2 "down" beside a weight PR | D2 (the guards as round 2 left them) |
| A, B P2 the 50% cut hides beginners and has no text | dropped: the sets are shown |
| B P2 bands, added weight, dumbbell steps | D3: no percentages |
| A P2 community rows; B P2 look-ups for absent / needsMore | no look-up is left |
| B P2 2 days a half reads GOOD | D2: stated, and the card shows the sets; bars to the founder |
| B P2 a malformed row | future and non-day keys skipped; a non-text date is a stated limit |
| B P2 words; A P2 coach-one-rule; A, B P3 restored sums, test lists, the CLAUDE.md line | D3, D4, Tests, Docs |

Round 2 (v2, a fresh seat, `needs-changes`, no P0 or P1, 5 P2, 9 P3):

| Finding | Answer |
|---|---|
| P2 twice as many days still favours the larger half | D2: a 6% bar for unequal counts, the table printed |
| P2 a heavy single in the late half is a PR beside "down" | D2: the guard reads the heaviest weight of the half |
| P2 a missing type; where `weighted_bodyweight` comes from | D3 |
| P2 `sets` without a load falls to the summed pair | D1 `fromSets`, D3 |
| P2 "the lifts you train most" can be false | D4 |
| P3 the edge in floating point; equal estimates; negative reps; steady hiding a change of weight; what "best" means; the word `assisted`; the number format; the pure file; live refactor; budget; tests to run | D1 to D4, Tests, Docs |
| P3 "down" after a break and in a deload | the founder's words list |

Confirming pass (the round-2 seat, on v3): 1 P2, 4 P3, all in the text above: `where` is handed the set; 8 days against 9 keeps the 4% bar; the registry pin; the leads; two decimals.
