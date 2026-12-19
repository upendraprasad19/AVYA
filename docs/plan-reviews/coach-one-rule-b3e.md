---
branch: coach-one-rule-b3e
date: 2026-12-17
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/d4bdf2a91-review.md
---

# Plan-review record — coach one-rule Batch 3, PR 3 (OI-664: the tag and tile lines settle too)

Plan: `docs/plans/coach-one-rule-batch3.md`, Unit E (section v3). Rule 25. Execution mode: inline, one worktree,
PR #550. Client only: no Edge Function, no schema, no deploy; it ships with the next app build.

## Founder direction (chat)

- 2026-12-16: the coordinator accepts a B-pass once every finding is terminal and CI is green, then merges; reviews
  are still written by independent seats.
- 2026-12-17: routine merges and deploys of this programme need no separate go.

## Review arc (context-blind Sonnet seats, read-only, every claim checked against the code)

- **Whole-plan rounds 1 and 2**: round 2 found this unit's design still open (how a reply knows its own card and its
  own tile), so it left the first PR of the batch and got its own section.
- **Section round**: the section was rewritten (v2, then v3) on the seat's findings: three sentence families, each
  worded from its own fact; the tag family from in-memory keys on the bubble, the cards and the draft, with an
  "expected" set covering the frames between the bubble and its card; the tile family from the tile row's own stamp
  against the turn time, with a two minute grace. The round on v3 returned no P0 or P1: converged.

## Ground truth

OI-664 was re-read on `main` before planning (all four texts still unsettled). At build time: the day-swap sentence
turned out to be an apply-family sentence served with the write-claim rule off, so it settles through its linked card;
a saved draft had to count as closed for every `DraftCardStatus` (a mutant survived until a test covered each status).

## B-pass

B-pass ran 2026-12-17 on `d4bdf2a91` after CI was green (fresh Sonnet seat, 11 mutants in its own clone): 5 findings
(0 P0, 0 P1, 1 P2, 4 P3), 0 false alarms; review `docs/reviews/d4bdf2a91-review.md`. The seat's six ordering and
leak questions came back clean (no first-frame flip, no stuck key, no cross-account state). All 5 are terminal in
commit `7e26e3b75`: 4 fixed with tests (the bubble's text is now one pure function the tests run; seven mutants
re-run, each red), 1 closed as stated behaviour and written into the diagnose doc and the nested rules. Accepted by
the coordinator under the founder's delegation.
