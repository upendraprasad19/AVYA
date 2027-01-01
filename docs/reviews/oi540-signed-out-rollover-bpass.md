---
reviewed_at: 2026-12-02T18:31:12+05:30
staged_against: b7470fa2 (three-dot diff origin/main...HEAD) plus the uncommitted fold round
blast_radius: account
reviewer: claude-sonnet-via-skill (two fresh seats, context-blind, read-only)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 10
verdict: accepted
verdict_note: no P0/P1; every finding folded into one fix round or answered in the diagnose doc; the founder was not asked to triage (standing permission 2026-12-01, programme step 9)
---

# Code Review (B-pass) - OI-540 piece A, PR #396

Seat 1: the mechanism (the two owner guards, the callers walked, the Crashlytics predicate and its call sites). Seat 2: tests, mutation claims (reproduced on a scratch copy), docs and cites, gates, process.

## Seat 1 (mechanism), no P0/P1
- **S1-1 (P2, guard_without_its_mirror):** `DayRolloverObserver.init` stores today's date on every start with no owner check, so a signed-in cold launch whose `runRolloverNow` is skipped (a sign-out or swap lands between `openForUser` and the call) keeps `last_known_date == today` and the gated path does not retry that day. **Answered, no code change:** a narrow window; the new session's own sign-in runs `runRolloverNow`, Layer B rebuilds the providers when the owner changes, and the old code ran a broken rollover in the same state; a second guard in `_storeCurrentDate` was weighed and not taken. Now stated in the diagnose doc's impact analysis (item 6).
- **S1-2 (P3):** the unbind doc comment claimed the guards mirror the bind sites for RevenueCat, which has no bind in `_ensureLocalUser`, and a line ran past 80 columns. **Folded:** re-wrapped, RevenueCat dropped from the claim (the old text carried the same inaccuracy).
- **S1-3 (P3, informational):** the T8 window can be satisfied by a neighbouring guard; the count and importer assertions back it up. See seat 2's P3-4, folded there.
- Answered, clean: no path found where a legitimate rollover or heal is skipped for good (every caller of `runRolloverNow`, `_checkAndRollover`, `reckonAndNotifyAfterRestore`; `_openForUserLocked` sets the hash and the full id with no await between, a failed open throws before the call); a signed-out resume costs one `configBox.get` and one print, no loop; no consumer waits on the restore tick (all are listeners); the Crashlytics swap is identical on a release phone build and debug, only web release changes; `.catchError` on a `Future<void>` type-checks; no unused import.

## Seat 2 (tests, docs, gates), no P0/P1
- **P2-1:** the naming row sat under the `escapeLike` section (section 9), not the section 8 glossary. **Folded:** moved to the end of the section 8 table.
- **P3-1 / P3-2:** stale registry single-number and range cites, mostly pre-existing on `main` and moved blindly by the shifting script: the `water_intake` reader cite (now 357, it names `_doRolloverWithRef`), `signOutInProgress` 1045, `signInTimeout` 246, `boundSignIn` 281, `signInWithEmail` 288, `_performEmailSignIn` 324, the OAuth watch 620, `cancelOAuthWatch` 557, `signInWithGoogle` 643, and app.dart's clears `:89-94`. **Folded:** each re-measured by hand against the code; the parity gate passes.
- **P3-3:** the plan text was stale (the first-draft cites, "the record carries `bpass: accepted`", "the registry entry gets the new behavioural test path"). **Folded:** the plan now matches the code and the registry (one `behavioral_test_path` per concept; the new tests are named in the descriptions); the record gains `bpass` with this file.
- **P3-4:** T8 checks token proximity, not control flow: `final a = crashlyticsAvailable;` next to an unguarded use would satisfy it. **Folded:** the per-use check now requires `if (crashlyticsAvailable)`; the new mutant "token near the use but not its guard" reddens 1 and would have been green under the old check.
- **P3-5 (accepted):** T7c is regex-brittle for a reordered argument list; false red only, and a hard-coded `isWeb: false` is reliably red.
- **P3-6:** T0's 5 s polling deadline could expire on a very slow runner. **Folded:** 15 s.
- Answered, clean: the three test files and ten neighbouring source-grep files pass (175 tests); the seat reproduced 14 mutants on a scratch copy, 11 of them matching the diagnose counts exactly (`isWeb: false` 0 red until T7c pinned the getter body); the sweep's hand count is five uses, distances 56, 150, 432, 46, 54, one guard token in each window; the diagnose's related bugs and recurrence claims are true; blast tier is `account` for each touched file; no secrets.

## Checked and clean (both seats)
Guard first and before any await in both methods; a skip stores nothing; `init` storing the date while signed out is harmless (`runRolloverNow` never reads it); nothing left unrepointed among the source-grep pins; `dart analyze` on the touched files shows only four pre-existing infos.

## Founder triage notes
Not asked: the programme's standing permission covers a merge once the reviews pass.

## Tuning entry
- **2026-12-02** - blast-radius account - 10 findings; 0 false_alarm; 0 P0/P1; tuning: a derived sweep that checks token proximity must require the token as the guard's own condition (the nearby-alias mutant), and a script that shifts cites by file offset must be checked for cites that were already wrong on the base (the shifter moves them along with the right ones).
