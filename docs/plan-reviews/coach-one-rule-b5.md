---
branch: coach-one-rule-b5
date: 2026-12-18
blast_radius: platform
review_rounds: 6
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/66519a1c2-review.md
---

# Plan-review record — coach one-rule Batch 5 PR 1 (OI-693, OI-694)

Plan: `docs/plans/coach-one-rule-batch5.md` (section PR 1). Rule 25. Execution mode: inline, one worktree, PR #555.
Edge Function bytes change (`ai-proxy`, `ai-media-proxy`, and every bundle that holds a changed `_shared/` file), so
L-tier. Not catastrophic (platform). No schema change, no migration.

## Founder direction (chat)

- 2026-12-16: the coordinator accepts a B-pass once every finding is terminal and CI is green, then merges; reviews
  are still written by independent seats.
- 2026-12-17: routine merges and deploys of this programme need no separate go.
- The choice for these two items was asked in chat on 2026-12-17 with a recommendation and built as recommended,
  changeable later: the coach's log saves minutes and distance with Train's limits, and the confirm card saves the
  distance it shows.

## Plan review rounds (context-blind seats, each on the text the round before produced)

1. Round 1: NOT-CONVERGED. 5 P1, 9 P2, 3 P3, all taken into v2 (the tool card reads the payload, not the preview; a
   set stored empty; the golden helper missed `nullable`; the cardio draft's refusal had no place on the card).
2. Round 2 (on v2): NOT-CONVERGED. 4 P2 that changed the design, 3 P3, all taken into v3 (a time or rep type must
   carry its own field; the Log workout sheet needs a seconds box or it dead-ends).
3. Round 3 (on v3): NOT-CONVERGED. 3 P2, 7 P3, all taken into v4 (the old card line verbatim for the old payload; the
   seconds box specified).
4. Round 4 (on v4): NOT-CONVERGED. 1 P1 (an existing dispatcher test the plan would have reddened), 4 P2, 1 P3.
   Rather than a fifth patch the Fix, Stated, Tests and Mutation text was rewritten whole as v5 around one rule (a
   call with no duration and no distance takes today's path) and the separate "a log needs content" function of
   v2 to v4 was removed; the removal was reviewed in round 5.
5. Round 5 (on v5): NOT-CONVERGED. 1 P1 (the sheet's library lookup was unguarded and an existing widget test loads
   the sheet with the box closed), 4 P2, 3 P3, all taken into v6.
6. Round 6 (on v6): CONVERGED. 0 P1, 1 wording-level P2, 6 P3, all taken into v7.

Ground truth: both OIs were re-read on `main` before the plan; every reviewer claim acted on was re-read in the
code; OI-697 (the sheet's cardio and distance rows) was read in the code before it was filed.

## Build proof

- Gate loop: whole-project `flutter analyze --no-fatal-infos` 0 warnings and 0 errors; the pre-commit gates; the
  whole Deno suite (the six known port-in-use files of this machine aside); `test/contracts`, `test/ai_coach`,
  `test/features/ai_coach`, `test/train`, `test/features/train`, `test/widgets`. CI on the PR: green on `66519a1c2`
  (sweeps ran) before the review. The first CI run was red on two clock-sensitive tests outside the change; one was
  fixed (a read "30 minutes later" that crossed IST midnight), the other did not repeat.
- Mutation proof: 33 mutants before the review and 6 in the fold, each applied once with a match count of 1, each
  red, each restored (listed in the diagnose doc `b5a693`). One mutant survived its first run (the sheet counting 0
  seconds as complete: a second guard gave the same outcome) and the test was tightened.

## B-pass

`docs/reviews/66519a1c2-review.md`, an independent seat on the CI-green head, with 17 mutants of its own in its own
clone (3 survived and became findings). 6 findings (2 P2, 4 P3), all terminal: 5 fixed, 1 stated. The material one:
the writer resolves the type over the stored and the new sets and re-shapes all of them, so a duration sent onto a
row already logged by reps that day was appended as an empty set; the doors now judge by the stored row's type too.

## Deploys after merge

`ai-proxy`, `ai-media-proxy`, plus any function whose bundle holds a changed `_shared/` file (found by emitting every
payload from the merge commit). The live version of each is read first as the rollback.
