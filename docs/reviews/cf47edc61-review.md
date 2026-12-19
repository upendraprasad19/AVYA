---
reviewed_at: 2026-12-07T08:40:31+05:30
staged_against: cf47edc61b78bb1073626c117eb835ae1fe5c3f7
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [guard_without_its_mirror, writer_reader_drift, behaviour_worse_than_replaced, vacuous_test, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, function_exception_swallow]
findings_count: 4
verdict: accepted
verdict_note: no P0 / P1 / P2; three P3 fixed in the follow-up commit on the same branch (a stale board row, a weak first point in the chart leg of the new test, a comment that was too wide), one P3 is stated behaviour. The reviewer ran six test files as a baseline (365 green) and twelve mutations of its own, all red, with the tree restored (git status empty)
---

# Code Review — cf47edc61 (OI-638 unit 1, one rule for "target weight reached"; PR 464)

Committed three-dot diff `origin/main...HEAD` of the head whose CI is green (the plan-generator
sweeps ran). A fresh Sonnet reviewer with no context of the build. App only; nothing is deployed.

## Finding 1 — P3 — writer_reader_drift (stale doc)
- **file:line:** docs/plans/weight-photo-timeline.md:104
- **claim:** the board row of slice 3.3 still said "reached" is at or past the target.
- **verification:** `git grep -n "at or past the target" docs/plans/weight-photo-timeline.md`
- **status:** fixed (the row names the one rule)

## Finding 2 — P3 — vacuous_test (weak leg)
- **file:line:** test/contracts/target_reached_one_rule_test.dart (chart leg, the first point)
- **claim:** for a reached Build row the earlier weigh-in `latest + 40` is itself reached, so those rows could not tell a footer that reads the first point from one that reads the latest. Other rows already killed that mutant (40 red).
- **status:** fixed (a Build row's first point is `target - 40`); re-mutated: a footer reading `allPts.first` reddens the Build rows too

## Finding 3 — P3 — comment accuracy
- **file:line:** lib/features/onboarding/target_weight_check.dart (the comment above `if (weeklyRate == 0)`), lib/features/profile/CLAUDE.md
- **claim:** "a target that is not positive or not finite" is too wide: an infinite target returns `adjust` first.
- **verification:** traced; the guard is reached by a target of 0 or less with a weigh-in within 0.5 kg of it (pinned: `k('lose_fat', 0.3, 0.3, 2, 0)` is `none`) and by NaN.
- **status:** fixed (both sentences)

## Finding 4 — P3 — behaviour (reading)
- **claim:** with the wider window a latest weigh-in that moves from 78.5 to 78.6 (Cut to 78) ends the reached run and hides an undismissed card: the same edge the exact-target rule had, now at the window's edge.
- **status:** stated behaviour, no change

## Lenses with nothing to report
Non-finite inputs (both guards mutation-proven), `projectionCalloutKind` with a negative or NaN span, Maintain and legacy keys, the Home card's `select` at sign-out, registry line cites and source-window pins of the four touched files (none), secrets, unawaited calls, swallowed exceptions.

## Reviewer mutations
Twelve, all red: either `isFinite` guard dropped (8, 6), `weightGapTenths` arguments swapped (73), the date gate's arguments swapped (4), the Home card reading the goal with `ref.read` (2), the footer judging the first point (40), the card's `past` hard-coded to Cut (9) or Build (19), the callout judging `firstW` (34), the callout's reached check before the history gate (10) or before the Maintain branch (9), the no-direction arm made the Cut arm (32).

## Founder triage notes
None needed.

## Tuning entry
- **2026-12-07** - blast-radius platform - 4 findings; 0 false_alarm; tuning: none to the lenses. In a table test that feeds a widget a decoy value "that would give the other answer", derive the decoy per row from the rule's direction: one fixed offset is on the reached side for half the goals.
