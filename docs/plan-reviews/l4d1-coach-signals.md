---
branch: l4d1-coach-signals
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: catastrophic
review_rounds: 8
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4d1-coach-signals-bpass.md
hermes: accepted
hermes_report: docs/audit/2026-12-02-hermes-l4d1-coach-signals.md
---

# Plan Review — Coach/app one rule, Landing 4d-i: the old plateau score goes; coach signals on IST days (OI-538)

- **Scope of this merge:** sub-piece 4d-i of the Landing 4 plan. Migration 197 (`compute_coach_signals_for_user`
  rewritten from its live body: the old body-weight / calorie plateau score returned as NULL, IST day windows, a
  weigh-in after IST today left out, the dropout score floored at 0, `count(id)`; definer, path and grants restated;
  every stored plateau score cleared; an in-transaction self-check), the coach prompt renderer nulling the score on
  entry, `plateau-alert` reduced to the cron auth gate and its telemetry row (`sent: 0`) until 4d-iii, and the app's
  coach snapshot leaving the key out (`AiSnapshotBuilder.coachMemoryForContext`). Diagnose `65d0a1`.
- **Not in this merge:** 4d-ii (the server port of the app's plateau scan), 4d-iii (the plateau push), 4b, 4e, 4f.
- **Founder decisions:** the standing instruction (run the board autonomously; pushes, merges and deploys authorised),
  ruling (g) (the app's e1RM scan is the one plateau definition), the standing rule that coach, pushes and app follow one
  rule, D-1 (quieter than the app is acceptable until 4d-iii, louder is not).
- **Blast radius:** catastrophic (forced by migration 197's SECURITY DEFINER function; `_shared/coach_memory.ts` reaches
  12 bundles). Tier L (schema + EF). Catastrophic gates: hermes (below), the staged review file under `docs/reviews/`,
  a local full suite (`sh scripts/run_full_suite.sh`).
- **Execution mode (decided at batch start):** inline, one worktree per sub-piece, one writer.
- **Plan rounds:** rounds 1-2 over the whole Landing 4 plan; rounds 3-6 over 4d (P1s in the push half, so 4d was split
  into three sub-pieces, CLAUDE.md 4.12.1); round 7 per sub-piece (4d-i: P2 folds `[R7-4d-i]`); round 8: 4d-i
  CONVERGED (no P0 / P1; P2 folds `[R8-4d-i]`).
- **Ground truth:** the live body read before the build (`pg_get_functiondef`, md5 recorded) and again before the apply
  (`md5(prosrc)` = the reviewed fixture's); `compute-coach-signals/index.ts` (the caller), `coach_memory.ts`,
  `plateau-alert/index.ts`, `ai_snapshot_builder.dart`, the 12 importing bundles derived with `deno info`.
- **Deviations from the plan text, decided at build:** the B-pass and hermes folds recorded in the diagnose: the future
  weigh-in left out (not clamped), the dropout floor, plateau-alert reading nothing at all (not "selecting nobody"),
  the renderer nulling the score on entry, the snapshot helper.
- **Build-time evidence:** SQL rehearsal in local docker (cases + clock cases at 02:00 and 12:00 IST, 41 mutants
  killed, on the draft and again on the migration file); Deno whole tree green except the two port-8000 suites that
  fail on this machine only; `flutter analyze` 0 warnings / errors; review CI green on `42acfde0` and `bb29c7d7`
  (sweeps ran); the local full suite on the staged tree before the apply commit.
- **B-pass:** accepted (two seats; `docs/reviews/l4d1-coach-signals-bpass.md`).
- **Hermes:** accepted (HA and HB on the B-pass fold, then the delta seat HD on the hermes fold;
  `docs/audit/2026-12-02-hermes-l4d1-coach-signals.md`). Closure: 27 findings, all terminal
  (`docs/audit/l4d1-coach-signals.closure.yaml`); staged review `docs/reviews/1d67b52b66d9-review.md` (1 P2 by design,
  1 P3 fixed).
- **Live steps (each under the standing authorisation):** migration 197 applied 2026-12-02 13:10 IST outside 02:00-04:00
  IST, copied byte for byte from its reviewed draft, one transaction, ledger entry + live post-check (stored statement
  md5 = file md5; definer, path, ACL; counts only). Then the 12 coach_memory bundles and plateau-alert deployed from
  `main`, and a second counts-only check before 19:00 IST.
