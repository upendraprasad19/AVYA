---
reviewed_at: 2026-12-03T04:10:00+05:30
staged_against: 25683076 (three-dot diff origin/main...HEAD) plus the uncommitted fold round
blast_radius: platform
reviewer: claude-sonnet-via-skill (two fresh seats, context-blind, read-only: seat 1 classifier, runner and races, seat 2 callers, pins, registry, ledger and docs)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 13
verdict: accepted
verdict_note: no P0/P1; every finding folded into one fix round or answered in the diagnose doc; the founder was not asked to triage (standing permission 2026-12-01, programme step 9)
---

# Code Review (B-pass) - OI-208 piece C2, PR #403

Seat 1 found no P0 or P1 and seven findings; seat 2 found no P0 or P1 and six. Both re-derived the timelines and the cites against the code and the gotrue 2.27.1 sources. CI on PR #403 was green on `25683076` (full suite, sweeps ran) before the seats were dispatched. Dispositions below; the fold round re-ran the touched tests, one new mutant and the gate loop.

## Seat 1

### Finding 1 - P2 (suspected) - unused import
- **file:line:** `test/contracts/signout_outcome_behavioral_test.dart:33`
- **claim:** `guarded_box.dart` imported and not used by name.
- **status:** false alarm. `flutter analyze` on the file reports no issues (the library is used through the types the Hive helpers return); nothing changed.

### Finding 2 - P3 - guard_without_its_mirror
- **file:line:** `lib/features/auth/providers/auth_provider.dart` end of `_performSignOut` (`state = idle`)
- **claim:** the one write in `_performSignOut` not behind the run token; the recovery moved it up to 3 s after the ceiling, so a first run still recovering could stamp idle over a state a second run or a concurrent flow left.
- **status:** fixed. `if (identical(_activeRun, token) && outcome != notSignedOut)`. Test (f) sets a state while run 1 recovers and requires it to survive; mutant M58 (the token term removed) red 1.

### Finding 3 - P3 - equivalent mutant
- **claim:** the token compare in `onCeiling` can never be false.
- **status:** agreed; it is the stated equivalent mutant A03 of the diagnose (a belt; the `finally` and `whenComplete` compares carry the protection and are killed by test (f)).

### Finding 4 - P3 - writer_reader_drift
- **claim:** a second reader of `signOutInProgress` (`supabase_service.dart:128`, the web cross-tab reload) is missing from the plan, diagnose and registry.
- **status:** fixed in the diagnose reader list and the `sign_out_outcome` registry readers; no behaviour change (the flag's lifetime is unchanged).

### Finding 5 - P3 - fail direction
- **claim:** the `_safe` defaults are permissive (a throwing uid read reads "signed out", a throwing supersession read reads "not superseded").
- **status:** answered. Same fail-open choice as C1; the production reads cannot realistically throw; the runner test pins it. Recorded in the diagnose.

### Finding 6 - P3 - test doubles
- **claim:** the spy hides the real late unbind and the real recovery release running together; the VM has no current user so two 2 s push legs never run.
- **status:** answered. The real recovery method is reached through the OneSignal channel by its own test, the release is idempotent, and the device checks at the programme end cover the real timing. Recorded in the diagnose.

### Finding 7 - P3 - telemetry nits
- **claim:** a `TimeoutException` thrown by the teardown is labelled `reason=ceiling`; the recovery `catch (_)` drops the type; `onIncomplete` passes `StackTrace.current` (inherited).
- **status:** answered, no change: the label names the same user-visible state, the type is not needed by any reader, the stack argument is inherited code.

## Seat 2

### Finding 8 - P2 - process
- **claim:** `docs/plan-reviews/oi208-signout-outcome.md` is cited by the ledger, the diagnose and the plan and did not exist.
- **status:** fixed in the same landing: the record is written after this review (rounds, ground truth, `bpass: accepted`).

### Finding 9 - P3 - stale cites
- **claim:** the diagnose front matter cited `signOut` at 1092 and `skippedSteps` at 224.
- **status:** fixed (1122, 238). The registry cites were re-shifted by hand-checked text after this round's own +5 lines (1084-1205, 1219-1283, 1613-1618, `:1671`, `:1695`, `:1311`).

### Finding 10 - P3 - docs
- **claim:** the `sign_out_copy.dart` line in `docs/reference/directory-structure.md` sat above a continuation comment of the previous file.
- **status:** fixed (moved below it).

### Finding 11 - P3 - sweep blind spots
- **claim:** the call-site sweep cannot see a tear-off, and nothing stops a second unconditional `/sign-in` navigation.
- **status:** fixed. A tear-off scan (receiver `)` or `notifier`; the first version also matched the text `AuthNotifier.signOut:` in a `debugPrint` string and was narrowed, with a negative case) and a one-navigation pin for settings and the profile caller (confirm-email has a second, unrelated navigation and is proven behaviourally).

### Finding 12 - P3 - weaker source pin
- **claim:** the repointed gate-capture pin no longer says "before the first await in `_performSignOut`".
- **status:** answered. The diagnose mutant "gate captured after an await" goes red in the behavioral test; the source pin is a presence pin only.

### Finding 13 - P3 - pre-existing
- **claim:** two registry entries cite `397-517` as `_ensureLocalUser / signOut hooks` though the text there is `resend()` and the sign-up tail.
- **status:** not caused by this diff (the diff only shifted them mechanically); left as the OI-board's registry-quality item, not changed here to keep the diff to this piece.

## Lenses
- writer_reader_drift: ran; findings 4, 9, 13. About 20 registry cites hand-checked against the text.
- function_exception_swallow: ran; findings 5, 7. A throwing teardown maps to the ceiling path; a throwing release is caught; the late teardown error has a sink through `.timeout`.
- blast_radius_mismatch: ran, clean. New files fall under the `lib/features/auth/**` account glob; `lib/core/copy` is `feature`.
- secrets_in_tree: ran, clean. Telemetry events carry no uid; test keys are fake.
- unawaited_no_error_sink: ran, clean.
- guard_without_its_mirror: ran; findings 2, 3, 11.
- analyze scope for tests: ran; finding 1 (false alarm); `flutter analyze` on both new tests clean, whole-project analyze re-run in the fold round.

## Founder triage notes
Not asked (standing permission, programme step 9).

## Tuning entry
- **2026-12-03** - blast-radius platform - 13 findings; 1 false_alarm (unused import); tuning: none. Instance for the guard_without_its_mirror lens: a per-run token added to two statics left the third write of the same function (the state reset) unguarded, and the recovery made that write later; list every write of the function when a token guard is introduced. A tear-off sweep keyed on a receiver shape must not match the same words inside a string.
