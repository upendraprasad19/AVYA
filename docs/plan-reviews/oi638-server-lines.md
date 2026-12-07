---
branch: oi638-server-lines
scope: OI-638 unit 2, the server port of the "target weight reached" rule and the two near-goal push lines (morning-alert, streak-guardian)
date: 2026-12-07
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/fa430aa4e-review.md
---

# Plan-review record: OI-638 unit 2 (platform)

Plan `docs/plans/oi638-server-lines.md` (precedence: section 6 over 5 over 1 to 4). Founder
decision 2026-12-07: "one rule: within 0.5 kg". Execution inline. Bug fix, diagnose `a91d4f`;
closes OI-638. No migration, no cron change, no new push text, no kill switch (plan 5.1). The
`morning-alert` and `streak-guardian` deploys are live steps, each with the founder's own go.

## Review arc (context-blind Sonnet reviewers, each verifying claims against the code)

- **Round 1: converged**, no P0 / P1 (4 P2, 3 P3 folded as section 5): the tier and the
  missing flag stated; the gaps list is what pins the rounding; handler-level tests in place
  of a source pin; the registry rows and what the OI closure must say.
- **Round 2 (on the post-round-1 plan): converged**, no P0 / P1 (3 P2, 4 P3 folded as
  section 6): the server's input is the profile weight; the morning alert's deploy proof uses
  generate mode; goal keys are matched exactly on both sides.

## Ground truth

Both rounds read both functions, their handlers and harnesses, the snapshot builder, the
daily-snapshot merge and the registry test. Live read (read-only): the stored snapshots carry
`profile.primary_goal` for every row with a target. 16 mutations by the author (15 red, 1
equivalent), 20 by the B-pass reviewer (18 red, 1 equivalent, 1 survivor fixed and red). CI
green on the reviewed head.
