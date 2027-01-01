---
branch: coach-answer-buttons
date: 2027-01-01
plan: docs/plans/coach-answer-buttons.md
blast_radius: account
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/6c50fbcad-review.md
---

# Plan-review record: answers as buttons in the coach chat

Round 1: not converged, 2 P1 and 7 P2. Round 2 (another reader): 2 P1 and 4 P2 (a rule by sentence would have rewritten "Do NOT SKIP your warm-up"). Round 3, the rule written as code and run: 1 P2 (small letters, "Select skip rope"). Round 4: converged, no P1 and no P2; the joined small-letter name was folded, the line-break case stays as it is (safe side).

Found while building, not in the plan: cards in the chat list had no key, so a second self-saving card took over the first one's stopped timer (diagnose b7e4d2).
