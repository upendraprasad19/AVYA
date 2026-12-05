---
branch: gate50-pattern-decode
plan: docs/plans/gate50-pattern-decode.md
blast_radius: feature
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/gate50-pattern-decode-bpass.md
---

# Plan Review — Gate 50 / Gate 8 read their forbidden patterns decoded; the 8 hits they hid

- **Scope:** `scripts/forbidden_patterns_lib.dart` (the one reader), Gate 50, Gate 8 and the Gate 8 mirror on it; four
  registry values rewritten; allow_files with reasons for H2/H3/H5/H6/H7/H8; H4 retired; the Profile water dot fixed
  (d2f7b8). Diagnoses c4e9a1, d2f7b8. OI-554 filed (the shim callers).
- **Found by:** Landing 3d-iii's commit (a false positive of the broken pattern), OI-538 run, board task x2.
- **Blast radius:** feature (`scripts/blast_radius_from_diff.dart` over the changed paths). Tier M (a gate change).
- **Execution mode:** inline, one worktree.
- **Plan rounds:** R1 (3 P1: four single-backslash values would fail a strict decoder; a missed hit in
  `sync_nutrition.dart`; Gate 8 and its mirror share the defect with a different shape; 4 P2: lib extraction for the
  ledger, the water source-grep list, the open question answered, shim defaults) folded; R2 CONVERGED (2 P3: keep the
  `best_single_set_duration` pattern with a corrected reason; diagnose notes on Gate 8's old blind spots), folded.
- **Ground truth:** every hit re-verified by the reviewers by file:line; the decoded hit set equals the probe's; the
  escape inventory recounted on the file.
- **Build-time evidence:** both gates and the mirror report exactly the planned hits before the registry changes and
  none after; 29 tests across five files green; 11 mutants, 10 red, 1 equivalent (removed).
- **B-pass:** accepted. One seat on the CI-green head `c6bb145e` (3 P2, 1 P3), folded in `af456ea0`; a delta seat on the
  fold (converged; 1 P2, 2 P3), folded and mutated red. Review `docs/reviews/gate50-pattern-decode-bpass.md`, closure
  `docs/audit/gate50-pattern-decode-bpass.closure.yaml`.
