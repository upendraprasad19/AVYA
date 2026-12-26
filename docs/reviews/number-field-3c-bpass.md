---
reviewed_at: 2026-12-14T23:08:06+05:30
staged_against: 2f567724d
branch: number-field-3c
blast_radius: account
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, function_exception_swallow]
findings_count: 4
verdict: accepted
verdict_note: 0 P0/P1; the P2 fixed in this PR and mutation-proven; nit 1 fixed; nits 2 and 3 accepted with reasons
---

# B-pass: the coach Log workout sheet on a planned day (PR 523, number-field 3c-0)

This was a context-blind review of `git diff origin/main...HEAD` at `2f567724d`, with CI green on that head. The reviewer ran 9 mutants in a copy of HEAD and never touched the worktree. 7 turned red and M7/M8 survived (Finding 1).

The reviewer checked these and found them clean:
- Train call-site equivalence against the old `_parseRepsMidpoint`, on ten inputs read from the code.
- Every other reader of the plan row's `sets` / `reps` / `suggested_weight` in `lib/` and `supabase/functions`.
- The sweep import scope.
- All 13 shifted SoT ranges, with anchors re-read at HEAD.
- The test fixtures, which are now in the writer's shape.

## Finding 1 (P2, guard_without_its_mirror): the Train `?? 8` was unpinned
- **file:line:** `lib/features/train/screens/active_workout/exercise_card.dart:288`, `:844`, `:911`
- **claim:** Three call sites wrote `planRepsPrefill(...) ?? 8`. Changing either `?? 8` to `?? 0` left 504 train and widget tests green, so an AMRAP or timed row could silently prefill 0 reps.
- **fix:** One function, `trainPlanReps(reps) => planRepsPrefill(reps) ?? 8` (`log_exercise_logic.dart`), is now the card's only reps reader. `test/train/plan_reps_prefill_test.dart` adds two tests: a pure one (AMRAP, 30s and empty give 8; a range and a number pass through), and a presence pin (`trainPlanReps(` appears exactly 3 times in the card, and a bare `planRepsPrefill(` does not appear).
- **mutation:** `?? 8` to `?? 0` inside `trainPlanReps` turns 1 test red. A site restored to `planRepsPrefill(...) ?? 0` turns 1 test red.
- **status:** fixed

## Nit 1: an orphan doc comment
- **file:line:** `exercise_card.dart` (above `didChangeDependencies`)
- **claim:** The `_parseRepsMidpoint` doc comment was left behind and attached to an override.
- **status:** fixed (deleted)

## Nit 2: `planWeightText` blank for 0, negative or non-finite; `60.0` reads `60`
- **claim:** This is a behaviour change. The diagnose doc states it, and it matches the Train card's `formatWeightDisplayValue`.
- **status:** accepted (intended)

## Nit 3: a numeric `sets` / `reps` is rounded
- **claim:** `8.5` would show 9. The writer (`PlannedExercise.toMap`) stores sets as an int and reps as text, so no stored row hits this.
- **status:** accepted (no writer emits a fraction)

## Founder triage notes
Self-triaged under the founder's standing authorisation. Nothing needs a founder decision.

## Tuning entry
- **2026-12-14** - blast-radius account - 4 findings; 0 false_alarm; tuning: none (a `?? default` that keeps a moved helper's old result belongs inside one named function, where a single test pins it, rather than repeated at each call site).
