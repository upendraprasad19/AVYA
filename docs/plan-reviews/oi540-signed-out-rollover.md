---
branch: oi540-signed-out-rollover
plan: docs/plans/oi540-signed-out-rollover.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi540-signed-out-rollover-bpass.md
---

# Plan Review - OI-540: no day rollover without a session, Crashlytics only where it exists (programme step 9, piece A)

- **Scope of this merge:** `DayRolloverObserver._doRolloverWithRef` and `reckonAndNotifyAfterRestore` return before any await while
  `HiveUserSession.currentOwnerFullId` is null and store nothing; a new `lib/core/utils/crashlytics_guard.dart` (`crashlyticsEnabled`,
  `crashlyticsAvailable`) guards all five `FirebaseCrashlytics.instance` uses outside `main.dart` (`auth_provider.dart` unbind and bind,
  `error_telemetry.dart`, `app.dart`); the bind gets a `.catchError`. Client only. OI-540 stays OPEN until the bunched device check.
- **Not in this merge:** the OI-526 gaps 1 and 3 (piece B, merged as #393) and the 20 s ceiling / OI-208 (piece C, own branch): step 9
  was split (CLAUDE.md 4.12.1).
- **Founder decisions:** the programme of 2026-12-01 ("go with your recommendations": merge each step once the required checks and
  reviews pass, short report after); 2026-12-02: device checks bunched at the end; "continue with discipline".
- **Tier and blast radius:** L by CLAUDE.md 4.12.6 ("auth => L"); blast radius `account` for every touched file (`day_rollover_service`,
  `error_telemetry`, `app.dart`, `auth/**`, the new `crashlytics_guard.dart`), so the plan review, the 4.12.8 gate loop and a B-pass apply;
  `bpass: accepted` is required only from `platform` and is recorded separately if the B-pass runs.
- **CLAUDE.md 4.6 judgement (kill switch):** none. The old path is "no guard" and the new code is a pure early return that stores nothing;
  the Crashlytics predicate is the same call on a phone and a VM (`kIsWeb` false), so there is no second path to keep. Stated for review.
- **Execution mode (decided at batch start):** inline, one worktree (`oi540-signed-out-rollover`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (v1, two seats; folded into v2): five findings on the test design and the site list (an absence assertion
  after a fixed delay can pass by timing: an awaitable seam; the real observer's Timer must be created inside `runAsync`; the
  sweep window and the site count must be measured; the `last_known_date` assertion on the skip path needs the gated path). Round 2
  (v3, one seat, after piece B merged and the plan was re-based on `f6b75f7d`): CONVERGED, no P0/P1, five P2 and seven P3, all
  folded into plan section 3.3 and the test rules: the order "close the session, `init`, THEN stale date" (`init` stores today's
  date, so clearing before it keeps the test green with the guard deleted); no reason filter on the telemetry assertion plus the
  rank and ensure seams; an end-to-end resume wiring test instead of a counter that does not exist; the services and auth CLAUDE.md
  rows and the SoT entry; the residual in-flight window stated and accepted; the T8 window widened to 600 (the real distance is 427,
  not 376); the missing `hive_user_session.dart` import; comment hygiene inside the two edited methods (four source-grep tests index
  into their bodies).
- **Ground truth:** every cite and claim of the plan (the callers of `runRolloverNow`, `_checkAndRollover`, `reckonAndNotifyAfterRestore`;
  `UsageCounterService.checkAndResetCounters` with no try/catch; `MigratedKey` with the owner null; the five Crashlytics sites and the
  four importers; the existing tests that reach the two methods all hold a session; the sibling piece B's owner-first wipe) was re-read by the
  round-2 reviewer against the code at `f6b75f7d`.
- **Build-time evidence:**
  - New tests written first (the seam and the predicate stubbed with a wrong body): T1, T2, T4, T6, T7 (both), the T8 per-use test and
    T10 failed on ASSERTIONS; T3, T5, T0, the site-count and importer tests describe unchanged behaviour and pass by design.
  - B-pass (2 seats, `docs/reviews/oi540-signed-out-rollover-bpass.md`): no P0/P1; one fold round (naming row section, stale registry and plan cites, T8 now requires `if (crashlyticsAvailable)`, T0 deadline 15 s), one accepted edge (`init` stores the date with no owner check).
  - 17 mutants (16 + the nearby-alias mutant after the B-pass) applied one at a time to one source file (match count 1, original bytes restored), the three test files run; a load error
    does not count: guard dropped in `_doRolloverWithRef` 3 red, in `reckonAndNotifyAfterRestore` 1; inverted 5 and 2; skip path stores the
    date 3; guard after the counter reset 2; reckon guard skipping only the tick bump 1; guard only in `_checkAndRollover` 1; predicate
    without `!isWeb` 1, without `!isDebug` 2; the four site mutants (`!kDebugMode` back) 2, 1, 1, 1; `catchError` removed 1; the getter with
    `isWeb: false` 0 on the first run (a VM cannot see `kIsWeb`), 1 after the getter body was pinned (T7c, a presence pin, said plainly).
  - Whole-project `flutter analyze --no-fatal-infos`: 0 warnings, 0 errors. Registry parity gate: pass (cites shifted by a script, one
    false shift of a non-lib range found by the gate and redone). New and neighbouring tests: 208 passed.
