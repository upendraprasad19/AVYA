---
branch: oi526-teardown-gaps
plan: docs/plans/oi526-teardown-gaps.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi526-teardown-gaps-bpass.md
---

# Plan Review - OI-526 gaps 1 and 3: owner-first session wipe (programme step 9, piece B)

- **Scope of this merge:** `HiveUserSession._deleteAllFilesForCurrentUserLocked` clears the owner, hash and `currentOwnerListenable`
  before its first close and sets `isSessionWipeRunning` (lowered in a `finally`); `wrapUserScopedBox`, `ensureOpenedForCurrentSession`,
  `MigratedKey.write`, the router's session gate (`AppRouter.ownerOpenForGate`) and sign-out redirect read the flag; a same-owner
  `openForUser` / `ensureOpenedForCurrentSession` reopens only the closed boxes (never deletes, 60 s rest per failing box);
  `_closeAllLocked` gets a per-box catch and a `finally`. Kill switch `migrationBox['disable_signout_teardown_hardening']`
  (OI-566 removes it). Client only. The programme question "does a load running at sign-out hit closed storage" is answered in
  the diagnose doc with no code change.
- **Not in this merge:** OI-540 (piece A, own branch) and the 20 s ceiling / OI-208 (piece C, own branch): step 9 was SPLIT after
  round 1 (CLAUDE.md 4.12.1); each piece ships through its own plan review, B-pass, CI and merge. The OI-526 board entry stays
  OPEN (device checks bunched at the programme end).
- **Founder decisions:** the programme of 2026-12-01 ("go with your recommendations": merge each step once the required checks and
  reviews pass, short report after); 2026-12-02: device checks bunched at the end; "continue with discipline".
- **Blast radius:** platform (`hive_user_session.dart`, `guarded_box.dart`, `sync_service.dart` are platform in
  `docs/blast_radius.yaml`; `migrated_key.dart` and `app_router.dart` account/feature by directory). Pipeline: plan review x2+,
  the 4.12.8 gate loop, B-pass, merge via `land_pr`.
- **Execution mode (decided at batch start):** inline, one worktree (`oi526-teardown-gaps`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (v1, two seats: mechanism; tests/process): the unit held six items; 5 P1 on the session/ceiling half
  (owner-first widens the `MigratedKey` shared-box leak; the router change untestable without extraction; no native loop hook and
  the hook could not throw; the ceiling tests undrivable without seams; a late teardown can wipe a new same-user sign-in) and both
  seats said the unit is too large: SPLIT into A, B, C. Round 2 (v2, one seat): NOT converged: one P1 (the `_closeAllLocked`
  throwing-close proof had no workable seam), P2s (the old 4.3 sink predicate only changed a check inside the wipe's own
  milliseconds: dropped; the new `migrationBox` read must be silent; a hardening-cache reset; the `MigratedKey.delete` guard was
  unnecessary: dropped; the repair must never delete), literal pins listed. Round 3 (v3, one seat): CONVERGED, no new P0/P1; two P2
  folded into v4 (an open-failure seam + test for the repair, a 60 s cool-down so a box that cannot open does not flood the lock
  and telemetry), P3s folded.
- **Ground truth:** every cite of the plan (writers, readers, listeners, the 10 `currentOwnerFullId == null` sites, the ~120
  `ensureOpened` callers' null handling, gotrue's synchronous session removal, `service_providers.dart`'s registry hook, the
  router truth tables, the source-grep pins around the edited files) was re-read by the reviewers against the code at `e656314d`.
- **Build-time evidence:**
  - New tests written first: hook seams wired with no behaviour change, then run against the unchanged behaviour: T1, T1b, T2, T3,
    T4, T6, T8, T8b (both modes), T9, T11, T13, T14, the router and presence tests all failed on ASSERTIONS (T7 and T7b describe the unchanged behaviour and pass against the old code by design; the switch mutants are their protection). An earlier run with
    the hook unwired showed several probe tests green with zero probes, so every probe test now asserts the hook ran at all 7 steps.
  - 23 mutants applied one at a time to one source file (match count 1, original bytes restored), the five test files run; a load
    error does not count: owner cleared after the loop 13 red; flag never set 6; plain clear instead of finally 2 (first version
    was a LOAD ERROR, redone as `finally {}` + clear after); `wrapUserScopedBox` guard dropped 3, its `supabaseAuthUid != null`
    term 2; `ensureOpened` guard dropped 2; `MigratedKey.write` guard dropped 2; `ownerOpenForGate` without the wipe term 2,
    without the owner term 1, AND for OR 3; `postSessionRedirect` argument term dropped 1 (presence pin only); repair dropped 4;
    `ensureOpened` fast path ignoring the box check 2; switch polarity at the wipe 14, switch read inverted 19, switch never read 3;
    `_closeAllLocked` per-box catch removed 1; its `finally` removed 1 (first version a LOAD ERROR, redone); repair deleting a
    corrupt box 2; cool-down dropped 1; wipe clearing only the hash 5, only the full id 2, leaving the listenable 4.
  - Whole-project `flutter analyze --no-fatal-infos`: 0 warnings, 0 errors. Registry parity gate: pass (ranges re-pointed by text).
    New and neighbouring tests: 65 + 320 passed, including piece 1's `hive_web_signout_wipe_behavioral_test.dart`.
