---
reviewed_at: 2026-12-02T01:29:16+05:30
branch: oi559-error-resend
review_type: b-pass
staged_against: b340b958
blast_radius: platform
reviewer: claude-sonnet-via-agent (two fresh context-blind seats on b340b958, the CI-green head of PR #387; one delta seat on the fold commit 1a670c6f)
lens_set: [writer_reader_drift, function_exception_swallow, unawaited_no_error_sink, guard_without_its_mirror, test_passes_for_wrong_reason, secrets_in_tree]
findings_count: 15
verdict: accepted
verdict_note: two seats, no P0/P1, one P2 (the guards that keep enqueue and drain from throwing, and both report reasons, had no test) and several P3s, folded in 1a670c6f; the delta seat found no P0/P1, one P2 (a wipe test that a slow disk could fail) and two P3s, folded in 3a77b4c3
---

# B-pass review - OI-559: re-sent error reports keep their time and type

Scope: PR #387 at `b340b958` (CI green: full suite, plan-generator sweeps ran). Plan
`docs/plans/oi559-error-resend.md`; record `docs/plan-reviews/oi559-error-resend.md`; closure
`docs/audit/oi559-error-resend-bpass.closure.yaml`; diagnose `8c53f1`.

Seats (fresh, context-blind Sonnet; each brief carried the discipline preamble, the recorded decisions and an
exhaustive command list; none could write a file or run a script):
- **Seat A (the queue's control flow and state):** traced every path of the pass, the read-modify-write, the single
  flight, the ids, the ordering and the never-throws guarantees. No P0/P1; three P3 and one test gap.
- **Seat B (the integration: writers and readers, the kill-switch path, `_reportSyncFailure`, the subscription removal,
  Hive, the helper, the tests, the docs):** compared the old bodies byte for byte, measured the 1800-character window
  of the retry-controller pin, verified three re-cited registry ranges. No P0/P1; one P2 and five P3.
- **Delta seat (the fold `1a670c6f`):** the tolerant read, the toString fallback, the time limit on the token refresh
  and the seven new tests. No P0/P1; one P2 and two P3.

## Findings

| # | Seat | Sev | Finding | Outcome |
|---|---|---|---|---|
| A1 | A | P3 | with 4 or more refused reports older than good ones, the good ones wait about one launch per 3 refused (each refused one moves to the front, so progress is certain) | NOT A DEFECT: the recorded "nothing is dropped" decision; added to plan section 5 and the diagnose |
| A2 | A | P3 | a failure report arriving while sign-out clears `syncBox` can come back after a restart (Hive's clear() and a put racing) | NOT WORSE THAN BEFORE: the old code had the same race; recorded in plan section 5 and the diagnose |
| A3 | A | P3 | `enqueue` drops the report if `error.toString()` throws | FIXED: falls back to the runtime type; test `an error whose text cannot be built is still queued`; mutant red |
| A4 | A | P3 | the check for another account's entry BEFORE the token refresh could be deleted with no test noticing (cost only: one extra refresh per skipped entry) | FIXED: `prepared == 1` asserted in the other-account test; mutant `no owner check before refresh` red |
| B1 | B | P2 | nothing tested "enqueue and drain never throw" (a box that throws) or the two report reasons `telemetry_resend_pass` / `telemetry_resend_entry`; deleting either catch or changing a reason left every test green | FIXED: a rig whose box throws; `enqueue` and `drain` complete, the pass reports; an unpreparable entry reports; a non-list stored value; 4 mutants red |
| B2 | B | P3 | `docs/architecture/services-detail.md` still named the deleted `_logRefreshFailure` as a redacting sink | FIXED: the row names the re-send queue |
| B3 | B | P3 | the diagnose said 9d12af's fix was this queue (it is about the server rate limit; the queue came with 32b1201d) and that a refused report "stays until the cap" (it moves to the front every pass) | FIXED: both reworded, also in the closed board entry |
| B4 | B | P3 | the plan-review record was not in the diff; the programme plan file rode along | RECORD ADDED in the records commit; the programme file is committed with step 1 on purpose (founder-approved programme) |
| B5a | B | P3 | `_sendQueuedReport` refreshes the token again after the pass's own re-check; the invoke sends whatever session is current | NOT CHANGED: the window is one microtask after a refresh that just ran; `check_authed_invoke_fresh_token` requires the refresh next to the invoke |
| B5b | B | P3 | `prepare()` had no time limit, so a hung refresh would hold the single flight for the life of the process (unreachable today: the real refresh is bounded at 20 s) | FIXED: `prepare().timeout(sendLimit)`; test `a token refresh that never answers ends at the time limit`; mutant red |
| B5c | B | P3 | a pass joined by a second caller after the first account signed out leaves the new account's reports to the next launch | ACCEPTED EFFECT: delay only, nothing lost; recorded in plan section 5 |
| B6 | B | P3 | low-value surviving mutants: the empty-owner check, the retry-count bounds, `read && live == null` | FIXED: tests for 1000 / 1001 / -1, an empty owner, an unreadable session; 4 mutants red |
| D1 | delta | P2 | the new 80 ms limit on `prepare` also covers Hive's real file write inside `data wiped during the token refresh`; a slow disk could time the pass out first (flaky red, or a pass through the wrong guard) | FIXED in 3a77b4c3: the rig takes a `sendLimit`; both wipe tests use 10 s; mutants `wipe not re-checked after refresh` and `no prepare limit` still red |
| D2 | delta | P3 | the "0 is kept" half of the retry-count test is an equivalent mutant (the fallback is also 0) | FIXED in 3a77b4c3: the test name says what it pins |
| D3 | delta | P3 | a timed-out `prepare` ends the pass with no breadcrumb | NOT CHANGED: a `debugPrint`-only catch is banned in `lib/core/services` (H-42, `no_silent_debugprint_in_services_test`), and a report beside it adds noise for a bound that never fires in production |

Checked and clean (all seats): no path removes an entry on a failure; no stale snapshot is written back (Hive's
`put` updates the keystore synchronously, so read-then-put without an await is atomic); no spin (a fixed id list, refusals
capped at 3); `drain` and `enqueue` never throw; the re-send posts directly so it cannot queue a second copy; a real
insert decodes to a Map with `ok` true; `FunctionException.status` is 0 for a transport failure; the old enqueue and drain
bodies behind the switch are byte-identical to `origin/main`; the origin capture is before every await and cannot throw;
`RestoreFailureCollector.note` is still first; the subscription refresh failure is still reported once by
`recordNonFatal` (the removed post had no `error_code`, so the server refused it with 400 every time); the registry
ranges checked against the files.

## Mutants after the folds

12 on the new guards (diagnose `8c53f1`), each reddening a named test: `enqueue` rethrows, the pass rethrows, the two
reason strings, a non-list not tolerated, a throwing `toString` dropping the report, no limit on `prepare`, a negative
retry count kept, 1000 refused, an empty owner counted, an unreadable session read as signed out, no owner check before
the refresh. 59 in all for the batch.

## Tuning entry
- **2026-12-02** - blast-radius platform - 15 findings; 0 false_alarm; tuning: the author's 47 mutants all hit the queue's
  rules, none the guarantee "this never throws" or the telemetry reasons: a guard whose only job is to swallow an
  exception is invisible to a rig with a healthy box. For a never-throws helper, add a rig whose dependency throws
  (box, clock, session) and assert the helper completes AND the report it makes. Separately, a time limit added to a
  seam also bounds real I/O that a test performs inside that seam (a Hive `clear()`): give such a test its own long
  limit instead of the rig's short one.
