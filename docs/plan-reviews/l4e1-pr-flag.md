---
branch: l4e1-pr-flag
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e1-pr-flag-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-i-a, a PR is valued by the app's rule on the server (OI-538)

- **Scope of this merge:** piece 4e-i-a of the Landing 4 plan ("### 4e-i split" and "### 4e-i-a normative spec,
  round 2, converged", with its round-2 folds F-P1..F-P8 and F-R1..F-R7). Diagnose `4e1a7c`.
  - `_shared/pr_value.ts` (the port and `loadExerciseValues`), `plateau_scan.ts` `restoredLogOf` extracted.
  - `getPRTimeline`, `getExerciseHistory`, `pr-detection`, `i-see-you-callout`, `future-prediction`.
  - Two tool-text parity pairs; the ON golden re-captured.
  - The 4b-ii-b live record (diagnose `4b2b9e`), written after that merge's deploy.
- **Not in this merge:** 4e-i-b (the app's PR flag for every type, rescan, snapshot, morning-alert), 4e-ii, 4e-iii, 4f.
- **Founder decisions:** ruling (c) (one rule for coach, pushes and app), the standing instruction (pushes, merges and
  deploys are authorised).
- **Blast radius:** platform (EF + `_shared`, no schema).
- **Execution mode (decided at batch start):** inline, one worktree, one writer.
- **Plan rounds:** round 1 (seats P and R) found two P1 (no `exercise_name` in the read, so every cardio exercise read
  as seconds; a flagged cardio row valued by its own distance where the app gives null). Both came from readers valuing
  rows from their own reads, so round 2 was a redesign: one loader restores the exercise's history as the app does and
  every reader takes its values from it. Round 2 (seats P and R on the redesigned spec) converged with no P0/P1; its P2
  and P3 findings are the folds in the plan.
- **Ground truth:** the seats read every cited app line on `main`; the live row counts per (user, exercise) and the two
  cron bodies (`{}`) were read live (read-only) before the spec was final.
- **B-pass:** seats A and B on `4e2f847c` (PR CI green), each in its own detached worktree; seat C on the fold commit `f2d449c2`; 19 findings, one P1 (seat C: the callout's night), all closed with tests and red mutants; verdict accepted (`docs/reviews/l4e1-pr-flag-bpass.md`, ledger `docs/audit/l4e1-pr-flag.closure.yaml`).
