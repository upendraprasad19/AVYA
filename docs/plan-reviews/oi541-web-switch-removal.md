---
branch: oi541-web-switch-removal
plan: docs/plans/oi541-web-switch-removal.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
---

# Plan Review - OI-541: remove the web sign-out kill switch and its OFF path (programme step 8)

- **Scope of this merge:** delete `migrationBox['disable_web_wipe_without_delete']` and everything that reads it
  (`HiveUserSession.webWipeKillSwitchKey` / `isWebWipeKillSwitchOn`, the `!isWebWipeKillSwitchOn` half of the wipe decision, the
  `disabled` parameter of `shouldReloadForSignOut` / `attachCrossTabSignOutReload` and its wiring in `SupabaseService`), the OFF-path
  tests, and the switch's rows in the docs; close OI-541. The web wipe-without-delete and the cross-tab reload become unconditional,
  which is what every device runs today (the key has no writer). Native delete untouched. Client only.
- **Not in this merge:** OI-526's other gaps (programme step 9), account deletion, `_wipeBoxWithoutDelete` itself, the web deploy.
- **Founder decisions:** the programme of 2026-12-01 ("go with your recommendations": merge each step once the required checks and
  reviews pass, short report after); the two live-web device checks of OI-526 piece 1 passed on 2026-12-01 (OI-526 "Device checks of
  piece 1", OI-541 "Preconditions"); 2026-12-02: device checks are bunched at the end.
- **Blast radius:** platform (`lib/core/services/hive_user_session.dart` is platform in `docs/blast_radius.yaml`; the other two lib
  files are account by `lib/core/services/**`). Pipeline: plan review x2, the 4.12.8 gate loop, B-pass, merge via `land_pr`.
- **Execution mode (decided at batch start):** inline, one worktree (`oi541-web-switch-removal`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (v1): two seats, no P0, one P1 (an unused import left by removing T6), three P2 (a compile error is not a
  mutation proof; the commit trailers; the SoT mapping uncounted), a wrong base SHA; round 2 (v2): one seat, CONVERGED, one
  mechanical P2 (a registry range, `19-29` at `sot_registry.yaml:19937`, does move to `18-28`). All folded into the plan.
- **Ground truth:** every reference (`git grep` over the whole tree), the callers of both functions, the import use, the test file,
  `hive_service.dart` / `setUpHiveForTests` behaviour for T5' and T9', the commit-msg rule (`refactor(` is outside the diagnose
  rule), the blast-radius yaml and the registry cites were re-read by the reviewers against the code at `d22dedfa`.
- **Build-time evidence:** to be added with the B-pass.
