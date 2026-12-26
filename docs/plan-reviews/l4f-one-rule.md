---
branch: l4f-one-rule
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 11
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4f-one-rule-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4f-i, rule 25, the surfaces table and its checker (OI-538)

- **Scope of this merge:** rule 25 in root `CLAUDE.md` §4.4 and `process-invariants-detail.md` (headings 24 -> 25,
  `naming_conventions.md` count and glossary, a §7 row); `docs/architecture/coach-one-rule.md` (every coach tool and
  function directory against the app rule it states); `test/contracts/coach_one_rule_registry_test.dart` (T1-T7 and
  its mutants); board OI-591..616 (evidence, Surfaces lines; OI-596 and OI-612 verified_clean and archived); ledgers
  `coach-parity-l4f.closure.yaml`, `coach-parity-l4f-bpass.closure.yaml`; L3B-CADENCE closed as OI-613; the 4e3f1c
  Live section. No Edge Function, schema or `lib/` change; no deploy.
- **Plan:** `docs/plans/2026-12-01-coach-parity-l4.md`, "4f-i normative spec, v4.1" (v4.1-v4.4 edits in place) and its
  "Build-time own: decisions" paragraph.

## Rounds (context-blind Sonnet seats; every claim checked against the code before folding)
- **Rounds 1-6 (seats A..L):** each found material points (the T4 regex, a subprocess, a `decision:` status, a
  normative E, full Dart lexers, constants); the mechanisms that drew repeated findings were removed and constants
  split out to 4f-ii (OI-609). v4.
- **Rounds 7-9 (seats M..R):** v4.1-v4.4 edits (own: path rules, T3c production use, T6 fixtures, test: Fixture rule);
  OI-610/611 retitled after seat P showed the reviewer-claimed mechanism was wrong.
- **Round 10 (seats S, T):** S converged; T found one P1 (the red-mutant list contradicted the presence rules), folded.
- **Round 11 (seat U):** converged, no P0/P1; one P3 (the `..` mutant) folded.
- **Build:** three inventory readers read every function directory and tool; OI-614 and OI-615 minted after the
  coordinator read both sides. Measured (rule 21): Dart declaration deleted -> compile red; TS export deleted ->
  deno TS2724; checker guards neutered -> red.
- **B-pass (seats A, B, C on c883e6bd0):** no P0/P1; 22 findings folded or verified clean
  (`docs/reviews/l4f-one-rule-bpass.md`); OI-616 minted, OI-596 archived verified_clean after a live read.
