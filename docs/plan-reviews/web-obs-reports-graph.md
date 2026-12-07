---
branch: web-obs-reports-graph
scope: OI-645 part A2, the Reports weight card mounts Home's shared weight card; the projection sentence becomes its footer (founder web observations 3 and 5 to 10 of 2026-12-07)
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/web-obs-reports-graph-bpass.md
---

# Plan-review record: unit A2 of the web observations of 2026-12-07 (OI-645)

Plan: [`docs/plans/web-obs-reports-weight-graph.md`](../plans/web-obs-reports-weight-graph.md) (v2 plus the binding amendments of section 8).
Account tier because of one comment line in `lib/core/copy/progress_photo_copy.dart` (`docs/blast_radius.yaml`); everything else is feature
tier. Two context-blind rounds (one Sonnet seat each, read-only command list), each verifying the plan's claims against the code by file and
line. Client only: no migration, no Edge Function. A feature change, so no diagnose doc is owed; the defects it removes on Reports (overlapping
labels, a different set of rows) are the ones of diagnose `12df59` (PR A1).

## Ground truth verified (reviewers and session, against code)

- Reports' old chart read its rows through `NutritionRepository.getWeightEntries` (no other caller) and counted its range back from today;
  Home reads `weightHistoryProvider` and counts from the latest weigh-in (`weightTrendWindow`).
- `WeightProjectionLine` takes `profile` and `entries` (`{'date', 'weight_kg'}` rows, oldest first) and nothing else; the pin on the call's
  exact arguments lives in `test/contracts/maintain_weight_callout_behavioral_test.dart`.
- The source pins that move (`progress_photos_not_exported_test.dart`, `weight_trend_graph_test.dart`, `home_weight_trend_card_test.dart`) and
  the documents that named the old chart (two nested rule files, the registry, naming conventions, the photo timeline plan).

## Round 1 (plan v1): converged, no P1

Two text-level P2. The joined-in older weigh-in would have set the sentence's rate over a gap of months on a short chip: asked of the founder,
answered as W9 (only weigh-ins inside the range). That is a small design change, so round 2 ran on v2. The pins and rows the plan had missed
were added. P3: four mutants that would have survived each got a test.

## Round 2 (plan v2): converged

No P1, no design-changing P2. Its corrections are plan section 8 and were applied in the build: no second cutoff rule (the graph's joined-in
point and the sentence's range are one decision, `weightTrendWindowParts`); the footer is called with one or more days; the consequences of
reusing Home's window are stated; the zone claim is a source pin, presence only.

## Build

18 mutants, all red (one first failed by a compile error only and was rerun in a form that compiles: red by 1 test). Whole-project analyze
clean; targeted tests green.

One change from the plan (plan section 9): the date key is `istDateStr(p.day)` on the UTC-midnight day, not a hand-written key, because the
date-key gate refuses a hand-rolled `YYYY-MM-DD`; the result is the same string on every device.

## Verdict: converged

## Code review (B-pass)

One fresh seat on the CI-green head `1f1b44b82`: no P0, P1 or P2; three P3 (two fixed, one accepted as stated in the plan).
Review: `docs/reviews/web-obs-reports-graph-bpass.md`.
