---
branch: as5a-next-weight
date: 2026-12-22
plan: docs/plans/athlete-state-as5a0-last-line-refresh.md
blast_radius: feature
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/8f9f70a57-review.md
---

# Plan-review record: AS5a-0, the LAST line follows new logs, a restore and an account change

It states what the seats reported.

**Round 1 (two seats, on the AS5a plan v1, `docs/plans/athlete-state-as5a1b-learned-try.md`, where this fix was D3).** Both `needs-changes`. Both found the stale LAST line real from the code; seat A confirmed it with a probe test in its own copy (the provider kept its first value after a second row was written). Both asked to split it from the switched-off next-weight landing, because a fix with no switch breaks that landing's "switch OFF is byte-identical" claim. Seat A rejected watching `calendarWeekProvider` (swaps invalidate it mid-session); seat B asked for the real completion path in the test, the existing tests named and run, the signed-out case and a decided mid-session meaning. All folded in this plan's v1.

**Round 2 (a fresh seat, C, on this plan's v1).** `needs-changes`, small: no P0 or P1, one P2 (a throw after the rows were written skips the success batch; invalidate in `_persistCompletion`'s `finally`, which exists for the PR list), six P3 (a cite, two writers missing from the table, the restore claim too strong: the launch restore does not bump the tick, the tick's other bumpers, how to drive each test, which docs). The seat applied the token watch, the signed-out return and the tick watch in its copy and ran five existing readers of the provider: all green unchanged. Folded in v2.

**Confirming pass (seat C, on v2).** Converged; one new P3 (a mutant line), fixed.

**Tier.** M by the S/M/L rule (the diff stays in `lib/features/train/**`, but the bug is of a recurrence class: a provider a writer forgets to refresh). No switch: it is a bug fix. Nothing server-side; nothing deployed. Blast radius `feature`, read from `scripts/blast_radius_from_diff.dart` over every path of the diff (the draft said `account` before it was run). The code review still runs, because tier M takes the full pipeline.

**B-pass.** A Sonnet seat on `8b9cbe6a8` (0 P0/P1, 2 P2: REVIEW WORKOUT compared a session with itself; the OI-728 premise too wide; 3 P3), fixed in `8f9f70a57` (`docs/reviews/8b9cbe6a8-review.md`); a second seat on that fix (0 P0/P1, 5 P3: a lift added after a failed save, two unpinned orders, a false restart sentence, the OI-728 wording in some places only), fixed in the acceptance commit (`docs/reviews/8f9f70a57-review.md`). Accepted by the author under the founder's delegation.
