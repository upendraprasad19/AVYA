# First month: progress

Spec and taskboard live on the board page the founder shared. No user numbers or private data here.

## Current
Piece 1, finish screen, in slices: 1a share card, 1b headline and numbers, 1c first-workout medal,
week-4 headline and rank row, 1d next-workout card and Move day, 1e after week 4, 1f promotion screen.

## Done
- 1a share card fixes: PR 728, merged into develop (a7f3a2862).

## In review
- 1b headline and numbers (plan `docs/plans/2026-12-29-first-month-1b-finish-headline.md`).

## Migrations and functions written but not live
None.

## Questions and asks
- Kept from the founder's go: no APK, no AAB, no version bump.
- 1b: the headline says "{workout name} is done." (the spec's "{Day name} day is done." does not read
  well for names like "Full Body A"). An extra workout on a rest day counts in both numbers of
  "N of M this week", as Home and the coach count it.
- 1b: after REVIEW WORKOUT the old disabled "ALREADY SAVED" button now reads "SAVED · SEE
  SUMMARY" and returns to the finish screen.
- Note: after 1a the share card lists records raised only; the Train rows and the coach's PR count
  still count a first-ever lift.
