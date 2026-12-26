---
branch: coach-one-rule-b4
date: 2026-12-17
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/280af781a-review.md
---

# Plan-review record — coach one-rule Batch 4 (OI-592, OI-595, OI-607)

Plan: `docs/plans/coach-one-rule-batch4.md`. Rule 25. Execution mode: inline, one worktree, PR #553. Five Edge
Functions change bytes (`weekly-report`, `i-see-you-callout`, `streak-guardian`, `morning-alert`, `ai-proxy`), so
L-tier. Not catastrophic (platform). No schema change, no migration.

## Founder direction (chat)

- 2026-12-16: the coordinator accepts a B-pass once every finding is terminal and CI is green, then merges; reviews
  are still written by independent seats.
- 2026-12-17: routine merges and deploys of this programme need no separate go.
- OI-607's wording was asked in chat on 2026-12-17 and built as recommended, changeable later: the invented
  statistics go; the milestone moments, the 2 kg nudge and the two praise lines with no number stay.

## Plan review rounds (context-blind seats, each on the text the round before produced)

1. Round 1: NOT-CONVERGED. 5 P1, 11 P2, 3 P3, all taken into v2 (the sleep convention was restated from the code;
   the loader move was specified with its pinned call text; the tone takes a null).
2. Round 2 (on v2): NOT-CONVERGED. 2 P1 (a source test written too broadly; a read-through the code does not have),
   6 P2, 6 P3, all taken into v3.
3. Round 3 (on v3, the changed points, every claim read in the code): CONVERGED. 0 P1, 5 P2, 3 P3, all taken
   (wording and line numbers). One of its claims was wrong and was checked before use: it said no production code
   increments `total_workouts_done`; `workout_completion_bookkeeping.dart` does.

Ground truth: each OI was re-read on `main` before the plan; every reviewer claim acted on was re-read in the code;
both new OIs (OI-695, OI-696) were read in the code before filing.

## Build proof

- Gate loop: whole-project `flutter analyze --no-fatal-infos` 0 warnings and 0 errors; the pre-commit gates; the
  whole Deno suite (the six known port-in-use files of this machine aside); `test/contracts` (12,983 passed) and 16
  other test files that touch the changed code. CI on the PR: green on `280af781a` (sweeps ran) before the review.
- Mutation proof: 20 mutants before the review and 5 in the fold, each applied once with a match count of 1, each
  red, each restored (listed in the three diagnose docs: `b4e595`, `b4e592`, `b4e607`).

## B-pass

`docs/reviews/280af781a-review.md`, an independent seat on the CI-green head, with its own mutants in its own clone
(11 push-copy mutants of which 7 survived, and 10 others, all caught). 6 findings (3 P2, 3 P3), all terminal: 5
fixed, 1 fixed in part with the rest stated. The material ones: the week line still printed a default week 1 (now
not set or unavailable, behaviourally tested), and the push-copy pattern list could not converge (the text is now
pinned line by line by a golden).

## Deploys after merge

`weekly-report`, `i-see-you-callout`, `streak-guardian`, `morning-alert`, `ai-proxy`, plus any function whose bundle
holds a changed `_shared/` file (found by emitting every payload from the merge commit). The live version of each is
read first as the rollback.
