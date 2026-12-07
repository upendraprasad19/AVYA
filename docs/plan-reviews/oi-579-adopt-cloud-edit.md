---
branch: oi-579-adopt-cloud-edit
plan: docs/plans/custom-food-adopt-cloud-edit.md
blast_radius: platform
review_rounds: 2
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi-579-adopt-cloud-edit-bpass.md
---

# Plan Review - a device that holds a custom food adopts another device's newer edit on restore (OI-579)

- **Scope of this merge:** `NutritionWriteService.adoptCloudFoodEdits`, the pure rules at the end of `custom_food_rules.dart`, `_restoreCustomFoods` (baseline read before the fetch, the adoption call inside one request bound, the first-time record), the single-call restore's baseline, the switch `disable_custom_food_adopt_edit` (removal OI-640). Client only: no migration, no Edge Function, no deploy.
- **Founder decision:** OI-579 yes, never over an unpushed edit (2026-12-06). Delete and tombstone stay OI-580.
- **Blast radius:** platform (`lib/core/services/sync/**`). Execution mode: inline, one worktree, fresh Sonnet reviewers, never Opus. The switch is opt-out (default ON), so this is not ship-dark: the full x2 review applies.
- **Plan rounds:** round 1 (2 fresh seats: sync mechanism; tests, harness, registry, merge path): 3 P1, all verified in code and folded in v2 (a fingerprint comparison cannot decide "the cloud moved": `created_at`, nulls and doubles differ per side; the restore-versus-push race, closed by a baseline read before the fetch; the false premise that a push runs before a restore). Round 2 (2 fresh seats on v2): no mechanism P1; one P2, the edit-then-revert hole (an edit and its revert return the fingerprint, closed by the edit stamp), and one test-seam P1 (the single-call attempt cannot be driven end to end; a `@visibleForTesting` forwarder plus a source pin), all folded in v3. Both seats judged the unit one unit (no split).
- **Ground truth:** the cloud column types (migration 003 and 200), the real writer's `created_at` (`now.toIso8601String()`, no offset), every `_restoreCustomFoods` caller (none pushes first), the stub server's hold code, the registry ranges, the board text.
- **Build-time evidence:** 32 mutants of the author's set, all red on the final tests; three first-run survivors fixed with sharper tests (a stamp check had masked `storedFp == baselineFp`: T10a; the kill switch on the adoption path: T14d; an edit queued before the adoption: T6c); CI green on the PR head.
- **B-pass:** two seats on `8d6ed687c` after CI was green; no P0 or P1, five P2 folded into tests and the registry (a duplicate `readers:` key among them), P3s folded or accepted with a stated reason (`docs/reviews/oi-579-adopt-cloud-edit-bpass.md`).
