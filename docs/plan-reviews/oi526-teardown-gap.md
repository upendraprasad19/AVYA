---
branch: oi526-teardown-gap
plan: docs/plans/oi526-teardown-gap.md
blast_radius: platform
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi526-teardown-gap-bpass.md
---

# Plan Review — OI-526 piece 1: web sign-out no longer waits for other tabs

- **Scope of this merge:** on web, sign-out empties each per-user Hive store and keeps the database instead of
  deleting it; a tab that loses its sign-in elsewhere reloads once through the splash; off switch
  `disable_web_wipe_without_delete` (removal: OI-541). Android and iOS unchanged. Bug record `9d5d5e`.
- **Not in this merge:** the rest of OI-526 (plan section 8), which stays open; OI-539, OI-540, OI-542 and OI-545.
- **Blast radius:** `platform` (`scripts/blast_radius_from_diff.dart` over the branch's changed paths).
- **Plan rounds:** 4 context-blind Sonnet rounds. Round 1: not converged (1 P0, 5 P1), so the unit was split from five
  changes to one. Round 2: 1 P1. Round 3 (the reload design): no P0/P1. Round 4: 1 P1 (the auth stream replays only
  the latest event), fixed; its confirmation of v5: converged, no P0/P1/P2. Dispositions: plan sections 10 to 13.
- **Code review:** two seats, 9 findings, all fixed (review file; plan sections 14 and 15).

## Ground truth verified (2026-11-30)

- Reproduced with the founder on the live web app with two tabs: sign-out stopped after the first store's delete until
  the second tab was closed.
- The cause was read from the library sources in use (Hive 2.2.3 web backend; `supabase_common` `ReplaySubject`).
- Supabase project `dedsavbjuwgarrhphgnl`: SELECT and log reads only; no write, migration or deploy.
- Browser checks on this server (not part of CI): with other connections holding all 7 databases the new path finished
  in 11 ms and the old one blocked; on the rebuilt release app the reloaded tab's screens are as recorded in the bug
  record `9d5d5e`.
- **Not shown:** two really signed-in tabs on the deployed fix; iOS Safari; that the 28 November iPhone hang had this
  cause.
