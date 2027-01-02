---
branch: l4e2a2iia-device-weight
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e2a2iia-device-weight-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-ii-a2-ii-a, the device states weight change by the one rule (OI-538)

- **Scope of this merge:** the shared Dart pieces of the weight-change rule (`roundChange`, `fromKey`,
  `weightChangeLine`, `deviceWeighIns` in `lib/core/utils/weight_change.dart`) with the TS `fromKey` and an in-tree
  fixture generator; `PatternDetector._weightTrendAlert` (coach notice and user message) on the rule over a 28-day
  lookback with a rounded threshold; `TrainingHistoryAnalyzer.bodyweightTrendSignal` on the one weigh-in list and IST
  day windows; the comparison screen's weight delta through `weightDeltaView`; the alert stops calling
  `getWeightHistory`; registry and doc rows. No EF deploy (the TS change is additive; nothing on the server reads
  `fromKey`). Also the owed `## Live` section of diagnose `4e2a6c` (a2-i).
- **Plan:** `docs/plans/2026-12-01-coach-parity-l4.md`, "4e-ii-a2-ii split, and 4e-ii-a2-ii-a normative spec, v3" with
  its v3.1 fold. a2-ii-b (the snapshot `weight_trend`, the manual line, the ai-proxy deploy, deleting
  `getWeightHistory`) is the next landing, from v2 section A.

## Rounds (context-blind Sonnet seats; every claim checked against the code)
- **Round 1 (seats 50, 51) on a2-ii v1:** not converged: 50-F1 P0 (`weight_trend.since` never built in the
  server-text fixture, test (a) red), 50-F2/F3/F4 P1 (trim order, manual location, no-change shape), 51-F1 P1 (a stale
  anchor silences a real two-week trend; the DEDUP test red), 51-F2 P1 (= 50-F1). Folded into v2 (fold map in the plan).
- **Round 2 (seats 52, 53) on v2:** seat 52 converged (P2: `inferFrom` reword, fixture generator, manual insert
  point); seat 53 not converged: 53-F1 P1 (the comparison test had no seam), and 53-F5 recommended the split. Split
  per CLAUDE.md 4.12.1; a2-ii-a v3 folds 53-F1..F7 and 52-F2; 52-F1/F3/F4 carry to a2-ii-b.
- **Round 3 (seats 54, 55) on a2-ii-a v3:** both converged, no P0/P1. P2/P3 folded as v3.1 (the dedup test seeds a
  prior-window row, the clock pinned only inside the new tests, the `weight_logs` reader row repointed, threshold edge
  tests, a generator-equals-fixture test, the visible comparison changes stated in full, a scoped source pin, a direct
  `weightChangeLine` test, the same-day order stated).

## Ground truth
Each seat read the cited files at the base (main 0a2aba3a6's predecessor tree, identical for these files) and worked
the edge cases by hand through `weightChangeOver`; seat 55 checked `check_reader_manifest_complete.dart` and
`check_sot_registry_parity.dart` against the registry edits.
