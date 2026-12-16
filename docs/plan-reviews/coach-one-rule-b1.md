---
branch: coach-one-rule-b1
date: 2026-12-16
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/coach-one-rule-b1-bpass.md
---

# Plan-review record — coach one-rule Batch 1 (OI-597, OI-598, OI-594, OI-616)

Plan: `docs/plans/coach-one-rule-batch1.md` (v3). Rule 25 (coach and app use one rule). Execution mode: inline,
one worktree, one PR. Edge Functions touched (`expiry-reminder`, `streak-guardian` change bytes), so L-tier: two
review rounds, B-pass before merge, a founder go per deploy. Not catastrophic (OI-608, the payment unit, was split out
by the founder before planning).

## Founder decisions (chat, 2026-12-16)

- D1 OI-597: the push uses the app banner's words ("in 0 days / 1 day / N days").
- D2 OI-598: the streak warning (8 pm push AND in-app coach card) starts at a live streak of 7+ days, on both sides.
- D3: freeze wording and the 7/14/30/50/100 milestone texts wait for Batch 4 (OI-607).
- D4 OI-594: 8 weeks on both sides.
- OI-608 split into its own catastrophic-tier batch.

## Review arc

- **Round 1** (context-blind Sonnet seat, read-only, every claim checked against the code): 14 findings, 5 P1. The
  material ones: the registry test's T3b rule for the partial-day rows; the wrong extraction point in U4; the day-14
  milestone consequence of a stricter push audience (this led to the founder's D2, a different rule); the missing
  Train / exhaustive-switch sites for U3; the -0 hazard of `Math.trunc`. All folded into plan v2.
- **Round 2** (fresh context-blind seat on v2): 11 findings, 3 P1, none a repeat of round 1. A deleted method name
  (`calculateCurrentStreak` -> `currentStreak()`); the streak-guardian test fake comparing numbers as text (would
  have silently dropped candidates at the new threshold); registry T4/T6 for `test:` rows; and one factual correction
  the founder was told about: a far day swap IS reachable through a coach-scheduled template day. All folded into v3.
  The remaining findings were mechanical (exact push sentence, a past week keeping its own lock, the archive step's
  name). Rounds converged: round 2 found no new design issue.

## Ground truth

Every file:line in v3 was re-read on `main` @ `6723f0f3d` and on the branch; the D4 claim was re-measured
(`schedule_template_planner.dart` refuses only past dates).

## B-pass

B-pass ran 2026-12-16 on 99362ef55 (4 findings: 3 fixed, 1 informational); review `docs/reviews/coach-one-rule-b1-bpass.md`. The founder sets `bpass: accepted` after reading it.
