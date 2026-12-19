---
branch: oi184-oi78-revoke-grants
plan: docs/plan-reviews/oi184-oi78-revoke-grants.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/42ced82268b0-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-15-hermes-oi184-oi78-revoke-grants.md
---

# Plan Review — OI-184 + OI-78: revoke client-role privileges (migration 211)

- **Batch:** one security unit (founder 2026-12-15): narrow `anon`/`authenticated` privileges on 6 tables, 2 sequences and 4 functions. Migration 211, diagnose `c4d9e1`, applied to prod with the founder's explicit go (version 20261215065050; live verify 102 violations to 0).
- **Blast radius:** `catastrophic` by CONTENT: `blast_radius_content_rules_lib.dart:37` matches the words SECURITY DEFINER in a header COMMENT of the migration; the file contains only REVOKE and GRANT statements.
- **Execution mode:** inline (one worktree, `oi184-oi78-revoke-grants`), with context-blind subagent seats for every review round. The migration was reviewed as a DRAFT under `test/sql/` and moved to `supabase/migrations/211_*.sql` only after the apply (migrations CLAUDE.md draft rule).

## Review rounds (both on the draft, both context-blind, both verified claims against code and live read-only catalog queries)
1. **Round 1** found two P1: the `vector` type lives in schema `extensions` (a bare `vector` in the signature risks `type does not exist` and a half-applied file), and the two serial sequences behind the tables stayed open to `anon`/`authenticated` (`REVOKE ON TABLE` does not reach them). Both fixed before round 2; the file now runs as one `BEGIN`/`COMMIT` with `SET LOCAL lock_timeout`.
2. **Round 2**, on the post-round-1 draft: no P0, no P1. One P2 (the commented rollback omitted the sequences) fixed.

## Later passes
- B-pass on the draft (`docs/reviews/04471d3cd903-review.md`): 4 P2 test-coverage findings, all fixed (the harness left `service_role`'s default EXECUTE in place so a deleted GRANT stayed green; weak mutants; a stale path; an unstated Postgres version).
- Apply-commit seat (`docs/reviews/42ced82268b0-review.md`, the cited `bpass_review`): 3 P2, all fixed; the committed file equals the applied SQL (`md5` of the file equals `md5` of the statement stored in `supabase_migrations.schema_migrations`).
- Hermes pass (`docs/audit/2026-12-15-hermes-oi184-oi78-revoke-grants.md`, L1 L14 L22 L35; L1 and L22 on Sonnet, L14 and L35 on Haiku, so lower assurance than the skill's Opus default): 1 REAL finding, found twice (a live test, `pgvector_test.dart`, called `match_memories` as a signed-in user and would have gone green-as-skipped), fixed in this batch; founder accepted the report.

## Ground truth verified
Live read-only: ACLs of the 6 tables, 2 sequences and 4 functions, `pg_default_acl`, `pg_policies`, `cron.job` owners, views and publications, Postgres 17.6 (harness image 17.6.1.084). Repo: every caller in `lib/`, `supabase/functions/**`, `test/`, `scripts/`. Behavioural proof: `test/sql/revoke_client_grants_oi184_oi78_local.sh` (31 cases, 7 mutants red) and `test/sql/match_memories_semantics_local.sh` (8 cases, 3 mutants red).

## Not covered
A real-device run (sign-in, chat, food log, subscription screen) is the founder's smoke test after the merge. The live `pgvector_test.dart` T20 was not run (no test credentials in the session); CI's `supabase-tests` job runs it.
