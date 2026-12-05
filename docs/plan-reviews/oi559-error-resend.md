---
branch: oi559-error-resend
plan: docs/plans/oi559-error-resend.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi559-error-resend-bpass.md
---

# Plan Review - OI-559: re-sent error reports keep their time and type

- **Scope of this merge:** a new queue (`lib/core/services/sync/telemetry_resend_queue.dart`) for failed error
  reports and the wiring in `SyncService`; subscription refresh loses its second, always-refused post; kill switch
  `configBox['disable_telemetry_resend_fix']` (removal OI-560). Diagnose `8c53f1`. Client only: no server, database
  or Edge Function change.
- **Not in this merge:** keeping reports across sign-out (decided: no, privacy), queueing a live `rate_limited` answer
  (decided: no, the server budget is deliberate), a server change.
- **Founder decisions:** the programme of 2026-12-01 ("go with your recommendations": merge each step once the
  required checks and reviews pass, short report after).
- **Blast radius:** platform (`lib/core/services/sync/**`, `sync_service.dart`). Tier L under CLAUDE.md 4.12.6
  (sync): full x2 plan review plus the 4.12.8 loop.
- **Execution mode (decided at batch start):** inline, one worktree (`oi559-error-resend`), reviewers fresh Sonnet.
- **Plan rounds:** 3 context-blind Sonnet rounds, each on the plan after the previous round's folds.
  - R1 (v1): NOT CONVERGED, 14 findings, 4 P1 (a signed-out report filed under the next account; the owner read too
    late; no live user deleting the queue; five offline posts dropping). Folded into v2.
  - R2 (v2): NOT CONVERGED, 13 findings, 2 P1 (the refresh fix would have written two rows; the live guards were not
    testable through the queue). The design was made smaller: no attempt counters, no drops, no drop report, another
    account's entry kept instead of deleted, a live `rate_limited` not queued. Folded into v3.
  - R3 (v3): CONVERGED, no P0/P1, three P2 and two P3 (a per-entry failure that could stick the head, the user
    re-check and the time limit unreachable by tests, the rate-limit reply shape), folded into the plan.
- **Ground truth:** every claim re-read on the code before folding; the first service-level test was written and run on
  the UNCHANGED code and failed as predicted (queue empty after a failed re-send); the server's answer shapes read from
  `log-client-error/index.ts`; the subscription refresh claim verified (the removed post carried no `error_code`).
- **Build-time evidence:** `telemetry_resend_queue_behavioral_test.dart` 52 green, `telemetry_resend_sync_service_
  behavioral_test.dart` 11 green; 3,731 sync and source-reading tests passed on this machine before the first commit and one contract test (no silent debugPrint) failed and was fixed;
  `flutter analyze --no-fatal-infos` 0 warnings and errors; pre-push contract sweep 327 files green; CI green on the
  first head with the plan-generator sweeps run; 59 mutants, all red (diagnose `8c53f1`).
- **B-pass:** accepted. Two seats on the CI-green head `b340b958` (no P0/P1; one P2, several P3), folded in `1a670c6f`;
  a delta seat on the fold (no P0/P1; one P2 test-flake risk, two P3), folded in `3a77b4c3`. Review
  `docs/reviews/oi559-error-resend-bpass.md`, closure `docs/audit/oi559-error-resend-bpass.closure.yaml`.
