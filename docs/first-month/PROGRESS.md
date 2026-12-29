# First month: progress

Spec and taskboard live on the board page the founder shared. No user numbers or private data here.

## Current
Finished: in `main` since 2026-12-30 (PR 745, 257cc93f7), the web app with it. The privacy sentences were live on the website
before that. Open, all with the founder: the build (55 or later) and the Play Console answers
(`docs/operations/GO_LIVE_CHECKLIST.md`, row 3.8), the checks on a phone, and which accounts go into `test_accounts`.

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
- 2b a tap opens its screen, 2c quarter-hour times and the reminder promise: PR 738, merged into develop (215769ba1).
- 7 four small fixes: PR 739, merged into develop.
- 3a to 3e the missed workout (question, sick days, no gym, something hurts, the server's messages): PR 740, merged into
  develop (56512f70f).
- 4 the first week: PR 741, merged into develop.
- 5 the Sunday recap and the weekly aim: PR 742, merged into develop (9822cdc57).
- 6 who comes back, in the founder's digest: PR 743, merged into develop (9ca0deaff).
- The release (the privacy sentence in the app, the final review of all pieces): PR 744 into develop, PR 745 into main.

## Migrations and functions live
- 228 `user_day_cards` and `record_day_cards`, applied 2026-12-29 11:25 IST.
- 229 `workout_morning_message` (the kind `morning`, `workout_morning_due`), applied 2026-12-29 13:06 IST.
- `workout-window-closing` v35 and `morning-alert` v55 (2a-2), deployed together 2026-12-29 13:24 IST. Dry runs of
  the evening, early and morning modes answered 200; nobody has the early message until a build from 55 on is out.
  Rollback sources: f275269 and 62af7eb.
- 230 `missed_workout_questions` (3a, 3e) and 231 `user_sick_days` (3b to 3d), applied 2026-12-29 16:31 IST.
- 232 `user_first_weeks` (4), applied 2026-12-29 16:55 IST.
- 233 `missed_question_other_day` (3e, from the code review), applied 2026-12-29 17:19 IST.
- 234 `user_weekly_aims` (5), applied 2026-12-29 18:01 IST.
- 235 `founder_first_month_counts` and `test_accounts` (6), applied 2026-12-29 18:43 IST, the function again at 20:04 after the code review.
- 236 `workout_reminder_recap_kind` (5, from the code review), applied 2026-12-29 19:49 IST.
- `workout-window-closing` v36, `streak-guardian` v46, `morning-alert` v56, `re-engagement` v29 and `protein-gap-alert` v30
  (3b to 3e), deployed together 2026-12-29 18:47 IST from 56512f70f. Dry runs of the first three
  answered 200. Rollback sources: 2dfdf59 (closing, morning), 62af7eb (guardian), 63d0234 (the other two).
- `weekly-recap-ready` v38, `streak-guardian` v47 and `workout-window-closing` v37 (5), deployed together 2026-12-29
  20:59 IST from 9822cdc57. Dry runs answered 200. Rollback sources: 63d0234 (recap), 56512f7 (the other two).
- `founder-digest` v24 and `telegram-admin-bot` v21 (6), deployed together 2026-12-29 21:09 IST from 9ca0deaff. The digest
  refuses an unsigned call (401); it has no dry run, so its first real text is the scheduled one, 08:00 IST.
  Rollback source: ed2d7a8.
- `morning-alert` v57, `weekly-recap-ready` v39, `streak-guardian` v48 and `workout-window-closing` v38 (the final review's
  fixes), deployed 2026-12-29 22:58 IST from 5171532, by mistake BEFORE the release PR was merged: one unrelated app
  test was red on that commit, its Deno tests were green. Dry runs answered 200; kept. Rollback sources: 56512f7
  (morning), 9822cdc (the other three).

## Migrations and functions written but not live
- None.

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
