---
branch: l4e2a2iib-snapshot-weight
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e2a2iib-snapshot-weight-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-ii-a2-ii-b, the coach snapshot states weight change by the one rule (OI-538)

- **Scope of this merge:** the snapshot's `weight_trend` built by the weight_change_rule
  (`AiSnapshotBuilder._weightTrendBlock`: `{change, change_kg, since, entries}` over 90 IST days, the anchor from all
  weigh-ins, change first so a trim keeps it); the manual's scoped `whatTheAppSends` line and `inferFrom` reword in
  `_shared/captain_manual.ts` with the ON golden recaptured; `NutritionRepository.getWeightHistory` deleted and the
  pin widened to every Dart file under `lib/`; registry recompute and rows, docs. Live: ai-proxy and weekly-report
  redeployed after the merge (both bundle the manual), weekly-report boot-checked.
- **Plan:** `docs/plans/2026-12-01-coach-parity-l4.md`, "4e-ii-a2-ii-b normative spec, v3" with its v3.1 and v3.2 folds
  (v3 carries the a2-ii v2 section A, whose rounds 1-2 are in `docs/plan-reviews/l4e2a2iia-device-weight.md`).

## Rounds (context-blind Sonnet seats; every claim checked against the code)
- **Rounds 1-2 (seats 50-53) on a2-ii v1 / v2:** the a2-ii findings that concern the snapshot half (50-F1 P0
  `weight_trend.since` never built in the server-text fixture; 50-F2/F3/F4 P1 trim order, manual location, no-change
  shape; 52-F1/F3/F4) were folded into v2 section A and carried into the a2-ii-b v3 spec.
- **Round 4 (seats 56, 57) on a2-ii-b v3:** no design flaw. 57-F1 / 57-F2 P1 mechanical (the registry recompute after
  the deletion; the helper extraction keeping the trim pin's window margin), 56-F1..F3 P2 (strict trim assertions, a
  boundary and an IST test, KEEP-key padding), the rest P3. Folded as v3.1.
- **Round 5 (seat 58) on the v3.1 fold:** converged, no P0/P1. 58-F1 P2 (pad only with keep keys; pre-assert the size
  and the largest non-keep key), 58-F2 P2 (the IST clock with `DateTime.utc`, a pre-assert that the IST day differs),
  58-F3 / 58-F4 P3. Folded as v3.2.

## Round count
`review_rounds: 4` = the rounds that reviewed this spec's content: rounds 1 and 2 (shared with a2-ii-a, on a2-ii v1 /
v2, whose section A is this landing) and this landing's own rounds 4 and 5. Round 3 reviewed only a2-ii-a. The v3.2
fold (round 5's two P2 test-design points) had no further round: it changes tests only, and the B-pass seats read it.

## Ground truth
Seats read the cited files at main 8a12bbcf4 (seat 58 also the working tree's builder and manual edits): the trim loop
(`trimSnapshotToBudget`, the 60-char floor, map halving to the first keys), `trimKeepKeys`, `_derivedEnrichKeys`,
`_branchMessages`, the server-text word list (`weight_change_text` is a declared tool field), the OFF legacy strings,
the golden comparison, weekly-report's `captainManual` import, the clock helpers in `ist_date.dart` and CI's
TZ=Asia/Kolkata.
