# AS5a: the next weight on the Train screen, from the user's own sessions

Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` AS5a (lines 203-206), G7 (line 58), the progression-rate row (line 118). Founder go: 2026-12-22 ("5a"). Blast radius: platform (`lib/shared/repositories/plan_engine/**`). Execution mode: inline (one worktree, `as5a-next-weight`). Fact map with file:line: `scratchpad/as5a/map.md` (M1 to M8), checked by hand where this plan cites it.

**Landings.** 5a-1 (this plan): one pure next-load rule, used by the plan's resolver (unchanged output) and by the Train screen's TRY line in every phase, behind `enable_learned_next_load` (default OFF). 5a-2 (its own plan, after 5a-1 merges): the progression-rate fact (design line 118: "Progression rate per lift | exercise logs | the resolver's graded rule | 3 sessions of the lift"), which reads the same rule.

## What is there today (verified)

- The TRY line (`lib/features/train/screens/active_workout/exercise_last_try_lines.dart:88-101`) is the ONLY reader of `LastPerformanceData.suggestedWeight`, which `_getLastPerformance` (`lib/features/train/providers/train_provider.dart:84-140`) sets to `lastWeight + 2.5`, `lastWeight` being the FIRST set's weight of the latest log, for `weight_reps` and `weighted_bodyweight` only. Every phase, free included.
- The TRY line is hidden whenever a session cut is active (`showTry: effectiveLoadFactor(exercise) >= 1.0` at `exercise_card.dart:1624`, `:1856`, `exercise_media_viewer.dart:322`): the returning-user cut ⑦(b) (`train_provider.dart:1782-1792`, one factor from the days since the last workout of ANY kind) and the readiness cut. The prefill (`exercise_card.dart:299-304`) and the overload arrow (`overload_indicator.dart:38`) read `lastWeight` times that factor, never `suggestedWeight`.
- `ProgressionResolver.resolve` (`lib/shared/repositories/plan_engine/progression_resolver.dart`) returns `{}` for phase 1. From phase 2 it takes each lift's most recent session's HEAVIEST set, applies the per-lift decay ⑦(a) by the days since THAT lift, then the graded rule (`gradedProgressionEnabled`, default ON: a beginner in the first 120 days always progresses; else by the day's rep range: at or above the top progress (+5 kg lower body, +2.5 kg upper), within hold, below back off only after two distinct days below), caps at the Epley one-rep max of the undecayed top set, rounds to 0.1 kg. Its output never reaches the Train screen (`_parseExerciseMaps` hard-codes `weight: '0kg'`, `train_provider.dart:498`; `lib/features/train/CLAUDE.md:78`).
- No Edge Function states a next weight (map M6): rule 25 has nothing to pin.

## D1. One rule, a pure function

New file `lib/shared/repositories/plan_engine/next_load.dart`, pure (no Hive, no clock, no Flutter):

- `class LoggedTopSet { String day; double weight; int reps; }`: one logged session's heaviest set, `day` the row's stored IST date string.
- `LoggedTopSet? topSetOf(Map log)`: the resolver's `_topSet` moved here verbatim (load types only, heaviest set, `reps_completed ?? reps`, the top-level fallback for old rows). The resolver calls it.
- `double nextLoad({required String exerciseName, required LoggedTopSet last, required List<LoggedTopSet> sessions, required String? repRange, required bool beginnerLinear, required bool graded, required double decayFactor})`: the resolver's per-lift body moved here verbatim: `base = last.weight * decayFactor`; the graded rule or the fixed 10/5 rule; the Epley cap from `last` (undecayed); rounded to 0.1. `_isLowerBody`, `_backOff`, `_top2DistinctDays` move with it.
- `bool beginnerLinearOf(Map? profile, DateTime now)`: the resolver's profile read as a pure function (raw `fitness_experience == 'beginner'` and `onboarding_completed_at` parsed with `tryParse`, under 120 days).

`ProgressionResolver.resolve` keeps everything it decides itself: the phase-1 guard, the Hive scan, the name and id match, the decay factor (`_detrainingFactor`), its try/catch and telemetry. It calls `topSetOf`, `beginnerLinearOf` and `nextLoad`. Its output must be byte-identical: the existing resolver tests stay green unchanged, plus a parity test that runs the frozen old body (copied into the test as an oracle) and the new one over a generated sweep (lifts upper and lower, reps 0 to 15, ranges null / invalid / `8-12` / `5`, beginner on and off, graded on and off, 1 to 4 sessions with same-day repeats, decay factors 1, 0.925, 0.825, 0.5).

## D2. The Train screen's TRY number, behind the switch

`enable_learned_next_load` in `PlanEngineFlags` (configBox, default OFF, dev-panel toggle only, cleared at sign-out with configBox; the `enable_logged_counts_as_phase_training_day` precedent the design names; a per-device switch is acceptable because the number is shown, never synced).

- `LastPerformanceData` gains `sessions` (every logged session of the lift as `LoggedTopSet`, oldest first, from the same `logsForExercise(exactNameOnly: true)` rows) and `beginnerLinear`. `_getLastPerformance` fills them only when the switch is ON (OFF: empty and false, so the OFF data is the old data plus two empty fields).
- The TRY line, switch ON: `nextLoad(exerciseName, last: the latest session, sessions, repRange: fallbackReps, beginnerLinear, graded: PlanEngineFlags.gradedProgressionEnabled, decayFactor: 1.0)`; no session with load gives no TRY line. Switch OFF: `suggestedWeight` exactly as today.
- **Every phase, free included** (design scope). The phase-1 guard stays in the resolver.
- **No per-lift decay on the Train screen (`decayFactor: 1.0`).** OI-188 (returning user, P1, blocked on the founder's choice of a re-entry rule) owns that question. After a break of any training the TRY line is already hidden by ⑦(b); what 5a leaves as today is a lift skipped for weeks while other training went on: the TRY line starts from its last session. Stated as a limit; the choice is the founder's within OI-188.
- **Name match only**, as the LAST line and the prefill today (`exactNameOnly: true`); the resolver's id match is unchanged.
- **Which set.** The LAST line keeps the FIRST set (what the user did first, the prefill's source); the TRY number starts from the HEAVIEST set, as the plan's rule does. Both are true statements about different things; the plan keeps them as they are.
- **The words stay**: `TRY: 62.5KG × 10`. The arrow icon follows the direction: up when the number is above the last heaviest set, a level icon when equal, down when below (a back-off after two days below the range). Copy and icon go on the founder's words list.

## D3. LAST and TRY must follow new logs and account changes (found while planning)

**Moved by round 1 to its own landing, AS5a-0: `docs/plans/athlete-state-as5a0-last-line-refresh.md`. The text below is v1's, kept for the record.**

`lastPerformanceProvider` is a plain `Provider.family` (not auto-disposed), watches nothing, and is invalidated only by the coach paths (`invalidateWorkoutSurfaces`). Read from the code, not yet seen running: after a workout logged in the app, the LAST line (and with 5a the TRY number) keeps the value read before it until the app restarts, and after a sign-out and another sign-in on the same device it can keep the previous account's values. 5a turns that from a stale "+2.5" into a stale learned number, so it is fixed here, test first:

- T-D3a (behavioural, real Hive): read `lastPerformanceProvider('Bench Press')`, log a new session through `WorkoutWriteService.logExercise`, read again: today expected RED (stale).
- T-D3b: read it as account A, switch the Hive owner and the auth token to B, read again: expected RED (A's values).
- Fix: the provider watches `authUserIdTokenProvider` (returns the empty data on `'<anon>'`, the c4055a pattern) and the workout-write signal the other workout surfaces already follow. Which signal, and whether a log DURING a session must refresh LAST mid-session (OI-376 asks the same question: "decide what LAST means mid-session"), is settled by reading the writers before the build: the prefill reads with `ref.read` at the card's mount, so a mid-session refresh does not move a prefill already drawn.
- If T-D3a or T-D3b is green on the current code (the reading above is wrong), the finding is dropped and the plan says so.

## D4. Not changed

The resolver's output and phase guard, ⑦(a), ⑦(b), the readiness cut, the prefill, the overload arrow, the LAST line, the plan generator (`plan_generator.dart` is not touched), the server. With the switch OFF the TRY line is byte-identical (T4).

## Tests (each red before the code)

- T1 `test/shared/plan_engine/next_load_test.dart`: the rule as literal cases (progress, hold, back-off after two days, one bad day holds, beginner, no or invalid range, the Epley cap, rounding, decay applied to the base and not the cap, a non-load row gives no top set).
- T2 `test/contracts/next_load_resolver_parity_test.dart`: the frozen old resolver body against the new over the sweep in D1, plus the existing `progression_resolver_graded_test.dart`, `progression_resolver_decay_test.dart`, `exlog_exercise_id_behavioral_test.dart` unchanged and green.
- T3 `test/features/train/learned_try_line_test.dart` (widget, real Hive): switch ON, phase 1: the TRY number follows the rule (progress / hold / back-off) from logged sessions; hidden under a session cut; the arrow's direction; 320 dp at text scale 2.0 does not overflow.
- T4 `test/contracts/learned_next_load_flag_off_identity_test.dart`: switch OFF, the TRY text equals `lastWeight + 2.5` for the same fixtures (the cases of `exercise_header_tile_test.dart`, `exercise_media_viewer_test.dart`, `prefill_reps_ceiling_card_test.dart` stay green unchanged).
- T5 `test/contracts/last_performance_refresh_behavioral_test.dart`: T-D3a and T-D3b.
- A pin in `test/contracts/athlete_state_registry_test.dart`: `nextLoad` is defined only in `next_load.dart` and called only by the resolver and the TRY line; `next_load.dart` imports nothing but `models.dart` (for `parseRepRange`).
- Mutants (rule 21): every branch of `nextLoad`, the switch's polarity, `decayFactor: 1.0`, the token watch, the write signal.

## Docs

`docs/architecture/athlete-state.md` (a "Next load" row: one function, its readers, the limits in D2), `lib/shared/repositories/plan_engine/CLAUDE.md` and `lib/features/train/CLAUDE.md` (the TRY line), `docs/ship_dark_pending_review.yaml` (`enable_learned_next_load`, deletion list), `docs/naming_conventions.md` (`nextLoad`, `LoggedTopSet`, `topSetOf`, `beginnerLinearOf`, `enable_learned_next_load`), `docs/blast_radius.yaml` if the new file needs a row, `docs/sot_registry.yaml` (cites of the moved resolver lines; the `last_performance` concept if D3 holds), `docs/architecture/functionality-flow.md` (TRAIN entry for the TRY line), a diagnose doc for D3 if it holds.

## Not in this landing

The progression-rate fact (5a-2). Any per-lift decay or re-entry rule on the Train screen (OI-188, founder). The id match on the Train screen. Showing the plan's `suggested_weight` on the Train screen (`train/CLAUDE.md:78`, founder call). Flipping the switch (its own commit, full x2 review, the founder's go on the words).

## Review log

(rounds recorded here)

- Round 1 (two seats, on v1, 2026-12-22 08:42 IST recorded): both needs-changes (A: 1 P1, 7 P2, 5 P3; B: 2 P1, 8 P2, 7 P3). D3 split out as AS5a-0. For 5a-1 v2: the rep range comes from the schedule row's `rep_range` (the Train screen carries only `reps`, a single number); the TRY reps come from the same top set as its weight; the load-type gate of today stays; a lift whose OWN gap would decay it hides the TRY line (the existing never-shame gate, no new decay); the parity oracle is the whole old `resolve` from `main` over Hive rows; `LoggedTopSet` keeps a DateTime.
- **Founder decision, 2026-12-22 (asked after round 1, both seats' P1):** beginners add weight only when the last session reached the bottom of the rep range (5 reps with no range); otherwise they hold. One rule: the plan's phase-2 starting weights change the same way.
