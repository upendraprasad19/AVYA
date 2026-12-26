---
branch: second-phone-sign-out
date: 2026-12-26
plan: docs/plans/second-phone-sign-out.md
blast_radius: account
review_rounds: 0
ground_truth_verified: true
verdict: in_review
---

# Plan-review record: a second phone clears itself after the account was deleted

**Ground truth.** Read at 29b71a895: the sign-in library's renewal (gotrue 2.27.1), the app's listeners of the sign-in stream, the sign-out and its gate, the delete screen, the opening of a user's boxes. Tried on a local GoTrue v2.195.0: the answers for a deleted user, an ended session and a token that ran out.
