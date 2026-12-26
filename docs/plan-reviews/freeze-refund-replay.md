---
branch: freeze-refund-replay
plan: docs/plans/streak-freeze-refund-replay.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/freeze-refund-replay-508-review.md
hermes: accepted
hermes_report: docs/audit/2026-12-12-hermes-streak-refund-replay.md
---

# Plan review - the streak freeze refund replay (OI-674, PR 508)

- **What:** the server's refund step paid back a wrongly spent freeze at any age. The replacement pays it only for this week or
  last week, and only when no later missed day of last week went without cover (a missed day the same call judges is charged by
  the passes instead). One function replaced (`_settle_streak_freezes_at`), nothing else.
- **Founder (2026-12-12):** reported 2 freezes instead of 1 and gave the rule ("any refund which was supposed to be happened was
  supposed to be consumed also last week"); left the design to the plan. The live apply and the correction of his row each need
  his own go.

## Rounds

1. **Round 1 (2026-12-12)**, context-blind, on plan v1: the 28-day bound was arbitrary and a read-count claim was wrong; v2 replaced
   it by "complete evidence since the spend"; cap before replay; an unreadable week split from an absent day.
2. **Round 2 (2026-12-12)**, context-blind, on the post-round-1 plan (v2): two P1 (a week with no rows is never listed, so v2 denied
   for good; a v2 denial could turn into a payment months later). Both removed with their cause: v3 bounds the rule to this week
   and last week. The founder row correction removes the marker.

The code review (four seats, one P1 fixed) and the deep review (three seats, no P0 or P1) ran on the draft after CI was green.

## Ground truth

Read from the live project, read-only, 2026-12-12: the founder's row (count 2, both markers, stamp 2026-12-07, server-owned), his
last week's missed days, the day types and statuses stored across `user_schedule_weeks` (workout, rest, custom_template, logged;
planned, rest, completed), and that of 45 `user_progress` rows exactly one carries a refund marker older than last week (his).
The draft is rehearsed by `test/sql/streak_settle_local.sh` (174 checks) on top of migrations 207 and 208.
