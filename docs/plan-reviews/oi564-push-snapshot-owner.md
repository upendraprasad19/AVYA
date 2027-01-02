---
branch: oi564-push-snapshot-owner
plan: docs/plans/oi564-push-snapshot-owner.md
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/oi564-push-snapshot-owner-bpass.md
---

# Plan Review - OI-564: pin the pushing user's token to the snapshot push and the notification-preferences RPC

- **Scope of this merge:** `SyncService._ownerBearerFor(userId)` (refresh, then one synchronous step: the live auth session must be `userId`'s, its token must have 60 s of life, else skip / report) and its two sinks: `pushSnapshotNow` (`headers:` on `callFunction('daily-snapshot')` and the raw-invoke twin) and `_syncUserPreferences` (`setHeader` on `merge_notification_preferences`). Kill switch `configBox['disable_owner_token_pin']` (removal OI-576). Client only: no migration, no Edge Function, no deploy.
- **Not in this merge:** the sibling sinks of the same class, filed as OI-571 (guarded RPC sinks), OI-572 (coach calls), OI-573 (subscription / billing / referral / body assessment), OI-574 (day swap, weekly report, delete account); the server owner binding OI-575 (needs a deploy go).
- **Founder decisions (2026-12-03):** "Yes, simpler design" (design Y over the converged design X, after the founder asked for one more review and an explanation); "Yes, add it" to "Add the notification-preferences fix to this batch?" (the one unguarded sibling joins; the rest stay on the board).
- **Blast radius:** platform (`docs/blast_radius.yaml`: `lib/core/services/sync_service.dart`, `lib/core/services/sync/**`). Pipeline: plan review x2 on the shipped design, the gate loop (whole-project analyze at pre-push, pre-commit gates), CI on PR #409, B-pass (two seats), merge with the founder's go. Hermes is catastrophic-only.
- **Execution mode (decided at batch start):** inline, one worktree (`oi564-push-snapshot-owner`), fresh Sonnet reviewers.
- **Plan rounds:** design X: rounds 1-3 changes required (a check after compile cannot close the window; the SDK picks the token after further awaits; a pinned header is the fix), round 4 converged; a fifth review (X vs Y) found X heavier than the bug needs and the founder chose Y. The count restarts on Y: round 1 (v6): no P0, two P1 (the stamp guard rested on a false premise, `syncBox` is one shared box; the sibling audit missed the `.rpc(` sinks, audited: 16 calls in 7 files, one unguarded) plus P2s; round 2 (v7): P1s on the test levers (gotrue reads `expiresAt` from the JWT `exp`; the margin is 30 s, not 10 s) and on the split recorded as `blocked_on_user` without the founder's words (asked; answered "Yes, add it"); folded into v8/v9. CONVERGED for build on v9.
- **Ground truth:** functions_client 2.7.1, supabase 2.16.0, gotrue 2.27.1 and postgrest 2.9.1 read from the pub cache (caller header wins: `{..._headers, ...?headers}`, `putIfAbsent`, `setHeader` copy; `_getAccessToken` rethrows a failed refresh; `Session._expiresAt` decodes the JWT); every writer/reader cite re-read against the synced tree (`132bdcc8c`); the RPC SQL bodies (migrations 115, 123, 148, 156, 157, 177, 181, 190).
- **Build-time evidence:**
  - Tests: `test/sync/owner_token_pin_behavioral_test.dart`, 17 tests over real HTTP against a loopback server that records the received `Authorization`, the real auth session as the swap lever. The code was written before the tests; the protection is the mutation proof.
  - Mutation proof: 8 + 5 author mutants (one perl edit each, marker count 1, file restored and `cmp` byte-identical, no load errors), all killed; the B-pass seat's two survivors (check against `_liveUserId`, a 30 s margin) are now killed by T10 and T11a.
  - Whole-project `flutter analyze --no-fatal-infos` at pre-push: 0 errors, 0 warnings. Pre-commit gate loop green on every commit. CI on PR #409.
  - B-pass (two fresh seats, no P0/P1): `docs/reviews/oi564-push-snapshot-owner-bpass.md`, 11 findings, all fixed or answered in `05e435b7` (the 60 s minimum token life, T10, T11a/b, P5, registry re-points, ledger states, tier).
- **Ledger:** `docs/audit/oi564-push-snapshot-owner.closure.yaml`, 22/22 terminal.
