---
branch: l4d3-plateau-push
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 10
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4d3-plateau-push-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4d-iii, the plateau push once per lift per plateau (OI-538)

- **Scope of this merge:** piece 4d-iii of the Landing 4 plan ("### 4d-iii", with its "Round 9 folds" and "Round 10
  folds"). Diagnose `4d3a1f`.
  - Migration 199 `plateau_notices` (applied live 2026-12-02 20:00 IST before the merge, as a new table the code reads;
    ledger and schema snapshot in this PR).
  - `plateau-alert` rebuilt on the server plateau scan (4d-ii); `_shared/subscription.ts` `fetchProUserIdsOrThrow`.
  - The `plateau_alert` preference pin restored.
- **Not in this merge:** 4b-ii-b, 4e, 4f.
- **Founder decisions:** decision 5 (once per lift per plateau), ruling (c) (one rule for coach, pushes and app),
  ruling (g) (`plateau_scan` is the one plateau), the standing instruction (pushes, merges, deploys and migrations are
  authorised).
- **Blast radius:** platform (EF + `_shared` + a new table with no SECURITY DEFINER).
- **Execution mode (decided at batch start):** inline, one worktree, one writer.
- **Plan rounds:** rounds 1-2 over the whole Landing 4 plan; rounds 3-8 over section 4d (the 4d-iii text took its
  R5 to R8 folds there); round 9 (seat P, on main's text: no P0/P1, 8 P2, 3 P3, folded) and round 10 (seat Q, on the
  folded text: no P0/P1, 5 P2, 4 P3, folded) were the two converging rounds for 4d-iii. Round 10's re-arm rule
  (R10-5, a not-evaluated lift clears only after a break past the recency cut) was a design change at the fold; the
  B-pass seats reviewed it in code and its mutants are red.
- **Ground truth:** every cite in the section was read by a seat against `main`; the live default privileges
  (`pg_default_acl`) were read before the migration was drafted into its final form; the live table, grants and claim
  were read after the apply.
- **B-pass:** seats A and B on the working tree BEFORE the apply (supabase/migrations/CLAUDE.md, a migration is
  reviewed as a draft), seat C on the fix round (`759c4d6f`); 13 findings, none P0/P1; verdict accepted.
