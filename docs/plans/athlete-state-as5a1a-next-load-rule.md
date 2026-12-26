# AS5a-1a: the next-weight rule becomes one pure function (plan v3)

Split out of the AS5a-1 plan v2 by round 2 (both seats). Blast radius: platform. Execution mode: inline, worktree `as5a1-next-load`. Tier L: live plan-engine code, no switch, full x2 and a B-pass. **Nothing a user sees changes**: `ProgressionResolver.resolve` returns the same map for the same rows, flags and profile.

Why now: AS5a-1b shows this rule on the Train screen. Without the move the Train screen would need a second copy.

## The move

New `lib/shared/repositories/plan_engine/next_load.dart`: no Hive, no clock, no Flutter; imports `models.dart` only.

- `LoggedTopSet {DateTime date; double weight; int reps}`.
- `LoggedTopSet? topSetOf(Map log, DateTime date)`: `_topSet` with `_toDouble`, `_toInt`, `_bodyweightTypes`, the lines unchanged (`_extractWeight`'s second type check could never run and is gone); the date is the row's, parsed by the caller (today a placeholder is replaced by the caller).
- `bool beginnerLinearOf(Map? profile, DateTime now)`: the profile lines unchanged, casts included. A wrong type throws as today and the caller catches it.
- `double nextLoad({required String exerciseName, required LoggedTopSet last, required List<LoggedTopSet> sessions, required String? repRange, required bool beginnerLinear, required bool graded, required double decayFactor})`: est-1RM of the undecayed set, base = weight x decayFactor, the graded rule or the fixed 10/5 rule, the cap, 0.1 rounding; with `_gradedSuggestion`, `_backOff`, `_top2DistinctDays`, `_isLowerBody` and its keywords.

`ProgressionResolver` keeps: the phase-1 guard; both flag reads; the scan and its four maps (latest and all, by name and by id); the id-or-name choice and the union of sessions; the profile read with its own try/catch, asked only when graded; `_detrainingFactor` on the RAW date string of the chosen row (a timestamp row must not be re-zoned), so the resolver holds `({LoggedTopSet top, String dateStr})` per row; 1.0 when `detrainingDecayEnabled` is OFF; the outer try/catch and its telemetry.

The old body is not kept beside the new one: section 4.6 asks for that on risky changes, and here it would be the second copy this step removes. The parity test replaces it. Decided in this plan, reviewed in round 2.

## Tests

- T1 `test/contracts/next_load_rule_test.dart`, literal cases of the pure file: progress at `hi`, hold inside, one bad day holds, two distinct days back off, same day twice (also at different times) holds, sessions in any order, `reps 0`, `lo == hi`, no / reversed / single-number / text range, back-off floored at the base, the cap binding and taken from the undecayed weight, decay on the base, rounding, `Leg Raise` as lower body, beginner always adds, graded off. `topSetOf`: null, `weight_reps` and `weighted_bodyweight` types; the five bodyweight types; no `sets`; string and int weights; `reps_completed` before `reps`; zero and negative weights; equal weights (first wins). `beginnerLinearOf`: 119 and 120 days, future, null, malformed, `Beginner`.
- T2 `test/contracts/next_load_resolver_parity_test.dart`: the old resolver frozen from `cf4a9a00a` in `test/helpers/frozen_progression_resolver.dart` (the class name and three import paths differ, nothing else) against the new one over the same Hive rows. Many lifts in one call; the whole maps compared, keys included. Dimensions: upper / lower / keyword-edge names; reps 0-15; the ranges above; 1-4 sessions; same-day and id-matched duplicates; id newer than name and the reverse; same-date ties; every row shape of T1; timestamp, null and unparseable dates; gaps in all four bands and their edges; decay, graded and id-match switches each on and off; the profiles of T1 and one with a non-String experience; a lift with only invalid rows (no key); phase 1 (`{}`); a closed workout box (`{}` from both). Not vacuous: the test asserts that progress, hold, back-off, cap and decay each occurred.
- T3 a pin in `athlete_state_registry_test.dart`: `next_load.dart` imports only `models.dart`; `nextLoad(` is called in `lib/` only by the resolver (1b adds the second caller).
- Existing and unchanged: `progression_resolver_graded_test.dart`, `progression_resolver_decay_test.dart`, `exlog_exercise_id_behavioral_test.dart`, `test/safety/provider_invalidation_test.dart`, `test/safety/null_guard_test.dart`, the plan-generator sweeps in CI.
- Mutants: each branch and each constant of the rule; the y/m/d key replaced by the instant; `< 120` to `<=`; the cap from the decayed weight; in the resolver: the decay switch ignored, the id-matched sessions left out of the union, `isAfter` to `!isBefore`, the inner try removed.

## Docs

`plan_engine/CLAUDE.md` (the progression line names the file), `docs/architecture/athlete-state.md` (a "Next load" row), `docs/naming_conventions.md` (`nextLoad`, `LoggedTopSet`, `topSetOf`, `beginnerLinearOf`), `docs/sot_registry.yaml` (`graded_progression` and the other cites of moved lines), the comments naming moved symbols (`deload_e1rm_scan.dart:8`, `e1rm.dart:9`, `exlog_exercise_id_behavioral_test.dart:12`), OI-730, `docs/plan-reviews/as5a1-next-load.md`.

## Review log

- Round 1 (two seats, on AS5a v1) and round 2 (two fresh seats, on v2) covered this part as D1; their findings are listed in the 1b plan's log and folded here. Beginner rule, `step`, `beginnerNeedsReps`: 1b, so this landing carries nothing unused.
- Confirming pass (both seats, on v3): converged, 0 P0 to P2, 3 P3 each; folded above (a closed box in T2, a lift where the cap and the decay meet in T1, four maps, the import paths).
