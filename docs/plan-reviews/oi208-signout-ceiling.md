---
branch: oi208-signout-ceiling
plan: docs/plans/oi208-signout-ceiling.md
blast_radius: platform
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi208-signout-ceiling-bpass.md
---

# Plan Review - OI-526 gap 2, data-safety half: the late sign-out teardown gate (programme step 9, piece C1)

- **Scope of this merge:** `AuthNotifier._teardown` captures `TeardownGate` (sign-in counter `AuthSessionEpoch`, `HiveUserSession.sessionOpenGeneration`, owner, departing uid, the kill switch) before any await and asks `_stepMayRun` before `clearAllData`, the session wipe, `auth.signOut()` and `unbindSessionIdentity()`; three pure, total, fail-open decisions in the new `lib/core/services/auth_session_epoch.dart`; `UserRepository.clearAllData({stillCurrent})` asks before each box; `HiveUserSession.deleteAllFilesForCurrentUser({stillCurrent})` asks inside `_sessionLock`; the counter is attached once in `SupabaseService._doInitialize`. B's `migrationBox['disable_signout_teardown_hardening']` turns B and this gate off together (OI-566 removes it). Client only.
- **Not in this merge:** the truthful outcome of a timed-out sign-out, the recovery, the callers' copy and the step-9 closure ledger (piece C2, `oi208-signout-outcome`, its own plan). OI-208 and OI-526 stay OPEN (device checks bunched at the programme end).
- **Founder decisions:** the programme of 2026-12-01 ("go with your recommendations": merge each step once the required checks and reviews pass, short report after); 2026-12-02: device checks bunched at the end; "continue with discipline".
- **Blast radius:** platform (`hive_user_session.dart`, `user_repository.dart`; `auth_session_epoch.dart` and `lib/features/auth/**` are account). Pipeline: plan review x2+, the 4.12.8 gate loop (whole-project analyze, pre-commit gates, CI via `land_pr --ci-only`), B-pass, merge via `land_pr`.
- **Execution mode (decided at batch start):** inline, one worktree (`oi208-signout-ceiling`), fresh Sonnet reviewers.
- **Plan rounds:** round 1 (v1, two seats): NOT converged, 6 P1 (wrong premises about gotrue's `signOut`, the recovery unguarded, the AuthNotifier wiring untested, an unrepointed signature set); the unit was split (CLAUDE.md 4.12.1) into C1 and C2. Round 2 (v2, one seat): one P1 (a counter hole: the same user signing in again moves no generation), four P2, six P3; the by-id file delete was dropped. Round 3 (v3, one seat, a 72-row state-space walk): one P1 (a late `clearAllData` clears B's already-open boxes while B's open is mid-flight with the owner null), three P2. Round 4 (v4, one seat): CONVERGED, no P0/P1, three P2 and four P3, all local and folded.
- **Ground truth:** gotrue 2.27.1 read from the pub cache (`signOut` removes the session synchronously then emits `signedOut`; `onAuthStateChange` is an unbounded `ReplaySubject` delivered one microtask after the event; the set of calls that emit `signedIn`), every writer and reader cite of the plan re-read against the code at `3d5b4e0e`, the six `clearAllData` callers, the `_currentOwnerFullId` assignments, the source-grep pins around the edited files.
- **Build-time evidence:**
  - Tests: `auth_session_epoch_test`, `session_wipe_superseded_behavioral_test`, `clear_all_data_superseded_test`, `signout_late_teardown_gate_behavioral_test` (the real `AuthNotifier.signOut()` with real Hive and a stub `SupabaseClient`); three existing pins repointed (no loosening). The code was written before the tests, so there was no red-first run; the protection is the mutation proof.
  - Mutation proof: 44 first-pass runs (35 red, 8 survivors, 1 load error redone) plus 9 fold-round mutants, each applied once with the match count checked and the file restored and diffed against a backup; the survivors each got a test or a stated presence pin; one equivalent mutant stated in the diagnose.
  - Whole-project `flutter analyze --no-fatal-infos`: 0 warnings, 0 errors. Contract sweep green (438 files). 630 targeted tests across the neighbouring files pass; CI on PR #399 green on `68272177`.
  - B-pass (two fresh seats, no P0/P1): `docs/reviews/oi208-signout-ceiling-bpass.md`, 15 findings, all folded or answered.
