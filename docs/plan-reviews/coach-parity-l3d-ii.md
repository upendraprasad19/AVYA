---
branch: coach-parity-l3d-ii
plan: docs/plans/2026-12-01-coach-parity-l3d.md
blast_radius: account
review_rounds: 8
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-parity-l3d-ii-bpass.md
---

# Plan Review — Coach/app one rule, Landing 3d-ii: the app accepts exercise names from the coach (OI-538)

- **Scope of this merge:** the coach has no library ids, so it sends exercise names. One lookup,
  `SwapService.resolveCoachExercise` (= `targetRow`): the three id steps unchanged (blank input now null), then the name
  steps in the pickers' same-name order through `exerciseDuplicateKey`. `createTemplate` resolves every exercise before
  any write, stores the resolved id and name, refuses `unknown_exercise`, and runs the OI-358 check on the resolved names.
  The two swap cards show "not in your exercise library" when the lookup finds nothing. Client only; reaches users with
  the next APK / web build.
- **Not in this merge:** 3d-iii (the server texts that tell the model to send names), 3d-v (the chat suffix), Landing 4.
- **Founder decisions:** the standing instruction of 2026-11-30 (run the board autonomously; pushes, merges and deploys
  for this work authorised) and ruling (c), coach and app follow one rule.
- **Blast radius:** account (`scripts/blast_radius_from_diff.dart` over the changed `lib/` paths). Tier L by size and
  reach (six product files, the swap write and template creation).
- **Execution mode (decided at batch start):** inline, one worktree per piece, one writer.
- **Plan rounds:** 8 context-blind Sonnet rounds on the Landing 3d plan (code read at `97a6fa2a`), 3d-ii in scope in
  every one; each on the plan after the previous round's folds.
  - Rounds 1-2: P0/P1 in the whole landing, so it was split (3d-i .. 3d-iv); for this piece: the swap target and
    `createTemplate` named, the three callers of `targetRow`, strictly-additive id steps.
  - Round 3: the custom match by exact case-sensitive name; the refusal before any write; the cards' fallback.
  - Round 4: names compared through `exerciseDuplicateKey`, not `trim().toLowerCase()`; `exerciseName` before the id as
    a name; curly-apostrophe fixtures for library and community rows.
  - Round 5: the stated step-2 exception (a custom named exactly like the id); two passes, name before alias; the skip
    rule kept; one resolved list for the write and the check.
  - Round 6: the empty-key guard; the step-4 row filter and id fix-up; the cards stop consulting `_resolveExerciseName`;
    the fixture seeds; the second-box mutant on the static walk.
  - Round 7: CONVERGED. P2s folded: the empty-key guard moved to the top (an id-less custom matched `''`, verified); a
    name-vs-id collision fixture; P3s (shared row filter, null-or-empty id fix-up, two-pass step 6, cached keys).
  - Round 8 (the round-7 folds only): CONVERGED. One P2 (a positional key list would lose the name/alias boundary): not
    applicable to the build, which caches keys per STRING (`cachedExerciseDuplicateKey`), not per row; P3s folded
    (blank-name fixtures at steps 4 and 6; no claimed cache mutant).
- **Ground truth:** every claim re-read on the code before folding; the build measured the empty-string hit, the 27
  fixtures that needed seeding, and every mutant.
- **Build-time evidence:** `flutter analyze` 0 warnings / errors; every test file reaching the changed paths green; the
  new lookup file 28/28; 22 mutants, 21 red, 1 equivalent (diagnose `d7a3e9`).
- **B-pass:** three seats on `87746978` (CI green): no P0/P1; 13 findings (six test gaps, one disclosure gap, a clip of
  the refusal text, one label for both cards, record fixes) folded, two recorded as decisions; nine mutants red. Delta
  seat on the fold (at `93d10307`): 3 findings (the refusal clip's three clauses unpinned; the footer's "by name"; a
  blank name quoted as `""`), folded, six mutants red. Verdict accepted. Review `docs/reviews/coach-parity-l3d-ii-bpass.md`.
