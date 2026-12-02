---
branch: oi545-web-start
plan: docs/plans/oi545-web-start.md
blast_radius: account
review_rounds: 5
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi545-web-start-bpass.md
---

# Plan Review - OI-545 + OI-542: the app start (programme step 2)

- **Scope of this merge:** a cold web load on any address starts Supabase before the router decides on sign-in
  (`AppRouter._authRedirect` sends it through `/splash`, `SupabaseService.initStarted`, `SplashScreen.next`), and the
  splash's late init steps read their services through a captured container so they survive the 12 s navigation
  (`_container`, `advanceProPhaseIfExpiredIn`). Two kill switches (removal on one new OI). Client only: no server,
  database or Edge Function change.
- **Not in this merge:** the cold `/reset` screen starting its own client (pre-existing, filed as its own OI with a
  terminal state at build start), the 12 s splash ceiling, a retry of a failed Supabase start.
- **Founder decisions:** the programme of 2026-12-01 ("go with your recommendations": merge each step once the
  required checks and reviews pass, short report after); 2026-12-02: device checks are bunched at the end, the
  OI-559 airplane-mode check is skipped, the friend most likely opens `app.icanbefitter.com` directly in Safari (not
  sure).
- **Blast radius:** account (`lib/core/**`, `lib/features/auth/**`, `pro_phase_advance.dart`). Tier L under
  CLAUDE.md 4.12.6 (auth): full x2 plan review plus the 4.12.8 loop.
- **Execution mode (decided at batch start):** inline, one worktree (`oi545-web-start`), reviewers fresh Sonnet.
- **Plan rounds:** 5 context-blind Sonnet rounds (two seats each in rounds 1 to 4, one convergence seat in round 5),
  each on the plan after the previous round's folds.
  - R1 (v1): NOT CONVERGED, 22 findings, 11 P1 (history and recurrence class, source pins, the advance slice, no kill
    switch, no reset seam for the singleton, cold `/restoring`, untestable `next` test, test seams).
  - R2 (v2): NOT CONVERGED, 14 findings, 5 P1 (the harness against the static router, the splash advance call site
    not pinned, `@visibleForTesting` across libraries, the registry concept did not exist, parity ranges).
  - R3 (v3): NOT CONVERGED, 14 findings, 4 P1, all in the test specification; the production design did not change.
  - R4 (v4): NOT CONVERGED, 18 findings, 5 P1 (the `_read` helper typing, the unsatisfiable advance log lines, a
    lock with no reset seam, an awaited Hive write in the tail). Production design unchanged for the third round.
  - R5 (v5): CONVERGED, no P0/P1, one P2 (the seed-overlap test's mutant reddened nothing) and two notes, folded in.
- **Ground truth:** every file:line, "only X calls Y" and gate-mechanics claim re-read against the code in rounds 1 to
  5 (the early-return line numbers, the six `ref.read` sites, the registry ranges, Gate 42 sibling keys, the seed
  prune); the friend's report is stated as "most likely OI-545, not proven".
- **Build-time evidence:** tests written and run first against the seams alone (9 of 12 router cases and the
  late-init case red on the unchanged behaviour), then the behaviour; 42 mutation runs of 36 mutants all red (one
  survivor, `hiveReady` forced true, became a source pin); whole-project `flutter analyze --no-fatal-infos` 0
  warnings, 0 errors; review CI green on `98971492` (full suite, sweeps ran).
- **B-pass (CLAUDE.md 4.3, self-initiated):** two fresh Sonnet seats on `98971492` (`docs/reviews/oi545-web-start-bpass.md`),
  8 findings, no P0/P1, two P2 (OI-563 the late tail opens the session of a user parked on `/sign-in`; a false
  "pushes carry `ownerChangedSince`" claim, corrected, with the pre-existing window filed as OI-564) and six P3, all
  folded or filed with a terminal state; six further mutants (the fold's own pins) red, one of which survived the
  first version of its regex and went red once anchored. A delta seat on the fold commit found three more P3 (the exemption-width test's trigger set, the rollover registry entry, stale cites), fixed in the next commit with two further mutants red.
