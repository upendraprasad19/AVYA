---
branch: remove-telegram-coach
date: 2026-12-13
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/83e1fe725a2b-review.md
---

# Plan-review record - remove the Telegram coach channel (OI-683)

Plan: `docs/plans/2026-12-13-remove-telegram-coach.md`. Two context-blind rounds (Sonnet), the second on the revised plan.

- Round 1: no P0. P1 the end-state grep and pin test could not pass as written (allow-list made exact). P2: destructive-migration branch dry run, two live docs naming the deleted directory, closure ledger, a vacuous half of the new Deno test. All folded in.
- Round 2: no P0 or P1. P2: OI-196 missing, two fixtures outside the allow-list, a fifth RLS policy (`users_own_telegram`, migration 008) missing from the rollback. P3: comment line counts, the flag reason, the four-tag header, no `closes-oi:` for OI-683. All folded in.

No feature flag (§4.6): the relabelled `source` value is read by nothing and the removed `morning-alert` branch is dormant, so there is no behaviour to switch back to.
