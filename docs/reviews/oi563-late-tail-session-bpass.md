---
reviewed_at: 2026-12-03T14:30:00+05:30
staged_against: 832ae5d3acd4dc061d1f9eb6f4f5913d46d99d18
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 15
verdict: accepted
verdict_note: all 15 triaged; 11 fixed in this PR, 4 accepted as documented (a recorded decision, a pin-brittleness nit, a residual case, an untestable indirection)
---

# Code Review - OI-563 late-tail session guard, PR 406

Three fresh context-blind Sonnet seats on the committed three-dot diff, read-only except seat C, which mutated two files
under a copy/sha256 restore protocol (hashes verified identical after its run and `git status` empty):

- **Seat A** (head 87b1d8bb9): production code, lenses 1-5 and 7 plus ordering/race, the user-state walk, the skipped-steps cost and
  other session openers. CI on that head was green before dispatch.
- **Seat B** (head 87b1d8bb9): tests, harness, docs, lenses 6 and 8 by reading (no mutation), every doc number recomputed.
- **Seat C** (head 832ae5d3a, after the fixes of A and B): the mutation seat, 53 mutant runs (hoists of all nine steps, indirection,
  decider placement, `_routedToGate` re-spellings, the settle margin, other re-entries); none a compile or load error.

Recorded decisions quoted to every seat and not reversed: routing the parked user to /restoring was rejected; a skip keyed on
`mounted` alone was rejected; OI-564 and the 12 s ceiling are out of scope; client-only.

## Finding 1 - P1 - guard_without_its_mirror (seat B; confirmed by seat C)
- **file:line:** test/auth/splash_late_tail_session_guard_test.dart (A, C-reset, C3 negative assertions)
- **claim:** `_ownerOpen() isFalse` ran at the instant the skip line printed, before the real Hive I/O of a silent opener (the resync
  migrator, rank evaluation) could set the owner (hive_user_session.dart:321), so a step hoisted above the `if` stayed green.
- **verification:** hoist `unawaited(RankService.instance.evaluateAndPromote());` above `if (mayOpenSession) {` and run the committed test (green).
- **status:** fixed. Each case waits for real I/O, then asserts a deterministic witness; a source pin requires every step inside the block
  and none outside. Re-run by name: the hoists redden A, C-reset, C3 and the pin.

## Finding 2 - P1 - guard_without_its_mirror (seat C)
- **file:line:** lib/features/auth/screens/splash_screen.dart:298 (decider placement); no case held the seed with a non-gate destination.
- **claim:** the decider moved above the seed stayed GREEN: a recovery user already signed in, the seed held past 12 s, was decided as
  "mounted, not routed" and the whole block ran after the splash had left for /reset.
- **verification:** move the six-line `final mayOpenSession = ...` statement above `await _read(seedServiceProvider).seedIfNeeded();` and run the guard test.
- **status:** fixed. Case A-seed (red under this mutant and under R3b, finding 4).

## Finding 3 - P2 - guard_without_its_mirror (seat C)
- **file:line:** splash_screen.dart (`_routedToGate = ...`); no case combined `next` with a signed-out /sign-in destination.
- **claim:** `|| widget.next != null` on the recorded flag stayed green: a signed-out cold load of /splash?next=%2Fadmin parks on /sign-in but counted as the gate.
- **status:** fixed. Case A-next (the A flow from /splash?next=%2Fadmin), red under this mutant only.

## Finding 4 - P2 - guard_without_its_mirror (seat C)
- **file:line:** splash_screen.dart (`_routedToGate = ...`), test/auth/splash_late_tail_decider_test.dart (the `_routedToGate` pin).
- **claim:** `_routedToGate = SupabaseService.instance.isAuthenticated;` plus an unused `final dummy = destination.startsWith('/restoring');`
  stayed GREEN (the text pin passes the dummy; C-reset signs in after navigation so `isAuthenticated` was false at the read).
- **status:** fixed. A-seed signs in BEFORE navigation (the real recovery shape) and goes red.

## Finding 5 - P2 - guard_without_its_mirror (seat C)
- **file:line:** the `settleRealIo` loop in the guard test.
- **claim:** the wall-time wait had a 2.5x margin on this machine (all three negative cases red down to 12 of 30 loops; A went silent at 11).
- **status:** fixed. The harness counts calls of `ensureOpenedForCurrentSession` through its uid resolver (read synchronously on entry,
  hive_user_session.dart:217); zero means no opener even started, at any wait length. With the wait cut to ONE loop the rank hoist,
  the migrator hoist and an alias without parentheses each redden A, A-next, A-seed, C-reset, C3.

## Finding 6 - P2 - writer_reader_drift (seat A; repeated by seat B)
- **file:line:** docs/sot_registry.yaml (9049, 9151, 15785-15802, 20523, note at 1187), lib/shared/services/pro_phase_advance.dart:390.
- **claim:** the diff added 10 lines to supabase_service.dart and re-flowed splash_screen.dart; ten line cites were stale and the parity gate checks bounds only.
- **status:** fixed (each target compared by text, all exactly +10; the splash cites recomputed after the later +7). Seat B added: the diagnose
  writers (440 -> now 446, 312 -> 319, hive_user_session 199 -> 213), prose cites (sync_service 2269/2520 -> 2276/2527), the e2f6b9 cites
  (157 and 185 were exact on main and moved +46; 1067 -> 1068), and the plan-review record's blast_radius.yaml:437 -> 438. Cites in older
  point-in-time docs that were already stale on main were left.

## Finding 7 - P2 - asserted_fixture_value (seat B)
- **file:line:** docs/diagnoses/2026-12-03-splash-late-tail-opens-session-b9d3f7.md (the mutation table).
- **claim:** the red sets of M1, M3, M5, M8, M9, M11, M12, M13 did not match the cases (a leftover "C" case name from an earlier naming).
- **status:** fixed. The table was regenerated from an 18-mutant run by test name on the final tree; the seat C holes are added.

## Finding 8 - P2 - guard_without_its_mirror (seat B)
- **file:line:** diagnose cost table; decider test source-shape pins.
- **claim:** the cost table called the resync migrator a "no-op without an owner" (it is one of the two silent openers); no pin proved every
  step sits inside the block; `SyncQueue.drain` and `pruneOld` are invisible to the harness.
- **status:** fixed (wording corrected; brace-matching pin of nine steps inside, none outside; a stay-outside pin of four non-session steps,
  added after seat C's X4).

## Finding 9 - P2 - docs (seat B)
- **file:line:** docs/plan-reviews/oi563-late-tail-session.md:39-40.
- **claim:** the record still said "nothing built"; no `bpass` line.
- **status:** fixed in the same commit as this review.

## Finding 10 - P2 - guard_without_its_mirror (seat A)
- **file:line:** splash_screen.dart `routedToGate == null && !mounted` leg; `_navigateNext` `if (!mounted) return;`.
- **claim:** "never routed and gone" also covers a signed-in user unmounted by another navigation before the splash routed (a warm /confirm link,
  a web Back in the 3-12 s window); the boot-only steps are skipped for that cold start.
- **status:** accepted, documented. The user is not stranded: owner null and authenticated, the router sends them to /restoring on the next
  gated navigation (`shouldGateOnSessionOpen`, app_router.dart:817), which opens the session. Narrowing needs the location the splash was
  unmounted for, which it does not have. The new `splash_late_tail_skipped` event makes the frequency readable.

## Finding 11 - nit - observability (seat A)
- **file:line:** splash_screen.dart:304-306.
- **claim:** the skip was recorded only by `debugPrint`, invisible in release.
- **status:** fixed. One LOW `ErrorTelemetry.logEvent('splash_late_tail_skipped', message: 'routedToGate=<..> mounted=<..>')`, fire-and-forget,
  touching no session; a naming row; asserted in A, A-next, A-seed, C-reset, C3 and absent in B, C, C-admin, D.

## Finding 12 - nit - writer_reader_drift (seat B)
- **file:line:** docs/sot_registry.yaml concept `splash_late_init_container_reads`.
- **claim:** no `_navigateNext` writer for the new `_routedToGate` field (CLAUDE.md 4.5).
- **status:** fixed (writer entry added). The repointed password-reset pin now strips comments before matching.

## Finding 13 - P2 - guard_without_its_mirror (seat C)
- **file:line:** the "every session-opening step INSIDE" pin.
- **claim:** the pin reads literal call text over one method span: an alias without parentheses and a helper defined past `_autoGenerateNextPhaseForPro`
  stay green by pin. The behavioural owner check and the counter catch them (finding 5).
- **status:** accepted: no stronger text pin is practical (a grep is defeatable by indirection); behaviour is the detector.

## Finding 14 - nit - guard_without_its_mirror (seat C; seat B)
- **claim:** the pins reject two behaviour-neutral refactors (a step moved into a helper called from inside the block; an equivalent spelling of the
  startsWith test); C-reset had no `log.lines` assertion; the health sync moved inside the block reddened nothing.
- **status:** brittleness accepted (a deliberate change must edit the pin on purpose); C-reset assertion and the health-sync pin fixed.

## Finding 15 - nit - guard_without_its_mirror (seat B)
- **claim:** a non-bool stored value for the kill switch (`false`, `'true'`) is untested.
- **status:** accepted: the getter reads `!= true`, so only an exact `true` engages the switch, which is the stated opt-out polarity.

## Founder triage notes
Triaged by the main author; the merge into main needs the founder's go (CLAUDE.md 4.3).

## Tuning entry
- **2026-12-03** - blast-radius account - 15 findings; 0 false_alarm; tuning: lens 6 gains a negative-assertion and decision-placement sub-check (settle after the effect could finish and keep a wall-time-free witness; place a once-only decision after the last await that can outlive the guarded condition; mutate a derived flag with a value equal in the tested cases), and a read-only seat is followed by a fresh mutation seat on the fixed tree (it found three mutants the read-only seat could not run).
