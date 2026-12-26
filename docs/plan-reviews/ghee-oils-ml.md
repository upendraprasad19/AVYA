---
branch: ghee-oils-ml
plan: docs/plans/ghee-oils-ml.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/f0515e10b-review.md
---

# Plan Review - ghee and cooking oils read ml (OI-685)

- **Round 1:** no blocker. One P1 corrected: the plan called Portions "byte-identical"; reworded with the free-picked off-step amount carve-out (`diet_plan_free_item.dart:136-137` writes "N ml" in both views).
- **Round 2:** two real problems, both fixed: migration 210 sat in `supabase/migrations/` before its apply (Gate 14), moved to a draft in `test/sql/`; no local docker rehearsal of the SQL, added (7 cases, two SQL mutants). Also fixed: diagnose tier `m_fix`, OI-685 entry, nested CLAUDE.md test list. Both rounds independently confirmed exactly 16 rows and none missed or wrongly flagged.
- **B-pass:** `docs/reviews/f0515e10b-review.md`, no P0/P1, accepted.
- **Live apply:** migration 210 applied 2026-12-13 on the founder's explicit go; post-apply read 161 ml rows, 16 of them this batch.
