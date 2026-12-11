---
branch: roadmap-you-are-here
date: 2026-12-11
blast_radius: feature
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/roadmap-you-are-here-bpass.md
---

# Plan-review record: the Roadmap marker follows the rank you hold (PR 503)

Plan `docs/plans/roadmap-marker-follows-rank.md`. Founder decision 2026-12-11 (asked with three options): the marker follows the rank held; the trace was requested with "fix the marker with discipline".

## Rounds
- **Round 1** (context-blind, claims checked against code): 4 P1 (an unguarded `getNextRank` in `build`, the raw-code fallback, stale tests and registry entries, a founder-case test needing a position assertion), 3 P2. All folded (marked R1).
- **Round 2** (on the post-round-1 plan): converged, no P0 or P1; 6 P2 (named guard helper, failed-read statement, a presence-only pin, the shell-test recipe, a registry reader row, tier wording). All folded (marked R2).

## Execution
Inline, one worktree, one product file. Coordinator mutations on the real files, all red, none a compile error: eight after the fix (marker slot, PO table, lowercase code, tag row, days arm, guard rethrow, forced rank, guard bypass) and the B-pass additions.

## B-pass
`docs/reviews/roadmap-you-are-here-bpass.md`: one fresh reviewer, 4 P2, all fixed.

## Not done
No device or web check of the Roadmap by the founder yet.
