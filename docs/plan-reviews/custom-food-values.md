---
branch: custom-food-values
plan: docs/plans/custom-food-values.md
blast_radius: platform
review_rounds: 3
mechanical_only: true
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/custom-food-values-bpass.md
---

# Plan Review - programme step 6a: custom food values per serving, and unknown values (OI-558 item 2)

- **Scope of this merge:** the sheet takes the nutrition values for ONE serving and stores per 100 g; a blank protein, carbs, fat or fiber is UNKNOWN (a present null through `NutritionWriteService.upsertCustomFood`, the cloud push projection `_projectCustomFood` and the restore); the seed-text clean/dirty rule; the share rule (calories, protein, carbs, fat known); the Search row tag, the log-tap snackbar, the diet chart exclusion and its hidden count; the `promote-community-item` guard (code only, the live deploy is a separate go); kill switch `disable_custom_food_unknown_values`; diagnose `6a7e2c`, bug class 2.188.
- **Not in this merge:** the g/ml unit (6b, one nullable column, needs the founder's go to apply), the "Estimate with AI" fill (6c), logged entries remembering unknown values (6d, OI-587), the lock of a community-approved food and the guard of the live `trg_auto_approve_community` trigger (4c, OI-588), removal of the switch (OI-586), the live deploy of `promote-community-item`.
- **Founder decisions:** the programme of 2026-12-01 ("Go with your recommendations": merge each step once the required checks and reviews pass, short report after; live DB changes and function deploys need their own approval; none applied here). Decision 1 (a blank value is shown as unknown, never as zero) and decision 2 (nutrition entered for one serving).
- **Blast radius:** platform (`lib/core/services/sync/sync_community.dart`, `lib/core/services/sync_flags.dart`, an Edge Function). Not ship-dark: the switch is opt-out, default ON, so the full x2 review applied.
- **Execution mode (decided at batch start):** inline, one worktree (`custom-food-values`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (v1) and round 2 (v2) found the substantive defects: fiber as unknown being the norm, a malformed menu about locking an approved food, a sticky dirty flag that made a no-op touch change the stored density, `ran != null` not being a success signal, and a W4 that was not buildable as written. All were folded into v3 and v4. Round 3 (v4) was mechanical only: stale text, a seed text that the one-decimal input formatter could never retype, and counts.
- **Ground truth:** `freePickItem.macro()`, PostgREST merge-duplicates semantics (an omitted key cannot clear a column), live schema (nine nullable numeric columns, no check constraint, one `trg_suppress_redundant_updates`), the input formatter `^\d*\.?\d{0,1}`, the 4a content-change rule, `SyncSkipIndex`. One ground-truth sentence in the plan was WRONG and caught only by the B-pass (no live trigger uses `auto_approve_community_item()`: the trigger `trg_auto_approve_community` is live); corrected and scoped into step 4c.
- **Build-time evidence:** six new test files plus repointed ones; 53 mutants (self-attested, found and closed two real test gaps: the engaged switch with a stored null, and the share guard on the edit path of an unshared food); B-pass `docs/reviews/custom-food-values-bpass.md` (two seats, no P0, 10 findings, every defect folded in the same batch with its own mutant); CI first run caught one source-grep pin (`SingleFlight.run<bool>`), repointed.
