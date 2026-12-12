---
branch: oi-626-apply
plan: docs/plans/food-library-calories-macros-repair.md
blast_radius: platform
review_rounds: 2
mechanical_only: true
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi-626-apply-bpass.md
---

# Plan Review - apply migration 205, correct four library food rows live (OI-626 part B)

- **Scope of this merge (PR B):** the numbered migration file `supabase/migrations/205_food_database_calories_macros_repair.sql` (a rename of the draft reviewed in PR 467, 100% similarity, `cmp` identical to what was applied), its `backups/applied_migrations.json` entry, the registry writer repoint, the closure of OI-626, the deploy note for OI-623, and robustness fixes to the rehearsal script. Mechanical: nothing here was designed in this PR.
- **Founder decision and go:** OI-626 build order 2026-12-06; the live apply approved by the founder in chat on 2026-12-07 ("OI 626 live update, go approved").
- **Plan rounds:** the plan itself (`docs/plans/food-library-calories-macros-repair.md` v3) had 2 rounds with 4 fresh seats and its record is `docs/plan-reviews/oi-626-food-calories.md` (PR 467, merged as `43cab2879`); PR B carries only the planned second step (the plan's decision 4 says PR B has its own record and B-pass because the numbered file is platform tier).
- **Ground truth:** the live project was confirmed first (`dedsavbjuwgarrhphgnl`), the four rows read as the old values before the apply, the reviewed file applied verbatim (`apply_migration` returned success, cloud version 20261207065606), read back after: four rows corrected, the live scan flags 0 of 1431 rows, `list_migrations` lists it.
- **Blast radius:** platform (a numbered file under `supabase/migrations/`). Execution mode: inline, one worktree, fresh Sonnet reviewers.
- **B-pass:** two seats on `690c3bfbc`: no P0, P1 or P2 (`docs/reviews/oi-626-apply-bpass.md`), P3s folded.
