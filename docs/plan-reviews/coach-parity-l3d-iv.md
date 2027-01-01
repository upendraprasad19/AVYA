---
branch: coach-parity-l3d-iv
plan: docs/plans/2026-12-01-coach-parity-l3d.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-parity-l3d-iv-bpass.md
---

# Plan Review — Coach/app one rule, Landing 3d-iv: a `null` the declaration allows is not refused (OI-538)

- **Scope of this merge:** the Gemini declaration of every coach tool marks each optional field nullable
  (`zodToGemini.ts`), but the tool loop validated the model's args as sent and `.optional()` refuses `null`, so a
  `null` for any optional field of any tool was an `invalid_args` round. `runToolLoop` now validates
  `nullAsAbsent(tool.schema, call.args)` (new `_shared/tools/null_as_absent.ts`): a `null` on an optional or
  defaulted, non-nullable field is left out. Server only; deployed with `ai-proxy` (the only bundle that imports the
  tool loop) right after the merge.
- **Not in this merge:** 3d-ii (the app accepts exercise names) and 3d-iii (the server texts), each on its own branch
  and record; Landing 4.
- **Founder decisions:** the standing instruction of 2026-11-30 (run the board autonomously; pushes, merges and
  deploys for this work authorised) and ruling (c), coach and app follow one rule.
- **Blast radius:** platform (`scripts/blast_radius_from_diff.dart` over the changed paths). Tier L: the Edge
  Function tool loop changes.
- **Execution mode (decided at batch start):** inline, one worktree per piece, one writer.
- **Plan rounds:** 3 context-blind Sonnet rounds on this piece (Landing 3d plan rounds 4, 5 and 6, code read at
  `97a6fa2a`), each on the plan after the previous round's folds:
  - Round 4 (P3, while reviewing 3d-i): `zodToGemini.ts:30-34` declares every optional field `nullable: true`, the
    loop validates `call.args` unchanged, `.optional()` refuses `null`. Measured true; placed with 3d-iii.
  - Round 5 (measured over every tool schema: one `.default`, one `.nullish`, no preprocess / transform / union /
    coerce): split out as its own piece 3d-iv (not text, no 3d-ii dependency). P2s folded: return a NEW object
    (`call.args` is logged on `invalid_args` and sits in the model turn); a `.nullish()` field keeps its `null`
    (tested by `parsed.data.field === null`); `isOptional()` / `isNullable()` run refinements, so the walk is in
    try/catch and falls back to the args; a loop-level test through `runToolLoop`.
  - Round 6: 3d-iv CONVERGED. P3s folded: the walk unwraps the real shape (`createCustomTemplate.days` is
    `ZodEffects` over `ZodArray` over `ZodObject`); a removed key is OMITTED, never `undefined` (zod keeps an
    `undefined`-valued key); a non-plain-object input is returned unchanged; the throwing-schema test uses
    `z.any().refine(() => { throw })` so `isOptional()` reaches the refine.
- **Ground truth:** every claim was re-read on the code before folding; the build re-measured the safeParse site
  (`tool-loop.ts:540` after the change) and showed the refusal itself (the tests assert the old args fail
  `safeParse`).
- **Build-time evidence:** `deno check` on `ai-proxy/index.ts` clean; the new Deno file 9/9; the whole
  `supabase/functions/` tree 2016 passed, 2 failed, both the known `AddrInUse` on port 8000 of this VPS
  (`future-prediction`, `re-engagement`: module-scope `serve()`, not in this diff); seven mutants, all red
  (diagnose `c8e1f4`).
- **B-pass:** three seats on `ba97558e` (CI green): no P0/P1; five findings folded (the log of the args as sent, wrapper
  depth / Default / nested-object recursion, an unknown key kept, inherited key names, a record reference), three
  equivalent mutants recorded. Delta seat on the fold `19181f20` (head `f454b478`, CI green): 7 mutants, all killed; one P3
  (the `__proto__` comment was wrong; the copy is now written with `Object.defineProperty`), folded. Verdict accepted.
  Review `docs/reviews/coach-parity-l3d-iv-bpass.md`.
