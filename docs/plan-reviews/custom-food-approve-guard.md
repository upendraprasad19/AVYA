---
branch: custom-food-approve-guard
plan: docs/plans/custom-food-lock.md
blast_radius: catastrophic
review_rounds: 3
mechanical_only: false
ground_truth_verified: true
verdict: converged
hermes: accepted
hermes_report: docs/audit/2026-12-05-hermes-custom-food-approve-guard.md
bpass: accepted
bpass_review: docs/reviews/946d4a95cbae-review.md
---

# Plan-review record - the community-approval guard, migration 201 (programme step 4c, OI-588)

- **Scope of this merge:** ONE live SECURITY DEFINER function body replaced (`public.auto_approve_community_item()`: a food is approved at the 10th approve vote only if it is submitted, its four per-100 g values are known and `approved IS NOT TRUE`), the migration file with its ledger entry, the deletion of the draft, and the record updates. The app half of step 4c merged earlier (PR 436) and needs nothing from this change.
- **Catastrophic by content** (SECURITY DEFINER in a migration, `blast_radius_content_rules_lib.dart`), so: its own branch and PR, the draft-first protocol of `supabase/migrations/CLAUDE.md`, a SQL-only seat before the go, a B-pass on the staged diff, a Hermes pass, and a local full suite (its result is in the last bullet).
- **Founder decision:** the live apply was the founder's explicit go on 2026-12-05 (asked with the exact effect and the rollback; answered "Yes, apply it now"). The same day the founder asked to proceed with the delete lock of the app half as merged and to decide it later (recorded on OI-588 as `blocked_on_user`, with the recommendation for that decision).
- **Plan rounds:** plan `docs/plans/custom-food-lock.md` v3: round 1 (3 P1, 10 P2, 3 P3) and round 2 (1 P1, 6 P2) on the plan, converged; round 3 is the SQL seat on the draft itself (2026-12-05: 0 P0, 0 P1, four P2 and three P3 folded into the rehearsal and the plan; `docs/reviews/custom-food-approve-guard-draft-sql-seat.md`).
- **Ground truth:** read live by SELECT on `dedsavbjuwgarrhphgnl`: the function text (byte-identical to the rollback block), owner, SECURITY DEFINER, `search_path`, ACL, the trigger row, the column types and nullability of `user_custom_foods` and `community_reviews` (`reviewer_id` is nullable with an ON DELETE SET NULL foreign key: the rehearsal fixture was corrected to match), the policies, the row counts (2 foods, 0 approved, 0 approve votes, 0 community rows in `food_database`), `list_migrations` (200 was the newest, 201 free).
- **Build-time evidence:** the rehearsal in a local database (`test/sql/custom_food_approve_guard_local.sh`, 42 cases) ran on the draft, on every mutant (a WHERE term dropped one at a time, plus three new mutants for the zero-value and NULL-reviewer cases, each applied once with the match count confirmed) and on the numbered file; the pin test (4 tests) was mutated once with a fake later migration that drops and re-creates the function (red).
- **Live apply and read-back:** reserved with `mint_migration.sh` (mig/201), the draft copied byte for byte (`cmp` identical, sha256 `c9faef24...`), rehearsed once more, applied with one `apply_migration` call (version 20261205154707); then read back: function text equals the file body, `prosecdef` true, `search_path` public, ACL `{postgres=X/postgres,service_role=X/postgres}` and owner `postgres` unchanged, trigger enabled and bound, the migration row present.
- **B-pass:** two fresh Sonnet seats on the staged apply diff (live truth and the ledger; repo coherence and mirror cases): 0 P0, 0 P1, eight distinct findings, seven folded, one accepted (the pre-apply wording of the header comment inside the hash-pinned applied file). `docs/reviews/946d4a95cbae-review.md`.
- **Hermes:** four fresh Sonnet seats (L1, L22, L35 and a security seat; the skill names Opus, the founder's standing rule is never Opus): 0 P0, 0 P1; three registry ranges re-cited; OI-624 filed (no owner check on votes), the vote-before-push case added to OI-621, the queue and NULL cases to OI-619; OI-619 and OI-620 confirmed as already filed. `docs/audit/2026-12-05-hermes-custom-food-approve-guard.md`.
- **Not in this merge:** the owner PATCH of `approved` over RLS (OI-619, own plan, catastrophic), the cron never copying a trigger-approved food (OI-620, a founder decision), the re-shared food approved on old votes (OI-621), the vote integrity rules (OI-624), removal of the `disable_custom_food_lock` switch (OI-618, after the device check).
- **Execution mode (decided at batch start):** inline, one worktree (`custom-food-approve-guard`), fresh Sonnet reviewers, never Opus.
- **Local full suite (CLAUDE.md 4.12.8, catastrophic tier):** `sh scripts/run_full_suite.sh` on the final tree (head 1cd1e7ca4, nothing else changed in the tracked tree since): "All tests passed!", 19,946 passed, 19 skipped, 0 failed, exit 0 after 6,867 s (2026-12-05, ended 17:53 UTC). CI on the same head was also green (`land_pr.sh 440 --ci-only`, `ci-green`).
