---
branch: first-week
date: 2026-12-26
plan: docs/plans/first-week.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/036625b1d-review.md
---

# Plan-review record: the first week of a new user

**Ground truth.** Read at 5bba203d4: the two writers of a plan's rows, every caller of `generateAndSchedule`, every reader of `plan_start_date` and of `reason: 'pre_onboarding'`, Home's rest day. Seen in a local web build with a new account on a Saturday.

## Round 1 (2026-12-26, a context-blind seat on 36efd6527): needs-changes, 1 P1, 2 P2, 5 P3

| Finding | Answer |
|---|---|
| P1: a template or a coach's workout on the weekend before the plan begins counts as a finished phase; the reconciler raises the phase for good | Right. `pastPhaseBlocks` answers none when every earlier row lies in the seven days before the start (also the rows of a sign-up that was tried twice). A row eight days before counts as before. Tested with the real template writer. |
| P2: the next session stays when a coming day changes and today has no row | Right. The row of today tells its followers of every refresh; tested. |
| P2: Train offers START for Monday's session on the Saturday before | Right. No session of the plan before it begins, the card says when that is, and a session put on that day by hand is shown. |
| P3: two wirings without a test | Source pins for the joining day and both cards. |
| P3: the repeat path has no test | It has one through `buildRepeatPinsForAdvance`. For somebody whose first week lacks a session, week 3 stands in; that is meant. |
| P3: two clock reads at the sign-up | One reading, given to both. |
| P3: phones far from IST, the coach's "week 1", one session in the first week | Said in the plan. |
| P3: praise without a rest row; the followed row read once | Both have a test now. |

## Round 2 (2026-12-27, another context-blind seat on 359bf4c21): needs-changes, 0 P0, 0 P1, 1 P2, 5 P3

| Finding | Answer |
|---|---|
| P2: five breaks of its own left every test green, among them the rule on the seven days with more than one row, and Train's card | Right; each has a test, the card one that draws Train. **Writing the first of them showed a fault the seat had not named:** rows that came back from the cloud carry no phase and are counted in windows of 28 days from the earliest row, so a workout on the weekend before the first plan made one finished phase two, and the reconciler, which runs after a restore, would have raised the phase to 3 for good. The count begins on the Monday now. It can only get smaller by that, never larger. |
| P3: the stand-in of week 3 also changed the repeat for accounts that exist (a session moved or replaced in week 1) | Right. It stands in only for a day before the sign-up. |
| P3: "only an account that finishes its onboarding is touched" is false | Right; the plan says what changes for everybody. |
| P3: a placeholder in the code; a stale line, a miscounted heading; no register row for `firstPlanStart` | Corrected, and added. |
| P3: a sign-up tried again later in the same week leaves the first try's sessions in red | Right, and repaired: they become "Joined later" days. |
