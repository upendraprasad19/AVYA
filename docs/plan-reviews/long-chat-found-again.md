---
branch: long-chat-found-again
date: 2026-12-26
plan: docs/plans/long-chat-found-again.md
blast_radius: platform
review_rounds: 0
ground_truth_verified: true
verdict: pending
---

# Plan-review record: a chat message over 500 characters is found again

**Ground truth.** Read at c8f5f34fc before the change: both look-ups and what follows a hit, the server's insert of a chat message and of a food text, the restore of a row with and without a key, the five test files that name this code. Tried on a throwaway PostgREST 12.2 with Postgres 17 (2026-12-26): the `like` pattern with every sign it reads. Measured on the live interface, read only: the length of an address it takes.
