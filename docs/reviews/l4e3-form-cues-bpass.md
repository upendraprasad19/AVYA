---
reviewed_at: 2026-12-04T05:51:00+05:30
staged_against: 6eeb93a62 (branch head at review) plus the fold commit that cites this file
blast_radius: platform
reviewer: three context-blind Sonnet seats (self-initiated, CLAUDE.md 4.3): seat A the port and the lookup against the app, seat B the handler, the tier and the model-facing text, seat C the records (registry, docs, diagnose, plan-review record)
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, guard_without_its_mirror]
findings_count: 5
verdict: accepted
verdict_note: no P0/P1 from any seat. One P2 (seat A, A-F1): a fixture case named the number rule but put its value in the warm-up, which the rule never reads; folded with five breathing shapes, and the fold's own mutants found one more gap (a warm-up-only row), closed. Every finding folded in the fold commit; 7 fold mutants, all red
---

# B-pass: OI-538 Landing 4e-iii (the coach gives the app's form cues; exercise history free), branch l4e3-form-cues, PR 426

The seats read the code; seat A also ran the port and handler tests (49 green). Their reports are model output and were
treated as data: the author re-checked each finding against the code before folding. Fold detail and mutants:
diagnose `docs/diagnoses/2026-12-04-coach-form-cues-one-rule-4e3f1c.md`, section "B-pass fold". Ledger:
`docs/audit/coach-parity-l4e3-bpass.closure.yaml`.

## Seat A (the port and the lookup), 3 findings: 1 P2, 2 P3

1. **A-F1 (P2, guard_without_its_mirror, pin-regex sub-check): the "trailing-dot number" case did not test the number
   rule.** The case put `1.` in `warmup_protocol`, which the rule never reads, so a loosened regex (`\.\d*`, `\d*`,
   `(\.\d+)*`, a `m` or `u` flag) stayed green on both sides. **Folded:** five breathing cases (`5.`, `.5`, `1.2.3`, a
   fullwidth digit built from `String.fromCharCode`, `5\n6`), each kept by the app's own code (Dart side green); the
   warm-up case is now `5`, kept (the rule is breathing's); 6 mutants red.
2. **A-F2 (P3, writer_reader_drift): the handler re-derived the app's `ExerciseCues.isEmpty`.** **Folded:**
   `isEmptyCues` in the port, used by the handler; every fixture case carries `empty`, which the Dart test checks
   against the app's `isEmpty` and the Deno test against the port. Its mutant (warm-up ignored) SURVIVED the first run:
   no case had a warm-up as its only content. Two cases added (warm-up alone, breathing alone); red.
3. **A-F3 (P3): empty and nested containers had no case.** **Folded:** one case with `[]`, `{}`, `[{a: [1, null]}]`,
   `{b: true}` as list items (Dart prints `[]`, `{}`, `[{a: [1, null]}]`, `{b: true}`; both sides green).

## Seat B (the handler, the tier, the model-facing text), 0 findings

Verified: every failed read throws and none becomes a "found" or "no saved cues" answer; the tool loop gives the model
`execution_failed` with no raw text; the tier gates are `allTools` and the loop's `tier === "pro"` only; the two parity
pairs' OFF texts are byte-identical to the base (4 of 4 occurrences in the OFF golden); each handler test fails when its
mechanism is removed.

## Seat C (the records), 2 findings: 2 P3

1. **C-F1 (P3, stale count, pre-existing):** `.claude/skills/e2e-sim-testing/SKILL.md` said "11 of the 20 coach tools"
   are PRO. **Folded:** "10 of the 21 coach tools by tier", citing `ALL_TOOLS`, with the 4e-iii change named.
2. **C-F2 (P3):** the plan-review record said `bpass: pending` and this file did not exist. **Folded:** this file, the
   record `bpass: accepted`.

## Founder triage notes
Not required (no P0/P1; standing authorisation for the autonomous run).

## Tuning entry
- **2026-12-04** - blast-radius platform - 5 findings; 0 false_alarm; tuning:
  - A fixture case whose NAME states a rule must put its value in the field the rule reads: "a trailing-dot number is
    kept" sat in the warm-up, which the number rule never sees (A-F1). Ask the port seat to map each rule-named case to
    the field the rule reads, and to list the regex's non-matching shapes with one case each.
  - A predicate over N fields needs, per field, a case where that field ALONE is non-empty; the fold's own mutant found
    the gap the seat's finding did not (A-F2).
