---
branch: oi-428-gateway-retry
scope: OI-428 a gateway error after the handler ran does not spend a second daily unit (client id + one capped re-send, ai-proxy replay behind ENABLE_REQUEST_REPLAY, migration 204)
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi-428-gateway-retry-bpass.md
---

# Plan-review record — OI-428

Plan: [`docs/plans/ai-gateway-retry-no-double-spend.md`](../plans/ai-gateway-retry-no-double-spend.md) (v4). Three context-blind Sonnet review rounds on the pre-implementation plan (P1 count 8, 7, 2; every P1 folded, plan section 8); every load-bearing claim verified against the code and live state (pg_proc / information_schema / list_migrations, SELECT only), never against subagent prose.

## Ground truth verified
- The unit is spent by the BEFORE INSERT triggers `trg_food_text_rate_limit` and `trg_vision_analysis_rate_limit` through `consume_quota`; an UPDATE spends nothing.
- A 23505 from a plain INSERT rolls the trigger's consume_quota back; an upsert / ON CONFLICT DO NOTHING does not (docker harness C5, C5d with two real sessions, C14).
- Migration 204 rehearsed in a throwaway container (36 cases, 7 SQL mutants red), reviewed by a SQL seat (no P0), applied live on the founder's explicit go 2026-12-06 (cloud version 20261206165956) and read back.

## Build-time review
Two B-pass seats on the diff (docs/reviews/oi-428-gateway-retry-bpass.md): no P0/P1; every P2 fixed. Execution mode: inline, one worktree. A Hermes pass is not required at platform tier. Live steps still owed, each its own founder go: the ai-proxy deploy with ENABLE_REQUEST_REPLAY off, turning it on plus a live proof, the APK.
