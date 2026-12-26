---
branch: flip-goal-change-stamp
date: 2026-12-25
plan: docs/plans/flip-goal-change-stamp.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/0a5a11dee-review.md
---

# Plan-review record: the switch-on of the day a goal last changed (`enable_goal_change_stamp`, OI-306)

**Round 1** (v1, one seat without context): `needs-changes`, 0 P0, 1 P1, 3 P2, 3 P3. The P1: "live" was not defined, so the three checks before the merge are named in the plan. **Round 2** (v2, another seat, with the draft): `needs-changes`, 0 P0, 1 P1, 3 P2, 4 P3. The P1 was right: three tests of the draft were red, because the app cut a day in the future where the server's rule did not. The answer takes that difference away: one rule on both sides, and the cut once, for the three readers that count from the day. Every point and its answer is in the plan's sections 7 and 8.
**Ground truth.** The readers and writers were read on `main` at 251d65805 with pull request 643 merged on it; whether the column is there is checked on the live database before the merge (plan section 3).
**Convergence.** Round 2's P1 was answered by a simpler design, not by an addition; no point is open. After the two rounds the change was carried onto main with pull requests 642 to 653, 643 among them; nothing in it was decided anew.
**The founder's word** on the switch-on page (its ten decisions, "Captain's Log Switch-On"), in chat on 2026-12-25, about 01:20 IST: "Number 1, OK to the page on captain's log switch. Yeah, OK to the page."
**The three checks before the merge** (plan, section "Goes in only after"):
1. Read on the live project on 2026-12-25: `goal_changed_at` is there (`timestamp with time zone`, nullable, no default); `authenticated` may insert, update and select it; the four policies of the table are by row; its one trigger looks at the onboarding answers. The API answers a request for the column with 200, and for a column that does not exist with 400.
2. One write through the API with the token of a test account: case T2b of `test/supabase/sync_service_test.dart`, by a run of `Live Integration` on this branch. Done on 2026-12-25 on the founder's yes in chat ("Ok", about 08:35 IST): run 51714278327 on commit 4e7147fe6, all green, T2b among them (two goals, two days, each read back as written). The run cleans up after itself: no profile holds a day afterwards.
3. On main: `supabase/migrations/223_user_profile_goal_changed_at.sql`, no draft left, the ledger and the live-column list hold it.

**Live:** nothing by this change alone; the column's migration went in with pull request 643, on its own founder go.
