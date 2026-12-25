---
branch: names-safe-to-send
date: 2026-12-26
plan: docs/plans/names-safe-to-send.md
blast_radius: platform
review_rounds: 0
ground_truth_verified: true
verdict: pending
---

# Plan-review record: a broken character in a name keeps nothing back

**Ground truth.** Read at 97b7b1752 before the change: every line that builds a key or an id from a name, every push that sends a text, every door that stores one, the reader and the writer of the coach's stored question on both sides, and the server's four inserts of a user's text. The refusals were seen on a throwaway PostgREST 12.2 and Postgres 17 (2026-12-25).
