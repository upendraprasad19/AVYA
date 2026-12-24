---
branch: launch-restore-tick
date: 2026-12-24
plan: docs/plans/launch-restore-tells-screens.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/29a72207f-review.md
---

# Plan-review record: the launch restore tells the screens when it is over (OI-728)

**Round 1** (v1 and its draft, one seat without context): `needs-changes`, 0 P0, 1 P1, 4 P2, 5 P3: the draft turned a text pin of `legacy_goal_heal_behavioral_test.dart` red, the list of who meets the fault was wrong in one place and missed the new user, the open boxes were no condition and there was no way back. **Round 2** (v2 and its draft, another seat): small changes, 0 P0, 0 P1, 1 P2, 6 P3: one sentence in Home's rules became false with this change, three statements of the plan were wider than true, and two breaks (another account's boxes open, a cancelled reload counted as covering) stayed green in the new file. Every point and its answer is in the plan's sections 8 and 9.
**Ground truth.** The writer (`SyncService._restoreIfNeeded`), the one method that counts the tick up and every reader of it (`grep -rn "restoreCompletedTick" lib`) were read in the tree at `af7ee1143`; the earlier refusal of the same bump (plan round 1 of `swap-title-and-launch-refresh`, 2026-10-04) and what removed its reason (`b4e7a1`) are in section 2.
**Convergence.** The second round changed no line of the code. Thirteen breaks, thirteen red (fourteen after the code review, plan section 11); the 85 neighbouring test files were green on the same code.

**Live:** nothing on the server. The app's part is live in the web app with the merge; `disable_launch_restore_tells_screens` is the way back.
