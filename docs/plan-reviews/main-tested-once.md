---
branch: main-tested-once
date: 2026-12-24
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/main-tested-once-bpass.md
---

# Plan-review record: a push to `main` does not test again what its pull request already tested

Plan: `docs/plans/main-tested-once.md`. Tier L (`test.yml`), blast radius platform. Execution mode: inline.
Founder decision 2026-12-24 (chat).

Two context-blind Sonnet rounds, the second on the text after the first, and a re-check of the folded text:
- Round 1: 0 P0, 2 P1, 5 P2, P3s. All adopted but the tree annotation (reason in plan section 4).
- Round 2: rule sound; 2 P1, 6 P2, P3s; all adopted. Re-check: all settled, nothing new above P3; converged.

Ground truth: the rule was replayed on the last 80 merges (77 hold), and the finished command was run against the real GitHub on the
last six (core tested on all six, the sweeps on three) and once with a wrong push base (refused).
GitHub's `needs`, `if` and `continue-on-error` behaviour was shown by a throwaway workflow on the pull request (plan section 6).
