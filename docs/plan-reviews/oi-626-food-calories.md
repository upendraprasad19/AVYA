---
branch: oi-626-food-calories
plan: docs/plans/food-library-calories-macros-repair.md
blast_radius: account
review_rounds: 2
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi-626-food-calories-bpass.md
---

# Plan Review - four library food rows whose own numbers contradict each other (OI-626 part A)

- **Scope of this merge (PR A):** the four corrected rows of `assets/data/food_database.json`, `_foodLibraryVersion` 9 to 10, the scanner and SQL-pin contract test, the repointed upgrade test, the DRAFT cloud UPDATE under `test/sql/`, its docker rehearsal, the registry concept, OI-641 and OI-642. No live action. OI-626 stays OPEN; PR B (numbered migration, ledger, `closes-oi`) follows the founder's go for the live UPDATE and carries its own record and B-pass (platform tier).
- **Founder decision:** OI-626 build order 2026-12-06 (after OI-579); the live UPDATE needs the founder's own go.
- **Blast radius:** account (`seed_service.dart`; the asset and `test/sql/*` are feature tier). Execution mode: inline, one worktree, fresh Sonnet reviewers.
- **Plan rounds:** round 1 (2 seats): no P0; P1s folded: the omitted upgrade-test pin, the migration cannot be committed before its apply, the fourth row F1219 (macro-sum sibling). Round 2 (2 seats): no P0; P1 the scanner could not catch its own mutants (folded as boundary fixtures and a rule label); P1 the second PR is platform and needs its own record (folded); P2s folded (nonexistent F1437, blast radius, a single home for the old rows, SQL parse shape, a new registry concept, either-or draft/migration state).
- **Ground truth:** live `food_database` read by SELECT (1431 rows, 20 columns, no `updated_at`, the four rows hold the old values, band scan 3, macro-sum scan 1), Open Food Facts records fetched for each value (by two seats), the asset's JSON round-trip, the 76-row "1 serving" class and the 8 bare serving texts re-counted.
- **Build-time evidence:** 29 mutants of the new pins (22 Dart, 7 docker), all red; one first-run fixture artefact (numeric scale) fixed.
- **B-pass:** two seats on `52ffe5ff8` after CI was green; no P0 or P1, two P2 and the P3s folded (`docs/reviews/oi-626-food-calories-bpass.md`).
