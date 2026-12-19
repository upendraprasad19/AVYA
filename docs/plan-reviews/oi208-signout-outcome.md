---
branch: oi208-signout-outcome
plan: docs/plans/oi208-signout-outcome.md
blast_radius: platform
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi208-signout-outcome-bpass.md
---

# Plan Review - OI-208 piece C2: `signOut()` tells its caller what happened (programme step 9, last piece)

- **Scope of this merge:** `AuthNotifier.signOut()` returns a `SignOutOutcome` (`completed`, `recovered`, `unrecovered`, `superseded`, `notSignedOut`) decided by the pure total `classifySignOut` from what is true afterwards; `runSignOutBounded` owns the 20 s ceiling and a 3 s recovery (a second release of the device identity behind C1's supersession rule); a per-run token guards `signOutInProgress`, the join slot and the state reset; the three callers assign the outcome, show a hedged notice only for `unrecovered` and `notSignedOut`, and leave for `/sign-in` only when the user is signed out; the step-9 closure ledger `oi526-teardown-gaps`.
- **Not in this merge:** a stand-down flag for the abandoned teardown and `stillCurrent` threading into the RevenueCat release (both built in plan v3 and cut in round 3, residual stated in the plan), the device checks (bunched at the programme end), the removal of the kill switch (OI-566). OI-526, OI-208 and OI-540 stay OPEN.
- **Founder decisions:** the programme of 2026-12-01 ("go with your recommendations": merge each step once the required checks and reviews pass, short report after); 2026-12-02: device checks bunched at the end; "continue with discipline".
- **Blast radius:** platform on the diff (`auth_session_epoch.dart` and `lib/features/auth/**` are account). Pipeline: plan review x4, the 4.12.8 gate loop (whole-project analyze, pre-commit gates, CI via `land_pr --ci-only`), B-pass, merge via `land_pr`.
- **Execution mode (decided at batch start):** inline, one worktree (`oi208-signout-outcome`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (v1): NOT converged, 1 P0 (pinned signatures) and 5 P1 (gate ownership, `superseded` swallowing the spurious case, a reachable survivor, a TOCTOU in the release, web releasing nothing). Round 2 (v2): NOT converged, 3 new P1 (the notice can lie because the teardown is not cancelled, no run ownership, the pin sweep missing the release function). Round 3 (v3): NOT converged, 1 design P1 and the size rule: the stand-down flag was incomplete in three places and ended worse than C1 alone, so the unit was cut (no flag, no `stillCurrent`, no RevenueCat change). Round 4 (v5): converged, no P0/P1, four P2 and three P3 folded. Findings by round are in section 9 of the plan.
- **Ground truth:** gotrue 2.27.1 from the pub cache (`signOut(local)` removes the session synchronously before its network call), every writer and reader cite of the plan re-read against `7ebb1c3d`, the ten timelines of the classifier table walked by a seat in round 3.
- **Build-time evidence:**
  - Tests: a classifier table plus an exhaustive 192-row loop against an independent oracle, the runner under fakeAsync, the REAL `signOut()` on the C1 harness (twelve scenarios), a derived sweep of every caller (call sites, tear-offs, one navigation), the confirm-email screen for each outcome; five source-grep pins repointed, not loosened.
  - Mutation proof: 58 mutants, 54 red on the final tree, 3 first-pass survivors killed by new tests, 1 equivalent (A03, stated in the diagnose), 0 survivors; M58 (the state-reset token term) was added in the fold round.
  - Whole-project `flutter analyze --no-fatal-infos`: 0 warnings, 0 errors. CI on PR #403 green on `25683076` (full suite, sweeps ran); the fold round re-ran the touched tests and the gate loop.
  - B-pass (two fresh seats, no P0/P1): `docs/reviews/oi208-signout-outcome-bpass.md`, 13 findings, all folded or answered.
