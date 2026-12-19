---
branch: as1b-weight-trend-forecast
date: 2026-12-19
plan: docs/plans/athlete-state-as1b.md
blast_radius: account
review_rounds: 3
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/ba392953d-review.md
---

# Plan-review record: AS1b, the weight trend and the goal forecast as pure rules (OI-703)

- **Round 1 (two seats):** needs-changes, 20 findings, 12 of them P1, in three unrelated places: the trend and forecast arithmetic, the goal-change stamp on the profile write path, and the six screens with their switch. Folded: the arithmetic findings into the plan, and by 4.12.1 the design's AS1b was split into four landings (AS1b, AS1b2, AS1b3, AS1b4); the stamp and screen findings went to the owning landings' board entries.
- **Round 2 (two seats, on v2):** needs-changes. Seat A: no P0, one P1 (the trend weight extrapolated past the data, and a step read as a rate) plus P2 items. Seat B: one P1 (the "later than your chosen pace" clause false for up to 18% of on-plan users) and nine P2 (ownership, tier, the Maintain line's weight, the T3/T4 scans, missing mutations). Folded into v3: clamp, recency rule, factor 2, ownership table, corrected tier.
- **Round 3 (two seats, on v3):** both converged, no P0 or P1. Seat A (arithmetic): four P2 (rounding expression, cap edge, horizon equality, zero-distance case). Seat B (coverage, called rules, tests, process): seven P2 (two equivalent mutants, a missing factor-band case, the T4 scan scope, T5's pair, ownership gaps, a loose rule-25 sentence, a missed reached-reader) and two notes. All folded into v3.1.
- **Confirmation of v3.1 (round-3 coverage seat):** each fold read in the plan body, not the log. Checked in the code: `weightGapTenths`, `validateTargetWeight`, `targetReached`, `canProjectGoalDate`, `projectGoalDate` (zero gap, absolute gap, one-week floor), `maintainAsOfSuffix`, the callers and writers of the weigh-in stores, the doors that store a goal and target, `bodyweightTrendSignal`, `recentWeighInKgs`, `weightEntriesOf`, the registry test's `_strip` and `_dartSources`, both "reached" literals, the blast-radius globs, the two code moves added in v3.1 (`dayKeyOf` to `day_key.dart`, `WeightCalloutCopy.dayMonthYear`), and the tests and registry entries pinning those files. The deleted zero-distance branch was re-derived: `onTrack`, 7 days, for a distance of 0 and for a negative one.
- **P2 left open (one-line edits at build time):** (1) `dayMonthYear` must not use `toStringAsFixed` or contain the text `features/` even in a comment, because `weight_callout_copy_test.dart` pins both; (2) `dayKeyOf` has four callers (two in the file, two in `nutrition_history_provider.dart`), not two; all still resolve through the re-export.
- This record was written by the round-3 review seat, not by the plan's author. No B-pass has happened yet, so there is no `bpass` line.
- **B-pass:** the first seat found one P2 (a weigh-in of 0 or less won over a good profile weight and a Cut read "reached") and three P3 (the cap on `latestKg` unpinned, the same-day tie unpinned, the "no reader yet" scan blind to tear-offs). The fix commit 49843ca2f ignores a non-positive weight everywhere, keys the trend by day and adds an import scan; the delta round re-ran each first-seat mutant (all red), ran new mutants on the fixes (all red or equivalent) and found no open P0, P1 or P2.
