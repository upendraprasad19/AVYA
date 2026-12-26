---
branch: l4b1-rank-rules
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 6
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4b1-rank-rules-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4b-i, the rank rules match on both sides (OI-538)

- **Scope of this merge:** piece 4b-i of the Landing 4 plan (section "## 4b", with its "4b-i round 5 folds" and the
  "Round 6" sub-block, which supersede the bullets above them). Diagnose `4b1e7d`.
  - The app (`rank_rules.dart`, `rank_service.dart`, the two display readers, the dev sim) and the nightly cron
    `evaluate-rank-promotions` promote by one rule each:
    - the MCPO gap in whole IST days (ruling e);
    - weeks of service from `onboarding_completed_at` (decision 2);
    - the cron's streak gates only while 4a's `streakIsCurrent` holds;
    - completion through 4c's week-row port, read lazily.
  - `future-prediction` reads the same completion port.
  - Lt is in the ceremony text, and the gate text is fixed.
  - The cron gains a clock seam, a strict body and a dry run.
  - The B-pass round adds the post-restore catch-up (`DayRolloverObserver`).
- **Not in this merge:** 4b-ii (`getPromotionStatus`, the snapshot's rank keys, the captain manual), 4d-iii, 4e, 4f.
  OI-565 tracks the `longest_gap_days` column, which nothing reads now.
- **Founder decisions:** the standing instruction (run the board autonomously; pushes, merges and deploys are
  authorised), ruling (c) (one rule for coach, pushes and app), ruling (e), and decision 2.
- **Blast radius:** platform (`blast_radius_from_diff`): Edge Functions, `_shared`, core services. Tier L (EF). No
  migration, no SECURITY DEFINER, so no hermes or staged review.
- **Review rounds (6):**
  - **Rounds 1-4** reviewed the whole of 4b. Round 4 found a P1 and five design P2s, so 4b was split into 4b-i and 4b-ii.
  - **Round 5** used two seats on `e656314d` (S server, A app). It folded R5-S1 (the cloud last-day read), R5-A1 (the
    write guard) and R5-A6 (the sim stamp), among others.
  - **Round 6** used seats S6 and A6 on the folded plan and CONVERGED with no P0 or P1. It folded R6-S1 (the two-step veto
    ask), R6-S2 (the lazy memo per window) and R6-S3 / A6-F2 / A6-F3 (stamps: present-but-unreadable is not eligible,
    absent falls back to `created_at`).
  - Every round's claims were checked against the code and the live schema (counts only); `ground_truth_verified`.
- **Build:**
  - 17 server and 12 app mutants were red (diagnose).
  - The whole-project analyze showed 0 warnings.
  - The Deno tree was green, apart from the two known port-8000 suites, which are VPS-only.
  - CI on PR 392 was green on `c288aa84`, with the sweeps run.
- **B-pass:** two context-blind seats on `c288aa84` found 10 findings, none P0 or P1. All are fixed in `9347653e`, with
  7 more mutants, all red. The verdict is accepted (`docs/reviews/l4b1-rank-rules-bpass.md`). The closure ledger is
  `docs/audit/l4b1-rank-rules.closure.yaml` (18 of 18 terminal).
- **Deploy after the merge, from `main`:**
  1. `evaluate-rank-promotions`, with a dry run first (`{"dry_run": true}`, counts only).
  2. `future-prediction`.
  3. `proactive-coach-promotion` (it imports `rank_engine.ts`).
  4. `ai-proxy` (its tools import `rank_engine.ts`).
  The payload archives in `backups/edge_function_payloads/` are the rollback.
