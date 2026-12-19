---
branch: oi563-late-tail-session
plan: docs/plans/oi563-late-tail-session.md
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi563-late-tail-session-bpass.md
---

# Plan Review - OI-563: the splash's late init tail opens the Hive session of a user parked on /sign-in

- **Scope of this merge:** the splash records where `_navigateNext` sent the user and skips the session-opening steps of its
  late init tail (`pushSnapshot` through `pruneOld`) when it routed away from the `/restoring` gate (or never routed and is
  gone) and no Hive owner is open; a pure decider `SplashScreen.lateTailMayOpenSession`; one kill switch
  `disable_late_tail_session_guard` (removal on OI-561, extended); one test seam `SupabaseService.markInitializedForTest`.
  Client only: no server, schema or Edge Function change; `sync_service.dart`, `hive_user_session.dart`, `app_router.dart` untouched.
- **Not in this merge:** routing the parked user to `/restoring` on a late completion (option a, rejected), OI-564 (the
  `pushSnapshotNow` compile-to-send owner window), the 12 s ceiling itself.
- **Founder decisions:** the programme of 2026-12-01 (each step merged once the required checks and reviews pass, short
  report after); the task of 2026-12-02: work OI-563 per CLAUDE.md, own worktree, plan reviewed twice before any code.
- **Blast radius:** account (`lib/features/auth/**`, `docs/blast_radius.yaml:438`; `supabase_service.dart` falls to
  `lib/core/services/**`, account). Tier L under CLAUDE.md 4.12.6 (auth): full x2 plan review plus the 4.12.8 loop.
- **Execution mode (decided at batch start):** inline, one worktree (`oi563-late-tail-session`), reviewers fresh Sonnet.
- **Plan rounds:** 3 context-blind Sonnet rounds, each on the plan after the previous round's folds.
  - R1 (v1, two seats): NOT CONVERGED, 6 P1 (a skip condition keyed on `mounted` alone that would skip a legitimate
    `/restoring` user by timing; no seam making `isAuthenticated` true; a vacuous red-before-fix witness; a dead wipe
    term; a false "runs at /restoring" cost claim) and 9 P2.
  - R2 (v2, two seats): NOT CONVERGED, 1 P1 (the drain did not pump the fake zone, so the real opener never progressed)
    and 7 P2 (the null discriminator was the same bug through another door; cost-table errors; teardown order; held seed;
    client cleanup; two misattributed mutants; mapping cases; source-pin list). The production design did not change in
    round 2 beyond one formula term.
  - R3 (v3, one convergence seat): CONVERGED, 0 P0/P1, three P2 test-hygiene items (telemetry seam, drain predicate, pending
    timers), folded into section 7.1 of the plan.
- **Ground truth:** every file:line, "only X calls Y" claim (the callers of `evaluateEntitlementAtBoot`, `checkAndSync`,
  `SyncQueue.drain`, `ensureOpenedForCurrentSession`) and gate-mechanics claim (validator fields, Gate 42 key form, the
  source pins on `splash_screen.dart`) was re-read against the code in at least two rounds; the main author re-read the two
  round-1/2 P1 premises (`splash_screen.dart:160-175` ceiling wraps the whole tail; `supabase_service.dart:152-170` and `:97`)
  first-hand.
- **Build stage (done, 2026-12-03):** tests written red first; 18 mutants run by test name on the final tree plus the seat C
  holes (all red); whole-project `flutter analyze --no-fatal-infos` with 0 warnings; review CI on the first head green after one
  stale source pin was repointed (shard 3/4); the self-initiated B-pass (CLAUDE.md 4.3): three fresh Sonnet seats (production,
  tests and docs, then a mutation seat on the fixed tree), 15 findings (2 P1, both fixed: a false-green in the negative
  assertions and a decider placement no case held), recorded in `docs/reviews/oi563-late-tail-session-bpass.md` with
  `verdict: accepted`. OI-564 (a separate PR, merged to main on 2026-12-03) is not part of this change; this branch was
  synced with it by `sync_with_main.sh`.
- **Still needs the founder:** the go to merge (`sh scripts/land_pr.sh 406`), and the on-device check (a start slower than
  12 s on an empty store), which stays on OI-561's blocked-on text.
