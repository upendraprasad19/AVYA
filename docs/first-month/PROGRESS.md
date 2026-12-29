# First month: progress

Spec and taskboard live on the board page the founder shared. No user numbers or private data here.

## Current
Piece 1, finish screen, in slices: 1a share card, 1b headline and numbers, 1c first-workout medal,
week-4 headline and rank row, 1d next-workout card and Move day, 1e after week 4, 1f promotion screen.

## Done
- 1a share card fixes: PR 728, merged into develop (a7f3a2862).
- 1b headline and numbers: PR 729, merged into develop (787daeb17).
- 1c first-workout medal, four-weeks headline, rank row: PR 730, merged into develop (a82edbf48).
- 1d next-workout card: PR 731, merged into develop (495653230).

## In review
- 1d second slice, Move day (plan `docs/plans/2026-12-29-first-month-1d2-move-day.md`).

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
- 1c limits, accepted: no "Four weeks done" for someone who skips the last week-4 training day and
  does nothing else that week; an account under 14 days old, reinstalled before its history is back,
  can see the First Rep medal again; "Four weeks done" can show twice after a sign-out in week 4.
- 1d: the card promises no reminder yet ("I'll remind you at ..." waits for piece 2's rule of who a
  reminder reaches). The time picked there is the same one Edit Profile holds.
