---
branch: ml-food-share
plan: docs/plans/custom-food-ml-share.md
blast_radius: platform
review_rounds: 2
mechanical_only: false
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/ml-food-share-bpass.md
---

# Plan Review - programme step 6e part 1: share an ml custom food (OI-590)

- **Scope of this merge:** the APP half and the Edge Function SOURCE: `customFoodShareable` loses its ml term and gains `unitSent` (refuses only an ml row whose unit would not reach the cloud), both writer calls pass `unitSent: unitOn`, the sheet's share Switch is enabled for ml with one review notice, `customFoodReviewSubtitle` is the one label rule for the review list (a key-absent item reads "per 100 g or ml", never grams), `get-community-review-items` selects `weight_unit`, the 4c approval-guard DRAFT drops its ml term (never applied), the records.
- **Not in this merge (founder-owned, ledgered `blocked_on_user`):** the deploy of `get-community-review-items` (additive; precondition of any APK built from this branch, the web build goes live at merge and the key-absent label covers the interval); Part 2 (`food_database.weight_unit` + backfill, the promotion copy, the coach read, deploys of `promote-community-item` and `ai-proxy`), which needs a live column (correction 2026-12-06: the earlier reason given here, that code naming it keeps `Supabase Integration Tests` red if committed, was false; only the DEPLOY of such code must follow the apply, see `docs/plans/food-database-weight-unit.md` section 5); the device check. OI-590 stays open with the Part 2 design.
- **Founder decisions:** the programme of 2026-12-01 ("Go with your recommendations"); OI-173 (no cold-start weight) is unrelated.
- **Blast radius:** platform (measured per path: `custom_food_rules.dart`, `nutrition_write_service.dart`, `submissions_repository.dart` account; the two Edge Function files platform; sheet, screen, SQL draft, docs feature). Ship-dark does not fit and no flag is added: the behaviour change is the feature, and the unit switch (`disable_custom_food_unit`) already covers the rollback path.
- **Execution mode (decided at batch start):** inline, one worktree (`ml-food-share`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (2 fresh Sonnet seats, one also read live): 2 P1 (the same one from both: sharing opened before the review-list deploy, so a reviewer could see a drink labelled grams), 7 P2, 9 P3, folded in v2. Round 2 on v2 (2 seats): 1 P2 plus a process-class omission (the records and ledger deliverables were not named), 6 more P2, 9 P3, folded in v3. No P0 in either round. Round 2 argued the create call needs no `unitSent`; the B-pass later showed that wrong (see below).
- **Ground truth:** the live trigger body and the live row counts read by SELECT (0 ml rows, 0 ml submitted), the deployed function's select read from source, the pre-6b `customFoodShareable` read at its parent commit, every `weight_unit` reader grepped across `lib/`, `test/` and `supabase/functions/` (value-semantics sweep, CLAUDE.md 4.1.5).
- **Build-time evidence:** new `custom_food_ml_share_behavioral_test.dart` (real-Hive writer cells), a presence-only wiring pin, extended C7 pin, five existing files repointed (never loosened), the SQL rehearsal (39 checks), 16 Dart mutants and 1 SQL mutant red (one wiring mutant, Y16, SURVIVED its first suite because the regex also matched a second spread in the same file: anchored on the community list and re-run red), whole-project analyze clean, CI green on `155f15a2c`.
- **B-pass:** two seats on `155f15a2c`, no P0, P1 or P2; the one design correction (the engaged create of an ml choice was shareable as grams) and the test and record findings are folded in the fold commit (`docs/reviews/ml-food-share-bpass.md`).
- **Closure:** `docs/audit/2026-12-05_custom_food_ml_share.closure.yaml` (23 entries).
