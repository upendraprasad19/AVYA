---
reviewed_at: 2026-12-05T14:33:00+05:30
staged_against: custom-food-lock (PR 436, head 09934afca; CI green on that head) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (1: the writer, the adoption, the restore and push paths, every user_custom_foods read, the id kind at the four callers, the five repointed tests, mutation by reasoning; 2: the SQL draft against the live function, the read-only sheet, the docs and registry cites, new SQL mutants run in a throwaway container)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, unawaited_no_error_sink, function_exception_swallow, secrets_in_tree, source_grep_test_blindness, test_passes_for_wrong_reason]
findings_count: 13
verdict: accepted
verdict_note: no P0, no P1; three P2 (the single-call arm untested, the SQL rehearsal not proving scoping, a re-shared food approved on stale votes) and ten P3; every code and test finding is folded in the fold commit, the rest are stated limits ledgered in docs/audit/2026-12-05_custom_food_lock.closure.yaml and OI-619 / OI-621.
---

# Code Review (B-pass) - lock a community-approved custom food (programme step 4c, OI-588)

Two seats on the committed head `09934afca`, after CI was green on it. Neither seat edited the repo.

## Seat 1 (app logic)

No P0 or P1. Verified clean: the id each of the four restore callers passes is the FULL uuid (the same string `HiveUserSession.currentOwnerFullId` holds, so the in-lock owner checks do not silently skip in production while the tests pass); every `user_custom_foods` read selects `*`, so `approved` is always present; the refusal sits before the duplicate-name loop, the queued-delete cancel and every put; the adoption is the only new writer of an existing row and changes only `approved`; no other consumer depends on a device pushing `approved: true`; none of the five repointed tests loosens a protection.

- **P2-1 (guard_without_its_mirror, real):** the production single-call restore arm (`_attemptSingleCallRestore` passes `preFetched`) had no test; a mutant moving the collect-and-adopt into the read branch passed all 30 tests while the lock never reached a phone on its normal restore path. **Folded:** `test/contracts/custom_food_lock_restore_arms_test.dart` (presence-only, labelled: the call sits after the `rows` statement, in no branch on `preFetched`, directly after the map it hands over, before the loop; the single-call caller still passes `preFetched`); mutant X1 red.
- **P2-2:** the window between a cloud approval and the next restore lets the device edit and push over the approved row. **Ledgered `upstream_blocked`** (OI-619: only a server rule closes it).
- **P3-1:** a second device whose copy lags is re-pushed once with stale content after the upgrade. **Ledgered `verified_clean`** (live approved rows: 0, pre-launch).
- **P3-2:** a delete queued while the food was unapproved is not stopped by a later approval. **Ledgered `verified_clean`** (the user asked first).
- **P3-3 / P3-4:** the equal-value skip and the delete-switch gate inside the adoption had no test. **Folded:** a Hive `watch()` that must stay silent (X2 red), a test with the delete switch engaged (X3 red).
- **P3-5:** a failed adoption reports success to the restore (telemetry only, the next launch retries). Accepted.

## Seat 2 (SQL draft, sheet, docs)

No P0 or P1. Verified clean: the draft equals the live function outside the changed WHERE (diffed against `pg_get_functiondef`); `CREATE OR REPLACE` keeps owner, ACL and the trigger binding and the rehearsal asserts it; every added term is NULL-safe and matches `isPromotableFood`; the races trace to the stated window; no control on the locked sheet can still mutate state (every interactive element enumerated); the shifted registry cites land on their methods.

- **P2-1 (guard_without_its_mirror, real, 4 mutants run):** the rehearsal did not prove the approval UPDATEs are scoped to one item, nor that only approve rows are counted, nor that a reject vote cannot approve: mutants m4 and m4b (id unscoped), m6 (every vote counted) and m7 (`IF true`) all passed it. **Folded:** a valid bystander food and a second exercise stay unapproved, 9 rejects plus 1 approve do not approve, a reject on a re-shared food with 10 approve rows approves nothing, and the live ACL literal is asserted (39 checks); the four mutants are now red. m10 and m11 are equivalent and not claimed.
- **P2-2:** a re-shared food is approved on the votes cast for its OLD content, and the lock makes that permanent. A product decision (the sheet says "Votes already cast stay."). **Ledgered `blocked_on_user`, OI-621.**
- **P3-1:** the stale docstring of `_confirmAndDelete`. **Folded.**
- **P3-2:** the hint ("unknown") on a locked field was the disabled grey (contrast about 2:1) and the unit toggle was announced as a live button. **Folded:** `textDim` while locked (X4, X4b red; X4 survived until the text-field assertion was added), `Semantics(enabled: onChanged != null)` (X5 red).
- **P3-3:** the pin test used `contains`, so an appended GRANT passed it. **Folded:** it compares the whole normalised text.
- **P3-4:** the rehearsal compared the ACL only to its own fixture. **Folded:** it also asserts the live literal.
- **P3-5:** ordering (the lock merges before the guard migration; live approved rows 0, so nothing strands) and the two records the closure ledger cites must land before the merge seam. **Folded:** both records are in the fold commit.
- **P3-6:** no narrow-width test. **Folded:** the locked sheet is laid out at 320 px with no overflow.

## Founder-owned (not defects of this step)

The live apply of the guard migration (its own branch, catastrophic by content, a SQL-only B-pass seat on the draft before the go is asked, `hermes: accepted`); the veto point that DELETE is locked too; the device check; OI-619, OI-620, OI-621.

## Founder triage notes

None yet.

## Tuning entry
- **2026-12-05** - blast-radius platform - 13 findings; 0 false_alarm; tuning: none to the skill; four traps recorded in bug class 2.185's recurrence entry: a parked writer on the SAME id hides the no-lock mutant (adoption skips a queued id: park a writer on ANOTHER food), a rehearsal that never has a second candidate row cannot prove the UPDATE is scoped (add a bystander row for every UPDATE whose WHERE carries an id), a presence-only pin of a call site must also pin that no branch wraps it, and a text-field hint colour needs the assertion on BOTH field builders.
