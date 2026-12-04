---
branch: l4e2b-adherence
plan: docs/plans/2026-12-01-coach-parity-l4.md
blast_radius: platform
review_rounds: 4
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/l4e2b-adherence-bpass.md
---

# Plan Review: Coach/app one rule, Landing 4e-ii-b, the coach states adherence by the app's rule (OI-538)

- **Scope of this merge:** `_shared/adherence.ts` (the port of `getWorkoutAdherence`, `classifyScheduleDay`, the
  anchor, the cloud overlay); `getProgressSummary` reads the week rows, the earliest log, the onboarding stamp and the
  cloud's day rows inside a 4500 ms deadline, states planned / completed / rate (absent at 0 planned) or
  `adherence_unavailable`, and keeps the old count as `workout_days_logged`; `loadDayVetoes` gains an opt-in
  `withCompletedAt`; `withDeadline` moves to `_shared/with_deadline.ts`; the description through a parity pair, the ON
  golden, the word list; `_shared/workout_statuses.ts` deleted, the Dart math pin repointed; one fixture both
  languages run; registry, naming, CLAUDE.md, diagnose `4e2b7d`; the a2e9b7 Live section. Live: every bundle that
  imports a changed file redeployed after the merge.
- **Plan:** `docs/plans/2026-12-01-coach-parity-l4.md`, "4e-ii-b normative spec, v1" with its v1.1, v1.2, v1.3 and
  v1.4 folds.

## Rounds (context-blind Sonnet seats, two per round; every claim checked against the code before folding)
- **Round 1 (seats 59, 60) on v1:** 59 converged (P2/P3: fixture cases, onboarding stamp shapes, stated
  divergences); 60 not converged, 60-F1..F4 P1 (the Dart math pin reading the deleted file, 36 tool tests needing an
  rpc answer, the word list, an unbounded read). Folded as v1.1.
- **Round 2 (seats 61, 62) on v1.1:** 61-F1 / F2 P1 (the week rows lag a completion, a move or a template delete
  until the next plan push), 62-F1 P0 mechanical (a second stale word-list entry), 62-F2..F8 (no timer outliving the
  handler, seams, the budget). Folded as v1.2 (the cloud overlay through `loadDayVetoes`).
- **Round 3 (seats 63, 64) on v1.2:** both found the same P1 (63-F1 / 64-F1): the overlay set `completed_at` null and
  so un-demoted a day completed early (louder than the app). Folded as v1.3: the demoting cloud stamp through an
  opt-in `withCompletedAt`, the ghost check removed (the app keeps past ghost days), a cancelled flag, a
  whole-promise catch, the week-count test.
- **Round 4 (seats 65, 66) on v1.3:** both converged, no P0/P1. 66-F3 P2 (a moved / dropped week row must not be
  turned into a completion), 66-F1 P2 (four cron bundles import `schedule_vetoes.ts`: redeploy them), 66-F2 / 65-F2
  P2 (the two catch guards; an object-typed row cannot reach the fold), 65-F1 / 65-F3 P2 (stated divergences:
  the completing device's ms-only stamp; ghost templates in either direction), P3 fixture cases. Folded as v1.4.

## Round count
`review_rounds: 4`. Rounds 3 and 4 each found less than the one before (round 3: one P1, the same in both seats, in
the mechanism round 2 added; round 4: none). The v1.4 fold changes wording, adds one guard (66-F3, with its test and
mutant) and fixture cases; the B-pass seats read it.

## Ground truth
Seats read the cited files at main 7b6c9906f and, from round 4, the working tree's draft: `getWorkoutAdherence`,
`_eligibleDaysBack`, `_earliestUserAnchorKey`, `classifyScheduleDay`, `getScheduleForDate` against `rowAsShown`,
`loadCompletionInputs` and its span limits, `loadDayVetoes`, `cleanSyncTemplateSchedule`, the restore ghost filter,
migrations 013 (UNIQUE) and 149 (the completed guard), the fan-out's `completed_at`, the word-list check, the parity
goldens and the importers of every changed file.
