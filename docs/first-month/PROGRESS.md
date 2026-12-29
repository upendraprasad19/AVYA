# First month: progress

Spec and taskboard live on the board page the founder shared. No user numbers or private data here.

## Current
Piece 1, the finish screen, is complete. Piece 2, the early message: built, its last part in review. Piece 3, the
missed-workout card, in slices: 3a the question on Home, 3b sick days, 3c no gym, 3d something hurts, 3e the
server's messages.

## Done
- 1a share card fixes: PR 728, merged into develop (a7f3a2862).
- 1b headline and numbers: PR 729, merged into develop (787daeb17).
- 1c first-workout medal, four-weeks headline, rank row: PR 730, merged into develop (a82edbf48).
- 1d next-workout card: PR 731, merged into develop (495653230).
- 1d second slice, Move day: PR 732, merged into develop (a8c32e3d1).
- 1e after week 4: PR 733, merged into develop (24de24ce5).
- 1f promotion after the finish screen: PR 734, merged into develop (6bdff9ed0).
- 2a-1 day cards: PR 735, merged into develop (c04f5da60).

- 2a-2 the early message: PR 736, merged into develop (aa26c55c5).

## In review
- 3d something hurts (plan `docs/plans/2026-12-29-first-month-3d-something-hurts.md`). 3a to 3d share one pull
  request, `fm-missed-workout`.
- 3c no gym (plan `docs/plans/2026-12-29-first-month-3c-no-gym.md`).
- 3b sick days (plan `docs/plans/2026-12-29-first-month-3b-sick-days.md`).
- 2b a tap opens its screen, 2c quarter-hour times and the reminder promise: one pull request (`fm-quarter-hours`).
- 3a the missed-workout question on Home (plan `docs/plans/2026-12-29-first-month-3a-missed-card.md`).
- 2c quarter-hour times and the reminder promise (plan `docs/plans/2026-12-29-first-month-2c-quarter-hours.md`).
- 2b a tap opens its screen (same pull request; plan `docs/plans/2026-12-29-first-month-2b-tap-opens-screen.md`).

## Migrations and functions live
- 228 `user_day_cards` and `record_day_cards`, applied 2026-12-29 11:25 IST.
- 229 `workout_morning_message` (the kind `morning`, `workout_morning_due`), applied 2026-12-29 13:06 IST.
- `workout-window-closing` v35 and `morning-alert` v55 (2a-2), deployed together 2026-12-29 13:24 IST. Dry runs of
  the evening, early and morning modes answered 200; nobody has the early message until a build from 55 on is out.
  Rollback sources: f275269 and 62af7eb.

## Migrations and functions written but not live
- `missed_workout_questions` and `record_missed_question` (3a), number 230 reserved.
- `user_sick_days` and `record_sick_days` (3b), number 231 reserved; with it `workout-window-closing`,
  `streak-guardian` and `morning-alert` are deployed again.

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
- 1e, changed from the agreed words: the Home line does not say "tell me when you want another
  week", because the coach cannot book one. Home shows the same "One more week, free" card with its
  button, and the line reads "Four weeks done. Rest this weekend. Your free extra week is below."
- 1e limits, accepted: the offer covers the first extra week; after that the expired card offers
  the next one from the Monday. A reinstalled PRO user can see it until PRO is verified.
- Leaving a workout before Complete: PR 707 already keeps it on the phone with Resume, so nothing
  to build. Not checked on a phone.
- 1f: the rank check needs the network, so the promotion can open a moment after Home appears.
