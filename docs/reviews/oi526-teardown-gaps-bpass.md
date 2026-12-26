---
reviewed_at: 2026-12-02T15:20:00+05:30
staged_against: 9005eccb (three-dot diff origin/main...HEAD) plus the uncommitted fold round
blast_radius: platform
reviewer: claude-sonnet-via-skill (two fresh seats, context-blind, read-only; one delta seat on the fold round)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 17
verdict: accepted
verdict_note: no P0/P1; every finding folded into one fix round or answered in the diagnose doc; the founder was not asked to triage (standing permission 2026-12-01, programme step 9)
---

# Code Review (B-pass) - OI-526 piece B, PR #393

Seat 1: the mechanism (owner-first wipe, the flag readers, the same-owner repair, `_closeAllLocked`, the router terms). Seat 2: tests, mutation claims, docs, gates. Delta seat: the fold round.

## Seat 1 (mechanism), no P0/P1
- **S1-1 (P2, guard_without_its_mirror):** the repair cool-down compared `now.difference(failed) < 60 s`; a clock stepped back gives a negative age and would block a repair until the clock catches up. **Folded:** a negative age means the rest is over; T14b pins it (mutant "negative age blocks" 1 red).
- **S1-2 (P3):** `_sessionWipeRunning` was raised after the listenable turned null, so a synchronous listener could see null with the flag still false. **Folded:** the flag goes up first; T1c pins it (mutant 2 red).
- **S1-3 (P3):** `ownerOpenForGate` sat between `shouldGateOnSessionOpen`'s doc and its annotation. **Folded** (same item as seat 2 F1).
- **S1-4 (P3, evidence):** the raw-reader inventory (B0) was not in the diagnose doc. **Folded:** 29 sites, three on a build path, stated as unchanged in kind; the device check watches them.
- **S1-5 (P3, informational):** watch `client_errors` volume at the device check; noted in the diagnose doc.

## Seat 2 (tests, docs, gates)
- **F1 (P2):** doc mis-attachment in `app_router.dart`. Folded (moved above the FIX-1 doc).
- **F2 (P2):** nothing pinned the first-open corrupt-box recovery after the `openOne` to `_openRoot` hoist. **Folded:** T16 (parallel) and T16b (sequential); mutants 1 red each.
- **F3 (P2):** the diagnose and the board said a sign-out during a restore "ends `cancelled`, not `success`". **Folded:** now "unless its last check lands inside the wipe window"; the 28 Nov shape is NOT ruled out by this window.
- **F4 (P2):** OI-566 had `Blocked on: none` and a stray template paragraph. **Folded:** blocked on the device checks in the field; the removal list completed.
- **F5 (P3):** T15's name overclaimed. **Folded:** rewritten to assert the effect (switch on, then off, repair runs at once); mutant "repair runs with the switch set" 2 red.
- **F6 (P3):** T14 could not tell 60 s from 31 to 69 s. **Folded:** 59 s and 61 s steps (45 s: 1 red; 69 s: 2), and T14c (a swap clears the rest map, 1 red with both clears removed). The success-path `remove(root)` is an equivalent mutant (a repair only succeeds after the rest expired); stated in the diagnose doc, no test claims it.
- **F7 (P3):** T8b did not assert the hash. **Folded** (1 red).
- **F8 (P3):** T7 listed as red first. **Folded:** removed from the red-first lists in the diagnose and the record; its protection is the switch mutants.
- **F9 (P3):** stale pointer to a diagnose file that does not exist, and `migrated_key.dart` line 68 cite. **Folded** (`c4e7a9`, line 80).
- **F10 (P3):** the plan promised a closure ledger file and a B0 inventory that did not exist. **Folded:** the plan says the ledger does not exist yet (written when C lands); the inventory is in the diagnose doc.
- **F11 (P3):** `hive_session_reopen_repaired` asserted by no test. Accepted, no change: it is a field-volume signal, not a contract; T9 pins the repair itself.
- **F12 (P3, pre-existing):** two registry ranges start at a doc comment rather than the function; same shape on the base. Accepted, no change.

## Delta seat (fold round), no P0/P1
- **D1 (P3):** T14c pins only the removal of BOTH `_repairFailedAt.clear()` calls on a swap (the first-open and the close path are redundant). **Folded:** the name and comment say so.
- **D2 (P3):** T15's reason claimed more than it proves, because `debugResetHardeningCacheForTests` also clears the map. **Folded:** reason reworded; the `attempts == 0` half is the real pin.
- **D3 (P3, hardening):** the wipe flag was raised before the `try` that lowers it. **Folded:** the owner block and the flag now sit inside the `try`.
- Answered, clean: flag-first has no ordering hazard (all four readers want it early); the negative-age rule costs at most one extra attempt per box per clock step; `nowWall()` honours `setTestClock`; the doc move left nothing dangling.
- A CI failure of the first push (`ist_now_double_shift_behavioral_test` D: an `istNow` token in `hive_user_session.dart`) was fixed by using `nowWall()`; it was found by CI, not by a seat.

## Checked and clean (both seats)
Every probe test asserts the hook ran at every step; the hook sits outside the per-box try; `MigratedKey.write` has a guard-removal mutant that reddens; the `supabaseAuthUid != null` term is pinned (T1b); source-grep pins in the other test files survive the hoist; registry cites re-opened by hand all point at the right symbol; the diagnose validates.

## Founder triage notes
Not asked: the programme's standing permission covers a merge once the reviews pass.

## Tuning entry
- **2026-12-02** - blast-radius platform - 14 findings; 0 false_alarm; 0 P0/P1 (3 of them from the delta seat); tuning: a new constant-coincidence mutant class for rest windows (test the step on BOTH sides of the constant, 59 s and 61 s, and a stepped-back clock), and the lesson that a helper imported only for a clock (`istNow`) trips a repo-wide token gate that only CI's full suite sees.
