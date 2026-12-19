---
branch: coach-parity-l3d-i
plan: docs/plans/2026-12-01-coach-parity-l3d.md
blast_radius: platform
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-parity-l3d-i-bpass.md
---

# Plan Review — Coach/app one rule, Landing 3d-i: every coach tool date is a real day (OI-538)

- **Scope of this merge:** nine date fields of seven coach tools checked the shape only, so the model could send
  `2026-02-30`. Each now uses the one real-date rule (`_shared/tools/iso_date.ts`, Landing 2b), with the `.refine`
  before `.optional()` and `.describe(...)`. The `invalid_args` details the model reads are built by one exported
  function, `invalidArgsDetails` (the first three `{path, message}` issues, as before). Server only; deployed with
  `ai-proxy` (the only bundle that imports the tools) right after the merge.
- **Not in this merge:** 3d-ii (the app accepts exercise names) and 3d-iii (the server texts), each on its own
  branch and record; Landing 4.
- **Founder decisions:** the standing instruction of 2026-11-30 (run the board autonomously; pushes, merges and
  deploys for this work authorised) and ruling (c), coach and app follow one rule.
- **Blast radius:** platform (`scripts/blast_radius_from_diff.dart` over the changed paths). Tier L: an Edge
  Function tool schema changes.
- **Execution mode (decided at batch start):** inline, one worktree per piece, one writer.
- **Plan rounds:** 4 context-blind Sonnet rounds on code read at `97a6fa2a` (the frozen `review-l3d` worktree),
  each on the plan after the previous round's folds. Landing 3d as a whole did not converge in rounds 1 and 2 (P0
  and P1 findings in the server-text and exercise-name parts), so it was split into 3d-i, 3d-ii and 3d-iii by
  CLAUDE.md 4.12.1. The date part:
  - Round 1: one finding (P1 [R1-8]): a `.refine` after `.optional()` runs on `undefined` and refuses every
    omitted date; `logMealByText` already refuses a non-today date (dropped from the list, nine fields remain);
    `zodToGemini` unwraps `ZodEffects`. Folded.
  - Round 2: the nine fields, their paths and refine-before-optional VERIFIED; P3: a value that fails the regex
    still runs the refine (two issues). Folded.
  - Round 3: 3d-i CONVERGED. P3s folded: a bare `.regex(ISO_DATE)` says only "Invalid" (each regex now carries
    a message), the model sees the first three issues, the both-range-fields case (four issues, three kept) is
    pinned, `zodToGemini.ts:44-52` cited.
  - Round 4 (on v4, 3d-i re-verified against zod 3.25.76): CONVERGED again. Two P3s: (1) a guard
    `!ISO_DATE.test(v) || isRealCalendarDate(v)` would give a malformed date one issue instead of two: NOT taken,
    the shape message first tells the model what is wrong, and both are pinned; (2) `zodToGemini.ts:30-34`
    declares every optional field `nullable: true` while `tool-loop.ts:536` hands the args to zod unchanged and
    `.optional()` refuses `null`: true, measured, and true of every optional field of every tool, not only dates.
    It is a declaration-vs-validator contract, so it goes to 3d-iii, which rewrites the declaration output
    (plan section 3d-iii, round 5 onward), not to this piece.
  The findings of rounds 1-3 are in the plan's appendix; round 4's in the 3d-ii / 3d-iii records.
- **Ground truth:** every claim was re-read on the code before folding; the build measured the client side
  (diagnose `b4d2e6`): Dart's `DateTime.parse` rolls `2026-02-30` to 2026-03-02.
- **Build-time evidence:** `deno check` on `ai-proxy/index.ts` and `ai-media-proxy/index.ts` clean; the new Deno
  file 36/36; the whole `supabase/functions/` tree 2004 passed, 2 failed, both the known `AddrInUse` on port 8000
  of this VPS (`future-prediction`, `re-engagement`: module-scope `serve()`, not in this diff); six mutants, all
  red (diagnose `b4d2e6`).
- **B-pass:** three seats on `f9583a87` (CI green): no P0/P1; P2s and P3s folded, including one real defect
  (`rescheduleWeek.weekStart` not checked to be a Monday). Delta seat on the fold commit `48231be7`: two P3s, one
  test-only fold. Verdict ACCEPTED. Review `docs/reviews/coach-parity-l3d-i-bpass.md`.
- **Deploy (2026-12-01 13:48 IST):** `ai-proxy` v118 from main `db5ca20c` (3c and 3d-i together; the previous live
  payload, from `cc8100aa`, is the rollback), `verify_jwt` false as before; boot-verified with an anon Bearer (the
  module's own 401 "Invalid or expired token", not a 503). Recorded on the 3d-iv branch.
