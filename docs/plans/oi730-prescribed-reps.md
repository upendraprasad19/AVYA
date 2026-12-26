# OI-730: doing the reps the plan asked for counts as success

Status: v3 (converged after round 2), 2026-12-24. Branch `oi730-prescribed-reps`. Execution: inline, one session. Tier L (plan engine).
Founder, 2026-12-23: "doing the reps the plan asked for counts as success, so the next phase starts one small step heavier", switched ON, with an off switch; this is the go to change the plan engine. `plan_generator.dart` itself is not touched (rule 14).

## 1. The fault

`nextLoad` (`next_load.dart`) adds weight only when the last session's heaviest set reached the TOP of the library's rep range. The plan asks for less: the middle, the low end, or the goal's own number, minus 1 or 2 in week 3 and times 0.8 in week 4 (`periodization_engine.dart` `_waveReps`). So 8-12, asked 10, done 10: no step, in every phase. Only a beginner in the first 120 days (always steps) escapes it.
Second part, same reader: in plans of up to 5 days the weeks alternate variants. A lift that is only in weeks 1 and 3 is more than 7 days old when the next phase is built, and `detrainingFactorSince` cuts 7.5% as if the user had stopped training.

## 2. The rule

1. **Asked reps.** For a logged session, the number the plan asked for on that day for that lift: `exercises[].reps` in the stored row `schedule_<first 10 characters of the log's date>`, of the one entry whose `exercise_name` is the log's, or whose `exercise_id` is the log's (not empty). An int, or a text that is only digits, above 0.
   Not known (null): no row, no such entry, two such entries, an entry with `swapped_via` (it carries the reps of the lift it replaced), "8-12", "30s", "AMRAP".
2. **Success** = every set the user did at the session's heaviest weight reached the bar; the bar is `asked` clamped to `lo..hi` (5..10 when the library has no range). An older row without a `sets` list is never a success here (its reps are a sum).
3. **The step** for this success is small: 10% of the weight it starts from (the last one, lowered after a gap), rounded up to 0.5 kg, never more than today's step (+5 kg lower body, +2.5 kg upper). A 4 kg lateral raise goes to 4.5, a 20 kg bench to 22, a 60 kg squat to 65. Reaching `hi` keeps today's full step, and still looks only at the first heaviest set, as today.
4. **Not known, or not reached:** exactly today's rule (hold inside the range, back off after two bad days).
5. **The gap** (the second part of OI-730). A lift 8 to 17 days old is not cut when loaded lifts were logged on at least 2 different days of the last 7 (0 to 7 days ago): the plan's other week left it out, the user did not stop. A lift only in weeks 1 and 3 is 9 to 14 days old on the Monday the next phase is built (14 for its Monday lifts); 17 leaves room for opening the app a few days late. From 18 days, or with fewer training days, today's cut stays. After a hold week the week-4 lifts can be 21 days old and are cut as today.
6. Unchanged: the one-rep-max ceiling, the rounding, the beginner rule, the back-off.

`ProgressionResolver.resolve` (starting weights, live) and the Train screen's TRY line (`_learnedTry`, behind `enable_learned_next_load`, off) both use rules 1 to 4. Rule 5 is the resolver's alone: the TRY line never cuts for a gap under 22 days, today and after this change.

Building the plan again in the middle of a phase (Edit Profile, the coach) starts from the last logged session, as today, so it can give the next small step. It never adds up without a new session: every step is counted from the last logged weight.

Accepted: one set at the asked reps counts, however many sets were planned (the sets are not part of the founder's sentence; the small step bounds it). A session caught up later on another day is read against that day's row; the bar stays inside the lift's range.

## 3. Switch

`disable_prescribed_reps_progress` in `configBox` (default: rule ON, the founder's go), `PlanEngineFlags.prescribedRepsProgressEnabled`, read like `disable_graded_progression`. Off = today's result, bit for bit, rule 5 included. It also needs the graded rule on. No row in the dev panel (the graded switch has none).

## 4. Code

- `next_load.dart`: `LoggedTopSet` gains `lowReps` (int?, the fewest reps among the sets at the heaviest weight; null for a row without sets); `nextLoad` an optional `askedReps` (null = today; ignored when not graded). Still pure.
- New `asked_reps_reader.dart` (plan engine): `askedRepsOf(Map log)`, never throws.
- `progression_resolver.dart`: keeps the chosen session's log, asks for its reps after the choice; collects the distinct logged days of loaded lifts (the loop already visits them) for rule 5.
- `train_provider.dart` `_learnedTry`: passes `askedReps` for its last row.
- `plan_engine_flags.dart`: the switch.

## 5. Tests (each broken once on purpose)

- `next_load_rule_test.dart`: asked 10 in 8-12 done 10 steps by the small step; one of three sets short holds; the bar held to `lo` and to `hi`; null equals today over the existing table; a lighter back-off set is not judged; no `sets`; the step at 4, 20, 25, 60 kg; ceiling; no range; not graded.
- `asked_reps_reader`: each "not known" case, a full timestamp as date, int and text, the id match after a rename.
- Resolver, on Hive rows written by the real writers: a phase from the real generator, logged exactly as asked in all four weeks, then the next phase: every loaded lift starts one small step above its last logged weight, the lifts of weeks 1 and 3 included. Switch off: today's numbers. Rule 5 at 7, 8, 17, 18 days, and with training days 7 and 8 days ago.
- TRY line equals the plan's number for the same session.
- `next_load_resolver_parity_test.dart` (frozen) compares with the switch off. Also run: the graded, decay and exercise-id resolver tests, `learned_try_*`. The goldens hold no logged session, so none should change; run once to see.

## 6. Risk and undo

Weights rise one small step per phase for people who follow the plan; the ceiling is today's. Undo per phone: the switch; for everyone: flip the default. No database change, no server change, no sync change.

## 7. Documents

`plan_engine/CLAUDE.md` and `docs/architecture/plan-engine-detail.md` (the "known stall" note goes), `docs/sot_registry.yaml` (graded progression concept: the new reader of `schedule_`), `docs/naming_conventions.md`, a diagnose document (full template), OI-730 closed on the board, `docs/architecture/athlete-state.md` if it states the rule.

## 8. Review log

**Round 1** (independent seat, 2026-12-24, on v1): needs-changes; 0 P0, 3 P1, 11 P2. The fault is real. P1: the gap rule hid real breaks (now 8 to 14 days and two training days); the full step is not small for light lifts, a 4 kg lateral raise would reach 30 kg in twelve phases (now 10%); the stored row can describe another lift (swapped, twice in a day: now not known). P2 taken: names and ids, rows without sets, the date key, the TRY line's gap, which goldens and tests are touched, the registry entry. Not taken: the first-set rule at `hi` (that would remove steps users get today), a set count (above), a weight tolerance (a set at another weight is simply not judged).

**Round 2** (fresh seat, 2026-12-24, on v2; it built the plan in its own copy, with the real generator and the real writers for 3 to 6 days a week): needs-changes; 0 P0, 1 P1, 4 P2, P3s. P1: the stored row says `exercise_name`, not `name` (without an id the rule would never have fired, silently). P2: the 14-day window had no room (now 17; not the whole 21, because round 1's user who cannot press for three weeks should still be cut), the last 7 days are defined, building again mid-phase is stated, the frozen parity test runs with the switch off. No user got a lower weight than today on any lift. All changes are the reviewer's own fixes except 17 for 21.
