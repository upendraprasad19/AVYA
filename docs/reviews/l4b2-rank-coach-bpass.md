---
reviewed_at: 2026-12-02T19:05:00+05:30
staged_against: 43f4ab81 (three-dot diff origin/main...43f4ab81, PR #397); fix round 54ff3110
blast_radius: platform
reviewer: claude-sonnet-via-skill (two fresh seats on the branch head; context-blind, read-only, mutations restored)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 10
verdict: accepted
verdict_note: no P0 or P1 in either seat; every behaviour finding fixed with a test and a red mutant, the rest stated in the diagnose; the founder was not asked to triage (standing authorisation for this programme)
---

# Code Review (B-pass) - OI-538 Landing 4b-ii-a, PR #397

**Seat A** reviewed the rank rule and the view (`rank_rules.dart`, `rank_service.dart`, the three fixtures).
**Seat B** reviewed the snapshot (`ai_snapshot_builder.dart`), the docs and every changed cite.

Neither seat found a case where the coach is told a number or an eligibility the app would not give, nor a change to a
promotion decision. Seat A recomputed every fixture row by hand (15 ETA, 19 unmet-gate, 11 ladder rows), all correct.

## Seat A (the rule and the view)

### A1 - P2 - guard_without_its_mirror
- **file:line:** `lib/core/services/rank_service.dart` `_qualifies`
- **claim:** nothing pinned that the PROMOTION walk stops before the lazy completion read once an earlier gate failed
  (the firstOnly test ran through `testUnmetGates`); `_qualifies` with `firstOnly: false` stayed green.
- **status:** accepted, fixed in `54ff3110`: a test through `testQualifiedRankCode` (MCPO's gap open, a counting,
  throwing completion read: `CPO`, 0 calls); the mutant is red.

### A2 - P2 - writer_reader_drift
- **file:line:** `rank_service.dart` `rankEvaluationInputs` -> `totalWorkoutsDone`
- **claim:** the promotion's count read became tolerant (a double truncated, other types 0) where the old cast threw;
  the diagnose did not say so.
- **status:** accepted, stated in the diagnose (the spec's A12-F2 choice; no real rung sets the gate, the writer stores
  an int, so no decision changes).

### A3 - P3 - wording
- **claim:** the `_unmetGates` doc and the unmet-gates fixture comment gave an order that differs from the code when
  only the synthetic gate's weeks fail.
- **status:** accepted, fixed in `54ff3110` (weeks at the first of its two checks that fails).

### A4 - P3 - unawaited_no_error_sink
- **claim:** a persistently failing completion scan records one non-fatal per coach message.
- **status:** accepted as stated (sink-handled; volume only).

## Seat B (the snapshot, the docs, the cites)

### B1 - P2 - asserted_fixture_value
- **claim:** no test asserted SD1's `requirements` / `remaining` (weeks 1); the weeks clause at `> 1` survived.
- **status:** accepted, fixed in `54ff3110`; the mutant is red.

### B2 - P2 - asserted_fixture_value
- **claim:** `next_rank.display` was not asserted; `display` as the code survived.
- **status:** accepted, fixed in `54ff3110` (SD1 and PO); the mutant is red.

### B3 - P2 - blast_radius_mismatch / missing_input
- **claim:** the 7,471 kept-set figure was the lightest rank state; with the rank keys at their largest the heavy week
  is over Landing 3a's 7,500 bar.
- **status:** accepted, measured (7,555, current rank PO) and fixed in `54ff3110`: Landing 3a's own size rule runs at
  build time (`capKeptSessionExercises`); worst case after it 7,498; three mutants of the rule red.

### B4 - P2 - writer_reader_drift (pre-existing)
- **claim:** `snapshot_contract.yaml`'s three data-window `writer_line`s pointed at a comment (already on `main`).
- **status:** accepted, fixed in `54ff3110`.

### B5 - P3 - wording
- **claim:** `ai_service.dart`'s never-drop comment did not name `eta_next_promotion`.
- **status:** accepted, fixed in `54ff3110`.

### B6 - P3 - stated deviation
- **claim:** the folded `inputs_not_ready` key leaves `next_rank` alone without the caveat; no fact lost.
- **status:** accepted as stated; the 4b-ii-b manual reads `eta_next_promotion.inputs_not_ready` first.

## Founder triage notes
Standing authorisation for the OI-538 board (2026-12-02): the author triaged; every finding is closed or stated.

## Tuning entry
- **2026-12-02** - blast-radius platform - 10 findings; 0 false_alarm; tuning: none to the skill text. Both seats ran mutants in one worktree at the same time, and one combined run of seat B went red from seat A's mutant (seat B re-ran it alone and discounted it). When two seats mutate, give each its own worktree or disjoint test sets. The size finding (B3) came from measuring the largest state instead of the fixture's, the asserted_fixture_value lens working as written.
