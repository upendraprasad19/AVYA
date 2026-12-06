---
branch: oi-624-vote-integrity
plan: docs/plans/community-vote-integrity.md
blast_radius: catastrophic
review_rounds: 4
mechanical_only: false
ground_truth_verified: true
verdict: converged
hermes: accepted
hermes_report: docs/audit/2026-12-06-hermes-oi-624-vote-integrity.md
bpass: accepted
bpass_review: docs/reviews/35c4b820f360-review.md
---

# Plan-review record - community vote integrity, migration 203 (OI-624)

- **Scope of this merge:** migration 203 (`supabase/migrations/203_community_vote_integrity.sql`, one `DO $mig$` block): the SECURITY DEFINER BEFORE INSERT guard `refuse_own_community_vote` on `community_reviews` (judges only `auth.uid() = NEW.reviewer_id`; refuses the owner's own vote with 42501, a missing or ownerless item with 23503; item read `FOR KEY SHARE`), purge triggers on both owner tables that delete the votes of an id no item row holds, `REVOKE UPDATE ON community_reviews` and `REVOKE DELETE ON public.users` from `anon` and `authenticated`; its ledger entry; the harness, the rollback block and the pin test; the registry concept `community_vote_integrity`; the client half (`isCommunityVoteItemRefusal`, the `_vote` catch in the submissions screen); the docs, OI-624 closed, OI-627 filed.
- **Catastrophic by content** (SECURITY DEFINER in a migration): its own branch and PR, the draft-first protocol of `supabase/migrations/CLAUDE.md`, SQL-only seats on the draft before the go, a staged-diff B-pass, a Hermes pass, and a local full suite (last bullet).
- **Founder decision and go:** 2026-12-06, refuse the owner's own vote with a server rule AND make a vote immutable after insert; sybil accounts out of scope. The live apply was the founder's explicit go ("Your explicit go for the live apply. I'll bring the request once CI is green : approved"); it covers the apply of 203 only. `REVOKE DELETE ON public.users` goes beyond the decision and was named in the apply request.
- **Plan rounds:** plan `docs/plans/community-vote-integrity.md` v7: rounds 1 and 2 (eight seats) on the plan, rounds 3 and 4 (three fresh Sonnet seats each: SQL B-pass, security adversary, ownership-change hunter) on the draft; round 3 found the single-account bypass through `users_delete_own` and the SET NULL foreign keys (P1, folded before any apply), round 4 the NULL-owner item; converged at v7. SQL-seat file: `docs/reviews/oi-624-draft-sql-seat.md` (9 findings, verdict accepted).
- **Ground truth:** read live by SELECT on `dedsavbjuwgarrhphgnl`: the two owner tables' columns and foreign keys (`ON DELETE SET NULL` on owner and reviewer), `users_delete_own` and the platform grants, `users_id_fk_auth` (CASCADE to `auth.users`), the existing purge and approval triggers, row counts, `list_migrations` (202 newest, 203 reserved by `mint_migration.sh`), the function ACL pattern.
- **Build-time evidence:** local harness `test/sql/community_vote_integrity_local.sh` 118 checks (all spellings of UPDATE, both races, both roles, rollback rehearsed in BEGIN...ROLLBACK), 50 SQL mutants red, pin test 74 tests (normalized-text sha256, exact `FOR KEY SHARE` statements, privilege statements, no DROP, tripwires for later grants, policies, item-type checks and protection changes) with its own mutants red.
- **Live apply and readback:** 2026-12-06 17:37 IST, one `apply_migration` call, file byte-identical to the draft (sha256 `622bcef6...`); readback of the function text, owner, SECURITY DEFINER, `search_path`, ACL, five triggers and the privileges matched; a write-free refusal proof: own vote 42501, missing item 23503, a spoofed voter gets the policy answer, a client UPDATE of a vote and a client DELETE of `users` permission denied.
- **B-pass:** two fresh Sonnet seats on the staged apply diff, verdict accepted, `docs/reviews/35c4b820f360-review.md`; the finding that a registry range recompute must be re-run through `check_sot_registry_parity` was folded.
- **Hermes:** four fresh Sonnet seats (the skill names Opus; the founder's standing rule is never Opus): no P0, no P1; the one P2 (the rollback was not wrapped the way the apply is) folded as `test/sql/community_vote_integrity_rollback_do.sql`; the residual TRUNCATE exposure filed as OI-627. `docs/audit/2026-12-06-hermes-oi-624-vote-integrity.md`.
- **Not in this merge:** the owner PATCH of `approved` (OI-619, own plan), the client roles' TRUNCATE/TRIGGER/REFERENCES by the platform default ACL (OI-627, founder decides), a second account made after delete-account (sybil, out of scope by decision), the rollback's inability to restore purged votes, `email_is_registered` and the `net.*` functions (noted, not filed).
- **Execution mode (decided at batch start):** inline, one worktree (`oi-624-vote-integrity`), fresh Sonnet reviewers, never Opus.
- **Local full suite (CLAUDE.md 4.12.8, catastrophic tier):** `sh scripts/run_full_suite.sh` on the apply head (75598dee4): "All tests passed!", 20,281 passed, 19 skipped, 0 failed, exit 0 after 7,289 s (2026-12-06, ended 14:38 UTC). This record is the only change since that head.
