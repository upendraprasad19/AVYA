---
reviewed_at: 2026-12-04T02:25:47+05:30
staged_against: 4dc3ca4d5 (branch head at review) plus the fold commit that cites this file
blast_radius: platform
reviewer: three context-blind Sonnet seats (self-initiated, CLAUDE.md 4.3): seat A the builder and its tests, seat B the server texts and the wire, seat C the records (registry, docs, diagnose, plan-review record)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, guard_without_its_mirror]
findings_count: 10
verdict: accepted
verdict_note: all three seats returned no P0 and no P1 (1 P2, 9 P3); every finding was folded in the fold commit or answered (B-F1, B-F2 stated); the fold's new tests were mutated (3 mutants, all red)
---

# B-pass: OI-538 Landing 4e-ii-a2-ii-b (the coach snapshot states weight change by the one rule), branch l4e2a2iib-snapshot-weight, PR 423

The seats read the code; seat A also ran the snapshot and trim tests under four time zones (Asia/Kolkata, UTC,
America/Los_Angeles, Pacific/Kiritimati: all green). Their reports are model output and were treated as data: the
author re-checked each finding against the code before folding. Fold detail and mutants: diagnose
`docs/diagnoses/2026-12-04-snapshot-weight-one-rule-a2e9b7.md`, section "B-pass fold". Ledger:
`docs/audit/coach-parity-l4e2a2iib-bpass.closure.yaml`.

## Seat A (the builder and its tests), 3 findings: 3 P3

1. **A-F1 (P3, guard_without_its_mirror): the branch's query gate had no test.** Every test asked a historical weight
   question, so dropping either half of the gate stayed green. **Folded:** a test that a non-historical weight question
   and a historical non-weight question build no `weight_trend`; both gate mutants red.
2. **A-F2 (P3, guard_without_its_mirror): no NaN weight or timed date at the call site.** Replacing `deviceWeighIns` by a
   raw `weightEntriesOf` list would let a NaN through and `jsonEncode` would throw inside the branch's catch (the key
   would vanish). **Folded:** a test with a NaN row and a `...T09:00:00` row; the raw-list mutant red (2).
3. **A-F3 (P3): no clock just before IST midnight.** **Folded:** a 23:59 IST test (a weigh-in on the next IST day is
   not an entry).

## Seat B (the server texts and the wire), 2 findings: 2 P3

1. **B-F1 (P3, blast_radius_mismatch): weekly-report bundles the new line but has no snapshot or tool loop.**
   **Answered (stated in the diagnose):** the line is conditional ("when present"), the report states the change from
   its own `weight_block.ts` by the same rule, and the older `whatTheAppSends` lines are inert there the same way.
2. **B-F2 (P3, guard_without_its_mirror): with `DISABLE_COACH_PARITY_TEXT_RULES=true` the new map meets the OFF
   manual.** **Answered (stated):** the model may then work a change out of `entries`, the behaviour before this diff.

Seat B verified: the golden diff touches only the two keys; the OFF strings are untouched; nothing on the server reads
`weight_trend` as data; getProgressSummary is a free tool carrying `weight_change_text`; the deploy list (ai-proxy,
weekly-report) is complete (ai-media-proxy imports only `parity_text_legacy.ts`).

## Seat C (the records), 5 findings: 1 P2, 4 P3

1. **C-F1 (P2, writer_reader_drift): `docs/architecture/ai-coach-detail.md` cited `_getCoachNotices` at a stale line**
   (wrong at base and head). **Folded:** cited by method name.
2. **C-F2 (P3): a comment in `sync_service.dart` cited `trimSnapshotToBudget` at a stale line.** **Folded:** cited by
   method.
3. **C-F3 (P3): the plan-review record said `review_rounds: 3`.** **Folded:** 4 (rounds 1, 2, 4, 5 reviewed this
   spec), with a "Round count" section; `bpass` flipped to accepted with this file.
4. **C-F4 (P3): the weight_logs presence pin lacked `weightChangeLine(` (plan section D).** **Folded:** asserted.
5. **C-F5 (P3): the diagnose cited the manual at its declaration line.** **Folded:** the edited line (212; inferFrom
   198).

## Tuning entry
- **2026-12-04** - blast-radius platform - 10 findings; 0 false_alarm; tuning:
  - Ask the builder seat for the GATE of the branch under test, not only its body: every new test used one query that
    passed both halves of the gate, so the gate had no pin (A-F1).
  - Ask the records seat to sweep prose `file:NNN` cites of every changed file in code comments too (C-F2 lived in a
    Dart comment, outside the registry).
