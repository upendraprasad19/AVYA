---
branch: one-review-when-clean
date: 2026-12-24
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/one-review-when-clean-bpass.md
---

# Plan-review record: the Stop hook asks the right session about the right commits

Plan: `docs/plans/one-review-when-clean.md`. Blast radius platform (a hook, the commit wrapper). Execution mode: inline.

Two context-blind Sonnet plan rounds on a plan with two parts:
- Round 1: 0 P0, 0 P1, 3 P2, 8 P3; all adopted.
- Round 2, on the text after round 1: 0 P0, 1 P1, 3 P2, 3 P3. The P1 and two P2 were about the one-review rule. That part was withdrawn after a measurement
  (plan section 1), so nothing of it is in this merge. For the hook: one P2 (a landing within one turn is not asked, now stated) and wording. The hook part converged.

Ground truth: the payload's session id and the shell's `CLAUDE_CODE_SESSION_ID` were captured in one session and are equal; the wrong count was seen live
("23 unpushed" on a branch without a commit). Breaks: plan section 3 and the code review.
