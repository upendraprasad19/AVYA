---
branch: web-update-bar
date: 2027-01-01
plan: docs/plans/web-update-bar.md
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/4fa97abcb-review.md
---

# Plan-review record: a bar that says a new web version is ready

Round 1: not converged; the open pages are asked, not counted; unsaved results ask instead of hiding the bar for days. One finding not taken (the version line of `pubspec.yaml`), reason in the plan. Round 2: not converged; a refresh after a web payment would have cut the backup of a late webhook, so the bar stays away until it is confirmed. Round 3, on the changes only: the coach's dictation counts as unsaved, the tap looks at every condition first; both folded as suggested, nothing open.

Tried in Chromium with two builds of the real bar: old build, release, return to the tab, bar, sheet over it, typed text, question, refresh, new build.
