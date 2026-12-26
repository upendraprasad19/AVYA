# OI-731: on an assisted machine the number is help, so less is progress

Status: v3, 2026-12-24, converged after two review rounds. Branch `oi731-assisted-lifts`, built on OI-730 (both edit `next_load.dart`). Execution: inline, one session. Tier L (plan engine, server functions).
The board entry leaves the rule to the plan. `plan_generator.dart` is not touched. No library change, no database change.

## 1. The fault

Three library lifts are logged as `weight_reps` where the kilos are the machine's help: `G0009` Assisted Chest Dip, `G0572` Assisted Chin Up, `G0017` Assisted Pull Up. A custom lift named so means the same. More help is easier. The app reads the kilos as the load everywhere, so it asks for more help after a good session, takes help away after a bad one or after a break, and calls the most help ever a personal record.

## 2. One named rule

`lib/core/utils/assisted_lift.dart`: `isAssistedLiftName(String name)`: the whole word "assisted" in the name, but not after "non", "un" or "not" ("Non-assisted pull up" is a normal lift). Moved from `lift_progress_reader.dart`. It is asked only for the weighted logging types (`weight_reps`, `weighted_bodyweight`, or none stored); the library's "assisted" rows logged as `bodyweight_reps` keep their reps records. Server twin `_shared/assisted_lift.ts`. One fixture of names, with and without a match, read by a Deno test and a Dart test.
**Switch:** `isAssistedLift(name)` is the same check behind `disable_assisted_lift_rule` in `configBox`, so one switch turns the whole app half back (§4.6; default: rule ON, because the old answer is wrong in the unsafe direction; a box that cannot be read is rule ON). The Captain's Log entry asks `isAssistedLiftName`: it leaves these lifts out today and keeps doing so with the switch off.
`topSetOf` stamps `assisted` on the `LoggedTopSet` from the logged row's own name and type; `nextLoad` reads only that stamp, because the plan's name of a lift can differ from the logged one (rows are matched by id or name).
Accepted: a custom "Partner assisted squat" with real kilos is read as help. The name is all there is.

## 3. What each reader does with it

| Reader | Today | After |
|---|---|---|
| `topSetOf` (`next_load.dart`; reads the row's own name) | the set with the most kilos | the set with the LEAST kilos above 0 (the hardest); the fewest reps at it; null for a row without its sets or with no set above 0 (its top number is the most help) |
| `nextLoad` | progress adds, back-off lowers, one-rep-max ceiling, less after a gap | success (either way, OI-730 included) takes 2.5 kg of help away, unless less than 2.5 kg would be left (no machine shows it): then it holds; back-off adds 2.5; no lower-body step, no ceiling; with a decay factor under 1 the answer is the last help, step hold; two bad days: a day is its LEAST help |
| TRY line, live rule (`train_provider.dart`) | first set + 2.5 | first set - 2.5; no line when less than 2.5 kg would be left |
| TRY arrow; arrow beside a set | up on progress; green when more | down on progress, up on back-off; green when less |
| Prefill after a break or a bad readiness day (`effectiveLoadFactor`) | fewer kilos | factor 1: the last help stays |
| Strength history (`buildBestSetByDate`: plateau, deload, titration, Lift progress) | one-rep max of the help | the row is left out for all four (by name and weighted type; the lift reader keeps its own clause) |
| Personal record (`exercisePrValueOfRow`: list, charts, flags, pushed `is_pr`, badges) | the most help | none (null) |
| Home's "best lift" of a finished day | the most kilos | skips these lifts |
| Coach snapshot, logged exercise | `top_set_weight_kg`, the most | the least above 0, plus `top_set_weight_note`: "the machine's help in kg: less is harder" |
| Server: `prValueOfRow`, `buildE1rmByDate` | as the app today | as the app after |
| Coach tool `getExerciseHistory` | best weight, weight change | both null for such a lift, and one note: "The kilos are the machine's help: less help is harder, so a falling number is progress." |

Why no record: reps at different help are not comparable, and "least help" would need the opposite comparison in every list, chart, flag, badge, push and server reader. The lift keeps its history and its TRY line, and gets no medal. Records already shown for it disappear; the pushed flags follow, because the push fingerprint contains `is_pr`.

A set logged at 0 kg is "no number", as today (the workout screen refuses it). Someone who needs no help any more moves on to the real Pull Up, which has its own history; from 2.5 kg of help the line stays there.

The live TRY line reads the FIRST set and the learned one the hardest set, so they can differ after a warm-up with more help; that is so for every lift today. The snapshot field explains itself, so the coach's manual does not change. The workout receipt keeps showing the kilos as typed, without praise. A phase already built keeps its numbers until the next one.

Not changed: the volume figure (kilos times reps; also the muscle shares made from it). It gives no advice on the lift. The 12 band lifts: the number is whatever the user writes, there is no direction to know. The cue text of week 3.

## 4. Going live

The app half goes live with the merge. The server half needs five deploys: `ai-proxy`, `pr-detection`, `i-see-you-callout`, `weekly-report`, `plateau-alert` (the import closure of the changed files). `weekly-recalc` and `future-prediction` read the weight too, but nothing runs them (no cron job, live read 2026-12-24; no call in the app; `future-prediction` goes with AS6f): not touched. **Each needs the founder's go; none is covered by the go of 2026-12-23.** Until then the coach still reads more help as progress while the app shows no record; the pushes stop by themselves, because the app no longer flags these rows.
OI-731 stays open until the deploys, with that as its text.

## 5. Tests (each broken once on purpose)

- the name fixture, app and server; assisted rows in the PR and plateau fixtures, both sides;
- `next_load_rule_test`: each line of the table, help of 2.5 and less, mixed sets, no ceiling, a custom "Assisted Squat"; a plain lift unchanged (the frozen parity test);
- TRY line live and learned, both arrows, the prefill factor, best lift;
- from real rows written by `WorkoutWriteService`: less help in the next phase after a good session; no record in list, chart and pushed flag, also for a user who has only such lifts; no plateau, deload or titration signal;
- the snapshot; `getExerciseHistory`;
- the switch: everything as today;
- a lift logged under another name than the plan's (matched by id): the stamp decides;
- earned badges and the rank stay when the record count falls.

## 6. Documents

Diagnose document (full template), the board entry, `coach-one-rule.md` rows, `docs/naming_conventions.md` (assisted lift), sot registry entries of graded progression and the PR rule, `plan_engine/CLAUDE.md`, `supabase/functions/CLAUDE.md` if it lists shared ports.

## 7. Review log

**Round 1** (independent seat, 2026-12-24, on v1): needs-changes; 0 P0, 3 P1, 7 P2, 4 P3. "No record" and the reversed rule stand. P1: two server readers were missing (`weekly-recalc`; `future-prediction`, which nothing calls), and no switch was not the plan's to decide (one switch added). P2 taken: names like "Non-assisted", rows without sets, which set each line reads, the step for custom leg lifts, best lift on Home, the hardest set in the coach's snapshot, the meaning of 0 kg. Not taken: help going up after a long gap (it stays: nobody knows by how much). Cut: the week 3 cue.

**Round 2** (independent seat, 2026-12-24, on v2; built the core in a private copy): needs-changes, small; 0 P0, 1 P1, 4 P2, 4 P3; the design, the six deploys and their order confirmed. Taken: hold when less than 2.5 kg of help would be left (P1: 3 kg stepped to 0.5); `nextLoad` reads the stamp of the logged row (P2); the Captain's Log keeps its exclusion with the switch off (P2); a coach line for the snapshot field (P2); rows whose sets are all 0 (P3); the receipt, the two TRY lines and the custom-name edge are stated (P3). To check in the build: badges when the record count falls.

**In the build** (2026-12-24): `weekly-recalc` left the plan, because nothing runs it (above); the snapshot field explains itself instead of a line in the manual; the prefill has its own factor (`prefillLoadFactor`), because a load factor of 1 would have shown a TRY line on a reduced day; badges: an unlocked one is never taken away (`BadgeService.checkAndUnlock`), tested.

**Code review** (2026-12-24, `docs/reviews/14d780224-review.md`): the name rule has no lookbehind any more (Safari before iOS 16.4 throws on one; the web app would have failed there); long dashes count as hyphens; `getExerciseHistory` shows the least help of each session's sets, not the summary row's most, and null when the sets are not known.
