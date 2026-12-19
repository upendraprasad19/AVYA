---
branch: coach-unknown-marker
plan: docs/plans/coach-unknown-marker.md
blast_radius: platform
review_rounds: 2
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-unknown-marker-bpass.md
---

# Plan Review - programme step 6d-iii: the coach reads a logged meal's unknown marker (OI-587)

- **Scope of this merge:** `AiSnapshotBuilder._getMealsToday` adds `unknown_fields` (the ENTRY set, through the one normaliser, only when non-empty) to a `meals_today` row; one manual sentence, `PARITY_MANUAL_NEW.unknownValues` in `supabase/functions/_shared/captain_manual.ts` (a parity pair, empty OFF text in `parity_text_legacy.ts`); the tests, the `fn:ai-proxy` row in `coach-one-rule.md`, the marked-lunch fixture, the SoT, snapshot-contract and nested-CLAUDE.md rows, diagnose `c3f7d1`, bug class 2.190's third instance, the closure ledger.
- **Not in this merge:** the live `ai-proxy` deploy (the founder's own go), the unit (step 7), the removal of the creation switch (OI-617), the device check. No migration, no schema change, no live write.
- **Founder decisions:** the programme of 2026-12-01; decision 1 ("a blank value is shown as unknown, never as zero").
- **Blast radius:** platform, by the classifier on the real file list (`captain_manual.ts`, `parity_text_legacy.ts`, `supabase/functions/CLAUDE.md`; `ai_snapshot_builder.dart` is account). The full x2 review applied: the client key and the manual pair are live by default, not a default-OFF kill switch (not the ship-dark tier). Rollback: the OFF text is empty so `DISABLE_COACH_PARITY_TEXT_RULES` restores the pre-6d-iii manual bytes, but it reverts every 3d-iii pair; the narrow rollback is the previous `ai-proxy` payload.
- **Execution mode (decided at batch start):** inline, one worktree (`coach-unknown-marker`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (two seats on the first draft, 0 P0, 3 P1, 9 P2: `ai-media-proxy` does not read the manual, the mixed-meal wording, the one-path `test:` grammar of the registry row, the M10 and M12 fixtures, the rollback wording); round 2 (two seats on the post-round-1 plan, 0 P0, 2 P1, 6 P2: Hive iteration is key order so the row order of the leak test had to be measured and asserted, the typeless meal and the `snacks` slot cannot come from `logMeal` as written, the single-literal form of the manual value, the exact registry row, the ledger rows); no scope growth in either round, so the unit was the right size.
- **Ground truth:** the manual template and the OFF/ON goldens applied in a scratch copy and run (OFF byte-identical to the pre-3d-iii golden in all 8 variants, ON one blank line either side), the registry test run with the proposed row, the snapshot-paths test run with the patched builder, `loggedRowsForDate` iteration order measured on real Hive, the import graph of the manual grepped (`ai-proxy` and `weekly-report` only), `editLog` clearing the entry key with the items keeping theirs run.
- **Build-time evidence:** 10 + 5 tests, the 18 mutants all red (M5 survived its first test and was fixed; M10 red only through the ON order test, its first attempt was malformed and redone), 217 tests of the 12 other files that read the builder green, whole-project `flutter analyze --no-fatal-infos` and the gate loop before the review dispatch (recorded in the B-pass file), CI through `land_pr --ci-only`.
