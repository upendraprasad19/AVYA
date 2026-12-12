---
branch: l4d2-plateau-scan
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 8
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4d2-plateau-scan-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4d-ii, one plateau scan on the server (OI-538)

- **Scope of this merge:** piece 4d-ii of the Landing 4 plan (section "## 4d", sub-section "4d-ii" with its
  `[R7-4d-ii]` and `[R8-4d-ii]` folds). Diagnose `7b3e9d`.
  - `_shared/plateau_scan.ts`: the server port of the app's plateau scan (the coach insight's
    `flatCompoundLifts(recentWithinDays: 14)` behind the readiness gate, in `pickPlateauLift` order) over the rows the
    app holds after a sync-domain restore.
  - Migration 198 (applied before the code, 2026-12-02): `exercise_library.exercise_types` and the cue columns.
  - `weekly-report`: the STRATEGIC tone follows the port (founder ruling (g)); the old no-PR / flat-weight rule is gone.
  - B-pass round: community names, the read labels, the lazy tone, case F.
- **Not in this merge:** 4d-iii (the plateau push), 4b-ii, 4e, 4f.
- **Founder decisions:** the standing instruction (run the board autonomously; pushes, merges and deploys are
  authorised), ruling (c) (one rule for coach, pushes and app), ruling (g) (the app's scan is the one plateau).
- **Blast radius:** platform (`blast_radius_from_diff` over the branch's paths; migration 198 has no SECURITY DEFINER).
  Tier L (schema + EF). Gates: the gate loop, PR CI, B-pass, this record, the closure ledger.
- **Execution mode (decided at batch start):** inline, one worktree per sub-piece, one writer.
- **Plan rounds:** rounds 1-2 over the whole Landing 4 plan; rounds 3-6 over 4d (split into three sub-pieces, CLAUDE.md
  4.12.1); round 7 per sub-piece (4d-ii: P2 folds `[R7-4d-ii]`); round 8: 4d-ii converged (no P0 / P1; P2 folds
  `[R8-4d-ii]`).
- **Ground truth:** the live library read before the migration (936 rows, 872 active, none of the three columns), the
  migration applied as the reviewed draft byte for byte, counts after (872 of 872 active rows typed); the app's code is
  the reference the parity test runs, not a copy.
- **Deviations from the plan text, decided at build:** the B-pass folds recorded in the diagnose (community names never
  compound on the server; an empty library and any failed or cut read unavailable; the tone order in
  `toneInstructionFor` with the scan run last; read labels only in logs).
- **Build-time evidence:** Deno `plateau_scan_test.ts` and `weekly-report/` 63 tests; the whole Deno tree green except
  the two port-8000 suites that fail on this machine only; the Dart parity test 8 tests under `TZ=Asia/Kolkata`;
  `flutter analyze` 0 warnings / errors; 18 mutants red in the final run; review CI green on `b5c393a2` (sweeps out of
  scope for the diff) and on the head before the merge.
- **B-pass:** accepted (three seats; `docs/reviews/l4d2-plateau-scan-bpass.md`). Closure: 20 findings, all terminal
  (`docs/audit/l4d2-plateau-scan.closure.yaml`).
