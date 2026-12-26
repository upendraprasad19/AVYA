---
branch: oi606-apply
date: 2026-12-19
plan: docs/plans/oi606-drop-plateau-risk-score.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/9a1c71a53984-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-19-hermes-oi606-drop-plateau-risk-score.md
---

# Plan-review record: migration 215, removing coach_memory.plateau_risk_score (OI-606 records PR)

- **Plan:** `docs/plans/oi606-drop-plateau-risk-score.md` (two context-blind review rounds, converged; record of the code half `docs/plan-reviews/oi606-drop-plateau-score.md`). No design is added here: the applied file is the reviewed draft of PR #574 byte for byte (cmp equal, checked again by this commit's staged review seat).
- **Review rounds, stated as they happened:** (1) and (2) the plan rounds of PR #574 (3 P1 folded in round 1; round 2 converged). The SQL did not change after round 2 except the DRAFT header line (B-pass F2 of PR #574), which is a comment.
- **Founder go:** chat 2026-12-19 ("Yeah, let's do it"), covering the schema change and its live apply once reviewed and rehearsed; the founder approved the apply's confirmation at the screen ("I'm at screen").
- **Live order, as it happened:** `compute-coach-signals` v25 deployed from `649ec49c1` (main, PR #574) about 14:50 IST, previous version v24, payload archived `backups/edge_function_payloads/compute-coach-signals/v25_649ec49.json`; number 215 minted; the draft copied (cmp identical) and the copy rehearsed in local docker (4 scenarios green, 10 of 10 mutants killed); live read before (0 of 60 rows holding a value, body md5 `5a4599c6…`); a first apply call expired unconfirmed and changed nothing (read back); applied 2026-12-19 16:26 IST (schema_migrations version 20261219105638).
- **Ground truth after:** column absent; `TABLE(dropout_risk_score real, pro_upgrade_probability real)`; body md5 `25e00197763741d86ea15ed020256815`, equal to the file's body; ACL `{postgres=X/postgres,service_role=X/postgres}`, anon and authenticated cannot execute; 60 users return one row each; one run of the cron job's own command: HTTP 200, processed 21, failed 0.
- **Staged review (B-pass):** `docs/reviews/9a1c71a53984-review.md`.
- **Hermes:** `docs/audit/2026-12-19-hermes-oi606-drop-plateau-risk-score.md` (run on PR #574's diff plus this draft, before the apply; L1 L14 L21 L22 L23 L35, 0 above P3).
- **Undo:** the inline rollback block at the end of migration 215.
