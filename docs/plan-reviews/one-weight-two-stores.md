---
branch: one-weight-two-stores
date: 2026-12-26
plan: docs/plans/one-weight-two-stores.md
blast_radius: account
review_rounds: 0
ground_truth_verified: true
verdict: in_review
---

# Plan-review record: a changed weight is a weigh-in, and an imported weigh-in is the profile's weight

**Ground truth.** Read at 29b71a895: every writer of a `weight_` row and of `current_weight_kg`, the health import, the sync and the restore of weigh-ins, the readers of both.
