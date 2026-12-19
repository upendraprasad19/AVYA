---
reviewed_at: 2026-12-02T08:40:00+05:30
staged_against: 98971492 (three-dot diff origin/main...HEAD, CI green on that head)
blast_radius: account
reviewer: claude-sonnet-via-skill (two fresh seats, context-blind, read-only)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 11
verdict: accepted
verdict_note: all eight findings have a terminal state below; the founder was not asked to triage (standing permission 2026-12-01, programme step 2)
---

# Code Review (B-pass) - OI-545 + OI-542, PR #389

Seat A: the production router and client-start path (`_authRedirect` reorder, `SupabaseService.initStarted`, `SplashScreen.destinationFor` and `next`, writers and readers of the two switches). Seat B: the splash late-init path, the evidence (what the tests can and cannot see) and the registry cites. Neither seat ran the gates or the full suite; seat B ran no test.

Recorded decisions quoted in both briefs (sticky `initStarted`, no exempt list, cold `/reset` is OI-562, the 12 s ceiling stays, switch removal OI-561, device checks bunched at the end). No finding reverses one.

## Finding 1 - P2 - guard_without_its_mirror (seat B)
- **file:line:** `lib/features/auth/screens/splash_screen.dart` late tail (`evaluateEntitlementAtBoot`, sync, rank, advance) with `lib/core/router/app_router.dart:637-647` and `:805`.
- **claim:** before the fix the late tail died at its first `ref.read`, so it never opened the Hive session of a user parked on `/sign-in`; after it, the tail opens the session, `shouldGateOnSessionOpen` turns false, and a later address-bar navigation on an EMPTY local store reads `onboarding_completed` false and goes to `/onboarding` instead of `/restoring`.
- **verification (author, read from the code):** `grep -n "shouldGateOnSessionOpen\|ownerOpen" lib/core/router/app_router.dart`; `ensureOpenedForCurrentSession` in `hive_user_session.dart:154`; the router has no `refreshListenable` on auth (`app_router.dart:876`) and `AuthNotifier` does not follow a late start, so nothing re-routes the parked user.
- **reach:** a start past 12 s AND a saved sign-in AND no local onboarding flag AND a manual navigation to a gated address. Real, narrow.
- **status:** spawned: OI-563 (both fixes written down; a design change in a tier-L area, needs its own plan review x2; the plan's recorded decision "the late tail runs" is not reversed here).

## Finding 2 - P2 - writer_reader_drift (doc claim) (seat B)
- **file:line:** `docs/diagnoses/2026-12-02-splash-late-init-reads-through-dead-ref-e2f6b9.md` `cross_account_guard`; `docs/plans/oi545-web-start.md` section 3.2.4; code `lib/core/services/sync_service.dart:1305-1362`.
- **claim:** "the pushes carry `ownerChangedSince` guards" is false for `pushSnapshotNow` (the only owner check is on the response mirror, `:1357`). A swap between its compile and its send posts A's snapshot under B's token; the window exists for every caller.
- **verification:** `sed -n 1305,1362p lib/core/services/sync_service.dart | grep -c ownerChangedSince` prints 0 (re-run by the author).
- **status:** accepted. Both docs corrected in this batch. The pre-existing window is OI-564 (catastrophic-tier file, own plan; a check after the compile would not close it because the swap can land inside `callFunction`'s token refresh).

## Finding 3 - P3 - unawaited_no_error_sink (seat B)
- **file:line:** `splash_screen.dart` `_initAndNavigate` `catchError` (debugPrint only; release prints nothing).
- **claim:** a throw in the late tail skips every later step and reaches nobody.
- **status:** accepted, fixed: the sink also calls `ErrorTelemetry.recordNonFatal(err, stack, reason: 'splash_deferred_init')`. Pin: `test/auth/splash_late_init_container_test.dart` (last test). Mutant B2 (telemetry removed) red.

## Finding 4 - P3 - guard_without_its_mirror, tests (seat B)
- **file:line:** `test/contracts/pro_phase_expiry_surface_test.dart`, `test/contracts/splash_post_auth_session_gate_test.dart`.
- **claim:** the two `contains()` pins on the advance ternary are defeatable by a comment or a dead arm; the switch-engaged advance arm is unreachable in case B (it dies at the first `_read`).
- **status:** accepted, fixed: both pins now match the whole ternary with its polarity on comment-stripped source, anchored against a leading `!`. Mutants B3 (dead arm, text left in a comment) and B3b (polarity swapped) red; B3b SURVIVED the first, unanchored version of the regex and went red after anchoring. The unreachable arm stays a pin-only claim (stated).

## Finding 5 - P3 - function_exception_swallow, test seam (seat B)
- **file:line:** `lib/shared/services/pro_phase_advance.dart` `withPhaseAdvanceLock` `finally` with `debugResetAdvanceLockForTests`.
- **claim:** the seam completes the lock's completer; the advance still in flight completes it again in its `finally` (a `StateError` that replaces the advance's result).
- **status:** accepted, fixed: `if (!done.isCompleted) done.complete();` (production-identical). Test `advance_pro_phase_in_container_behavioral_test.dart` "resetting the lock while an advance is in flight ...". Mutant B5 red.

## Finding 6 - P3 - guard_without_its_mirror, exemption width (seat B)
- **file:line:** `test/contracts/auth_invalidation_contract_test.dart` splash exemption.
- **claim:** the whole splash file is exempt, so a future provider declared there would pass the scan unseen.
- **status:** accepted, fixed: a new test holds the exemption to its reason (the file may mention `Provider<` only in `_read`). Mutant B4 (a provider declared in the splash) red.

## Finding 7 - P3 - writer_reader_drift, registry ranges (seat B)
- **file:line:** `docs/sot_registry.yaml` `_authRedirect` reader (616-784) and the splash `_runDeferredInit (cold-launch trigger)` reader (189-196).
- **claim:** the first sat in the GoRoute table above the method (the method is 725-839); the second described a `runRolloverNow` call that dc52a4 moved out of the splash.
- **status:** accepted, fixed: ranges re-pointed (725-839; 227-236 with the note rewritten to say the call moved). The parity gate passes both.

## Finding 8 - P3 - guard_without_its_mirror (seat A)
- **file:line:** `test/router/cold_start_redirect_test.dart:96-106`.
- **claim:** `at(needle) < call` is vacuous when the needle is missing (`indexOf` is -1), so a retyped exemption line stays green.
- **status:** accepted, fixed: each needle is asserted to exist before the order check. Mutant B1 (double space in the `isOnSplash` line) red.

## Delta seat on the fold commit `f148aa59` (third fresh seat, `git diff 98971492 f148aa59`)
No P0, P1 or P2; the folds created no product defect and left none of the eight open. Three P3 residues, all accepted and fixed in the next commit:

## Finding 9 - P3 - guard_without_its_mirror (delta seat)
- **file:line:** `test/contracts/auth_invalidation_contract_test.dart` new exemption-width test.
- **claim:** it counted only `Provider<`, while the scan it guards triggers on five more shapes (`Provider((`, `Provider.family<`, `NotifierProvider<`, `extends Notifier<` / `AsyncNotifier<` / `StateNotifier<`): a provider with an inferred generic or a Notifier subclass in the splash slipped past both.
- **status:** accepted, fixed: the test counts the SAME trigger set as the scan and requires exactly `{'Provider<': 1}`. Mutants D1 (`Provider((ref) => 1` declared) and D2 (an `extends Notifier<` trigger) red.

## Finding 10 - P3 - writer_reader_drift, registry honesty (delta seat)
- **file:line:** `docs/sot_registry.yaml` `day_rollover_provider_invalidation` splash entry; `lib/core/services/CLAUDE.md` row of the same concept.
- **claim:** the entry (re-pointed by the first fold to the comment that records the move) and the nested row still named the splash as the cold-launch trigger; the call lives in `RestoringScreen._ensureOwnershipBeforeHome` (`restoring_screen.dart:537`).
- **status:** accepted, fixed: the entry now cites `restoring_screen.dart` `_ensureOwnershipBeforeHome` (354-578, parity method inside the range) and the CLAUDE.md row says so.

## Finding 11 - P3 - writer_reader_drift, stale cites (delta seat)
- **file:line:** `docs/plans/oi545-web-start.md` (four line cites into the splash), `docs/sot_registry.yaml` prose cites `pro_phase_advance.dart:168` and "~895-902".
- **claim:** none was correct any more (they predate the fold; no gate checks them).
- **status:** accepted, fixed: the plan cites became method names; the registry prose cites name the method and the right lines (~943-948).

Seat A's and B's residues from the first pass are closed above. Delta seat also checked clean: the telemetry sink (type-safe, no unhandled async error can escape `unawaited`), the `finally` guard (production-identical, no waiter can hang), the polarity regex (tolerates `dart format`, red on swapped polarity and arms, `//` stripper safe on this file), the new lock test (no dirty global state), and OI-563 and OI-564 against the code (both fix options workable as written).

## Checked and clean
Seat A: the `_authRedirect` reorder is behaviour-neutral for `/splash`, `/reset`, `/confirm`, `/dev`, the native `/admin` bounce (conditions are mutually exclusive on `matchedLocation`); no redirect loop (the splash sets `initStarted` synchronously before it can navigate; a failed or hung start keeps it); `initialize()` with the test seam null is the old `_doInitialize()`; one `Supabase.initialize(` call site; `destinationFor` echoes no part of `next` (only `/admin`, exact); the two switches have one reader each and opt-out polarity; no other cold-path reader of `isAuthenticated` was left reading the old way. Seat B: no `ref` use after an await outside `_read` and the switch-engaged advance arm; one root `ProviderScope` (`main.dart`, `main_dev.dart`, `main_prod.dart`), no `UncontrolledProviderScope`; `ensureOpenedForCurrentSession` returns null for a signed-out tail; `_advanceBootstrapped` is one body, the lock is taken synchronously; the other registry cites start on their named symbols.

## Founder triage notes
Not asked: the programme's standing permission covers a merge once the reviews pass. The two things worth the founder's eye are OI-563 (a design choice between two fixes) and OI-564 (a catastrophic-tier window that predates this PR).

## Tuning entry
- **2026-12-02** - blast-radius account - 11 findings over three seats (1 P2 spawned as OI-563, 1 P2 doc claim fixed + OI-564, 9 P3 fixed); 0 false_alarm; tuning: lens 6 gains a sub-check - a pin written as an unanchored regex is itself a guard with a mirror (`!x ? a : b` matched `x ? a : b`; mutate the polarity, not only the text), and a source pin that compares `indexOf` results must assert the needle exists first.
