# AS5a-1b: the next weight on the Train screen, from the user's own sessions (plan v3)

Design: `docs/superpowers/specs/2026-12-19-athlete-state-personalisation-design.md` AS5a (lines 203-206), G7 (line 58). Founder go: 2026-12-22 ("5a"). Blast radius: platform (`lib/shared/repositories/plan_engine/**`). Execution mode: inline, its own worktree and branch `as5a1b-learned-try`. v1 is in git history (`cf4a9a00a`); its D3 landed as AS5a-0 (PR 597). Next after this: AS5a-2, the progression-rate fact, its own plan.

**Split by round 2 (CLAUDE.md 4.12.1).** AS5a-1a (`docs/plans/athlete-state-as5a1a-next-load-rule.md`) moves the resolver's rule into one pure file, live and identical. This landing (1b) follows on its own branch: the switch `enable_learned_next_load` (default OFF), the beginner rule and the TRY line. OFF is identical to today, so it can take `ship_dark_build`, provided 1a's parity test stays green over the changed return type; the flip takes the full x2.

## What is there today (verified at `cf4a9a00a`)

- `_getLastPerformance` (`lib/features/train/providers/train_provider.dart`) sets `suggestedWeight = first set's weight + 2.5` of the latest log, for `weight_reps` and `weighted_bodyweight` only. The TRY line (`exercise_last_try_lines.dart`) is its only reader, with the FIRST set's reps, in every phase, free included. It reads through `sessionLastPerformanceProvider` (AS5a-0), so REVIEW WORKOUT keeps the value from before FINISH.
- TRY is hidden while a session cut is active (`showTry`, three call sites: `exercise_card.dart` twice, `exercise_media_viewer.dart` once).
- `ProgressionResolver.resolve` answers `{}` for phase 1. From phase 2, per lift: the most recent session's HEAVIEST set, the per-lift gap decay, the graded rule against the LIBRARY row's `rep_range` (`exercise_selector.dart:1065` -> `plan_generator.dart:235`), the Epley cap of the undecayed set, 0.1 rounding. Its number is shown by the phase preview (`preview_plan_provider.dart:154`, `preview_workout_screen.dart:402-420`) and the coach's Log workout sheet, never by the active workout.
- All 516 `weight_reps` library rows have a valid `lo-hi` range. The reps the plan prescribes are clamped into it (`periodization_engine.dart`, `_applyWave`); a Cut or Maintain accessory is then clamped to 10-15, which is never below `lo` in this library but can pass the top (46 rows end below 10), so such a lift adds weight every session. So a user who does the prescribed reps is never "below the range".
- **The rule can stall (found writing v2; OI-730).** The plan prescribes the middle of the range (8-12 -> 10) or its bottom, and the rule adds weight only at the top (12). Someone who does exactly the prescribed reps holds for ever. D3 answers it on the TRY line.
- No Edge Function states a next weight: rule 25 needs no row.

## D1. Builds on AS5a-1a

`nextLoad` gains `beginnerNeedsReps` and returns `NextLoad {double weight; NextLoadStep step}`. `step` is set in each branch of the rule, never inferred from the weight: a floored back-off returns the base, the Epley cap can return the old weight, and the resolver's base is decayed. The resolver reads `.weight`; 1a's parity test stays and proves it. The reps rule of D3 is a pure `tryRepsOf(NextTry, planReps)` beside `triedRepsText` in `log_exercise_logic.dart` (which parses the plan's reps text; `next_load.dart` keeps its one import). `ProgressionResolver.beginnerLinearNow()` and its `_detrainingFactor` (made public) are the ones the Train screen calls: no second profile read and no second day count.

## D2. Beginners (founder decision, 2026-12-22)

A beginner adds weight only when the last session's top set reached the bottom of the rep range (5 reps with no range); otherwise holds, never backs off. One rule for the plan and the Train screen. It changes live plan weights from phase 2, so it is applied only when the switch is ON (`beginnerNeedsReps: PlanEngineFlags.learnedNextLoadEnabled`, read once per `resolve` and passed by both callers): one switch, one flip.

## D3. The TRY line, switch ON

`_getLastPerformance` decides the weight and the step and `LastPerformanceData` carries them. The provider is keyed by the exercise name, and the plan's reps change by week and live on the card, so the widget calls `tryRepsOf` with its own `fallbackReps`. New field `NextTry? learnedTry` (`{double weight; NextLoadStep step; int topReps; int lo; int hi}`; `lo` and `hi` are 5 and 10 with no range) and `bool learned` (which rule built this value). The widget reads `learned` and never the switch, so a cached value and the widget cannot disagree; the dev panel's toggle invalidates `lastPerformanceProvider`.

- **Same row as LAST** (`logs.last`, exact name). Its heaviest set is the base. No load in that row: no TRY; never an older session.
- **Same types as today**: `weight_reps` and `weighted_bodyweight`; anything else, a missing type included, gives no TRY.
- **A row without a non-empty `sets` list gives no TRY**: its top-level reps are a sum, and LAST shows nothing for it either.
- **Range**: `ExerciseRepository.getByExactName(name)?['rep_range']`, read only when the switch is ON and inside a try (no range on a throw). It is the library value the resolver uses; the bundled library has no two rows of one name, and a community row of the same name can differ (limit). A custom exercise has none: the 10/5 rule.
- **Same flags as the resolver**: `graded: PlanEngineFlags.gradedProgressionEnabled`, `beginnerLinear: graded && beginnerLinearNow()`.
- **A lift away for more than three weeks shows no TRY**: `learnedTry` is null when the gap factor is below 0.925 (22 days and more); LAST stays. Not 8 days: weeks alternate variants on plans of up to 5 days (`periodization_engine.dart:87`), so a lift that is in only one of them is 14 days apart in normal training and would never show a TRY. From 8 to 21 days the TRY builds on the undecayed weight while the phase preview takes 7.5% off: on the founder's words list. No percentage is chosen, so OI-188 stays the founder's.
- **Reps shown** follow the reps the card prescribes today (today: the first set's, which can be a warm-up's):
  - progress and back-off: the plan's reps;
  - hold: the larger of one more than the top set's reps and the plan's reps (after 60 x 4 on a row prescribed 10 it says 10, which is what the card asks), at most the top of the range (or the plan's reps when those are higher, a Cut accessory). This is the way out of the stall: 60 x 10, then x 11, x 12, then 62.5 x 10;
  - no range: the top of the range is 10; a plan text that is not one number is shown as it is.
- `decayFactor: 1.0`: nothing is decayed on this screen. `suggestedWeight` stays the old number in both modes and is read only when `learned` is false.
- The icon follows the weight against the last top set: up, level, down. The words stay `TRY: 62.5KG x 10`.
- LAST, the prefill and the overload arrow do not change. LAST keeps the first set; with a light warm-up first it can read `LAST: 20.0KG x 12` over `TRY: 60.0KG x 10`. The founder's words list for the flip holds: this pair, the icon, the deload undershoot, +5 kg on lower body, the 21-day limit, a beginner's long hold.

## D4. The switch

`PlanEngineFlags.learnedNextLoadEnabled` (`configBox['enable_learned_next_load'] == true`, OFF on a read error). Only writer: a dev-panel toggle beside `_toggleProposals`, through a shared function that writes the key and invalidates `lastPerformanceProvider` (a private State method could not be tested). Listed in `docs/ship_dark_pending_review.yaml`.

## Limits, stated

Dumbbells logged per hand step like a barbell. The Epley cap can give a number no plate makes (5 kg x 8 -> 6.3). A deload week's lighter session becomes the next base, as LAST does today. Names match by `exerciseNameKey` here, id or name in the resolver. After a deload week the TRY continues from the deload's load, about a fifth lower, once per phase (LAST does the same today). The first set at the top weight stands for the session (12, 10, 8 reads as 12), as in the resolver. In a deload week a hold can ask for more reps than the card. Lower-body steps are +5 kg where today's are +2.5. A beginner below the range holds for up to 120 days and never backs off. A change of experience level shows after the next refresh of the provider. The day rollover does not refresh the provider in every path, so the gap is as of the last read.

## Tests (each red before the code)

- T1/T2 are AS5a-1a's; T1 gains the `step` of every case, `beginnerNeedsReps` both ways with and without a range, and `tryRepsOf`; T2 gains switch ON (identical for everyone but beginners below `lo`; identical for all with `graded` OFF).
- T3 `test/contracts/learned_try_behavioral_test.dart` (real Hive, through the provider): each step with its weight AND reps; warm-up first; a beginner below the range; a Cut accessory on 8-12 prescribed 10 and on 5-8 prescribed 10; the 60 x 10 -> 11 -> 12 -> 62.5 x 10 walk over four logged sessions; the lift's own gap at 7, 14, 21 and 22 days; the `disable_graded_progression` kill switch; the library box closed; a row with no `sets`; a latest row with no load; a missing type; a custom exercise; signed out; REVIEW WORKOUT keeps the TRY from before FINISH (`learnedTry` on the kept value).
- T4 `test/features/train/learned_try_line_test.dart` (widget): text and icon per step, hidden under a cut, 320 dp at text scale 2.0.
- T5 `test/contracts/learned_next_load_flag_off_identity_test.dart`: OFF gives `first set + 2.5`, `learned` false, `learnedTry` null; OFF -> ON -> OFF in one container through the toggle's shared function.
- T6 pins in `athlete_state_registry_test.dart`: `nextLoad(` is called only by the resolver and `train_provider.dart`; `next_load.dart` imports only `models.dart`; no `lib/` file outside `plan_engine_flags.dart` and the dev panel spells the switch's key.
- Mutants: each branch of `nextLoad`; reps from the first set; hold without the +1; the +1 without its cap; the gap gate; the type gate; `beginnerNeedsReps` in each caller; the decay flag; the polarity of `learned`; the switch; the toggle without its invalidate; `graded` a constant on Train; `sessions` cut to the last row; `weighted_bodyweight` dropped.

## Docs

`docs/architecture/athlete-state.md` (a "Next load" row with the limits), `plan_engine/CLAUDE.md`, `train/CLAUDE.md` (the TRY rule; its "never a Train input" sentence is true of the active workout only), `docs/ship_dark_pending_review.yaml`, `docs/naming_conventions.md`, `docs/sot_registry.yaml` (`graded_progression`; `workout_surface_invalidation`, which holds the LAST readers: the new fields and the widget), `docs/architecture/functionality-flow.md`, a dated line on OI-188 (TRY is hidden from day 22 of a lift's own gap; the re-entry rule is still open), the comment at `detraining.dart:4`, `docs/plan-reviews/as5a1-next-load.md`.

## Not in this landing

AS5a-2. Any re-entry rule (OI-188). The plan's `suggested_weight` on the active workout. The stall inside the plan's own phase-to-phase weights: that is OI-730, live today and blocked on the founder's choice; it is raised with the flip. The flip itself: its own commit, full x2 review, the founder's go on the words.

## Review log

(rounds recorded here)

- Round 1 (two seats, on v1, 2026-12-22 08:42 IST recorded): both needs-changes (A: 1 P1, 7 P2, 5 P3; B: 2 P1, 8 P2, 7 P3). D3 split out as AS5a-0. For 5a-1 v2: the rep range comes from the schedule row's `rep_range` (the Train screen carries only `reps`, a single number); the TRY reps come from the same top set as its weight; the load-type gate of today stays; a lift whose OWN gap would decay it hides the TRY line (the existing never-shame gate, no new decay); the parity oracle is the whole old `resolve` from `main` over Hive rows; `LoggedTopSet` keeps a DateTime.
- **Founder decision, 2026-12-22 (asked after round 1, both seats' P1):** beginners add weight only when the last session reached the bottom of the rep range (5 reps with no range); otherwise they hold. One rule: the plan's phase-2 starting weights change the same way.
- **v2 (2026-12-22):** every round-1 finding folded, two of them differently from the seats' suggestions, for stated reasons: the range is looked up in the library instead of threaded through `ExerciseData` (it is the value the resolver itself uses, and it is constant per lift, which also answers "the current row's range judged against a past session"); the reps shown follow the step instead of the top set. New in v2: the stall and its answer; the beginner rule under the same switch.
- Round 2 (two fresh seats, on v2): both needs-changes, 0 P0/P1; A 6 P2 and 7 P3, B 2 P2 and 12 P3. Both asked to split. Folded in v3 and in 1a: `step` set per branch, the raw date string kept by the resolver, both kill switches passed, a guarded library read, T2's missing row shapes, reps that follow the card, the stall filed as OI-730. The author's own check of the variant weeks replaced the 7-day gap gate with 21 days (both seats had flagged the 14-day case as unmeasured).
- Confirming pass on v3 (both seats; 1b gets its own round before its build): B 1 P2 (the plan's reps have no way into the provider) and 5 P3, A 3 P3; folded.
