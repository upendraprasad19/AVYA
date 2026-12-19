---
reviewed_at: 2026-12-04T04:23:32+05:30
staged_against: 1449683f2 (branch head at review) plus the fold commit that cites this file
blast_radius: platform
reviewer: three context-blind Sonnet seats (self-initiated, CLAUDE.md 4.3): seat A the port and its proof, seat B the handler and the reads, seat C the records (registry, docs, diagnose, plan-review record)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, guard_without_its_mirror]
findings_count: 17
verdict: accepted
verdict_note: one P1 (seat C, C-F1, also seat A's A-F1): the new registry concept was inserted inside the previous one; fixed. No code P0/P1. Every finding folded or answered in the fold commit; the fold's new guards and tests were mutated (9 mutants, all red)
---

# B-pass: OI-538 Landing 4e-ii-b (the coach states adherence by the app's rule), branch l4e2b-adherence, PR 425

The seats read the code; seat A also ran the port, parity, handler and veto tests (all green). Their reports are model
output and were treated as data: the author re-checked each finding against the code before folding. Fold detail and
mutants: diagnose `docs/diagnoses/2026-12-04-coach-adherence-one-rule-4e2b7d.md`, section "B-pass fold". Ledger:
`docs/audit/coach-parity-l4e2b-bpass.closure.yaml`.

## Seat A (the port and its proof), 5 findings: 2 P2, 3 P3

1. **A-F1 (P2): the registry concept split.** Same as C-F1 below.
2. **A-F2 (P2, guard_without_its_mirror): a cloud `dropped` status had no test**, and the overlay kept its own copy of
   the excluded statuses. **Folded:** the overlay reads `EXCLUDED_STATUSES` (one set); the fixture's overlay case adds
   a day dropped since the plan push; mutant red.
3. **A-F3 (P3): stale line ranges.** **Folded:** every cite of the changed files recomputed from the final files.
4. **A-F4 (P3, fallback-masks-the-mutant):** the "week row already completed early" case also had an early cloud
   stamp, and the rest-type case never reached the overlay. **Folded:** that case's cloud stamp is null (the exception
   alone keeps it due; mutant red in the fixture too); a pure test runs a rest / off-type row through the overlay.
5. **A-F5 (P3):** OI-399 is this defect, with no `closes-oi:`; the math pin matched double quotes only. **Folded:**
   OI-399 moved to closed_issues.md and closed by the fold commit; the pin matches any quote (mutant red).

## Seat B (the handler and the reads), 5 findings: 2 P2, 3 P3

1. **B-F1 (P2): the earliest-log order was not pinned** (one seeded row). **Folded:** two logs, the earliest wins;
   mutant `ascending: false` red.
2. **B-F2 (P2): the throw path's `await adherenceP` had no test.** **Folded:** a hung schedule read plus a failing
   main read: the handler still waits for the adherence deadline before it rethrows; mutant red. The comment now says
   no read STARTS after the handler returns.
3. **B-F3 (P3): the option's default path was not pinned.** **Folded:** the default test asserts `completedAts` is
   absent; a new test pins the option's select and answer; mutant red.
4. **B-F4 (P3): up to 365 dates in one `.in()` list.** **Folded:** at most 100 dates per request (`VETO_DATES_PER_REQUEST`,
   requests in parallel, any failure = unavailable); the 365-day test asserts two requests of at most 100; mutant red.
5. **B-F5 (P3): the 300 ms retry.** **Folded:** a comment (the chat turn's budget; a failure is quiet).

## Seat C (the records), 7 findings: 1 P1, 2 P2, 4 P3

1. **C-F1 (P1, writer_reader_drift): the new concept `server_adherence_rule` was inserted after the previous
   concept's `regression_test:` line**, so `server_schedule_completion`'s hive / cloud / sync / class_constraints block
   became the new concept's. **Folded:** that block is back under `server_schedule_completion`; the new concept has its
   own (week rows through the RPCs, `scheduled_workouts` for the overlay only, `workout_logs`, `user_profile`; its two
   constraints).
2. **C-F2 / C-F3 (P2): stale cites** of `schedule_vetoes.ts` (47-158 -> 52-185, `cloudRowsOf` named) and
   `getPromotionStatus.ts` (144-148 -> 133-137, 121-296 -> 110-285). **Folded.**
3. **C-F4 (P3):** `docs/architecture/ai.md` gains the adherence sentence beside volume and weight change.
4. **C-F5 (P3):** the `server_schedule_completion` row's "nothing on the server reads `scheduled_workouts` for
   completion" now says "for the rank completion rate" and names the overlay.
5. **C-F6 (P3):** ADR-0023 gains a dated note that `workout_statuses.ts` is deleted.
6. **C-F7 (P3):** the parallel source pin promised by plan 64-F2 was not written. **Folded:** the pin (adherenceP
   started before the main `Promise.all`, not one of its entries, awaited on both paths); two mutants red.

## Founder triage notes
Standing authorisation (founder, 2026-12-02: pushes, merges and deploys approved); accepted by the author on the
evidence above.

## Tuning entry
- **2026-12-04** - blast-radius platform - 17 findings; 0 false_alarm; tuning:
  - A registry concept added "after" a neighbour must go after the neighbour's LAST field, not after its
    `regression_test:` line: YAML keys that follow belong to whichever concept heads them, and no gate checks it (C-F1).
    Ask the records seat to diff each touched concept's field list against the base, not only its line cites.
  - A fixture case for an exception must fail when only the exception is removed: a case whose other inputs reach the
    same answer is green for the wrong reason (A-F4). Ask the port seat to name, per guard, the case that ONLY it
    decides.
