---
branch: remote-tests
date: 2026-12-24
blast_radius: platform
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/remote-tests-bpass.md
---

# Plan-review record: deliberate breaks (mutants) on GitHub's machines

Plan: `docs/plans/remote-tests.md`. Tier L (a new workflow, process tooling), blast radius platform. Execution mode: inline.
Founder decision 2026-12-24 (chat).

Four context-blind Sonnet plan rounds. Two on an earlier design (a snapshot of an uncommitted tree on a throwaway branch), which found 5
and then 6 serious faults; that design was dropped for a smaller one (CLAUDE.md §4.12.1). Two on this design, the second on the
post-first text, plus a re-check of the folded text: see plan section 7. Converged.

Ground truth: the JSON report formats, the reach of a kill through `setsid` and the behaviour of `dart analyze` were each proved by a probe with
the real Flutter 3.41.4; four of the recorded reports are the test fixtures. The self-test spec was run with the real Flutter in a throwaway
clone: caught, survived and did not compile, as expected, 100 seconds.
Mutations: plan section 8.
