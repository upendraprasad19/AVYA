---
branch: oi606-drop-plateau-score
date: 2026-12-19
plan: docs/plans/oi606-drop-plateau-risk-score.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/c01a5fb83-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-19-hermes-oi606-drop-plateau-risk-score.md
---

# Plan-review record: OI-606 PR 1, the code half of removing plateau_risk_score

- **Founder go:** chat 2026-12-19 ("Yeah, let's do it"), after the park reason was shown not to hold pre-launch. It covers the live apply of the drop once reviewed and rehearsed (§4.3 per-action go for this one schema change).
- **Plan rounds, stated as they happened:** (1) context-blind seat, live-verified: 3 P1 (default ACL rehearsal, two incomplete test-site lists) and 4 P2, all folded; (2) context-blind seat on the post-round-1 plan, live-verified: converged, no P0/P1; its 8 smaller points folded (ACCESS EXCLUSIVE lock, md5 guard inside the transaction, immediate post-apply checks, defined rehearsal fixture, record fields).
- **Ground truth:** live reads by me and by every seat: the function's md5 / ACL / definer / path, 0 rows holding a value, `pg_default_acl`, no dependant but the CHECK.
- **B-pass:** `docs/reviews/c01a5fb83-review.md`: 3 findings (2 fixed: `signals.ts` + `signals_test.ts` with two mutants red; the draft's re-point instruction. 1 verified clean).
- **Hermes:** `docs/audit/2026-12-19-hermes-oi606-drop-plateau-risk-score.md`: L1 L14 L21 L22 L23 L35, 0 above P3, every item terminal. Run now, before the apply, although this PR is platform tier: the apply commit (records PR) is catastrophic by content and will cite this report plus its own staged review.
- **Mutation proofs (rule 21):** the key back in `toJson` (2 red); the key back in the job's upsert (1 red); a plateau line in the render (4 red); `signals.ts` spread (1 red) and positional read (1 red); the rehearsal's 10 SQL mutants (all killed).
- **Next (live order):** merge; deploy `compute-coach-signals` from main and record its version; apply outside 02:25-03:00 IST only while that version is live; read back; invoke once and read `failed = 0`; records PR.
