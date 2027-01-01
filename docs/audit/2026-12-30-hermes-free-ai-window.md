---
hermes_pass_id: 2026-12-30-hermes-free-ai-window
ran_at: 2026-12-30T21:26:36+05:30
batch_scope: branch free-ai-screens (PR 758), origin/main...dafc25230
lens_set: [L1, L2, L14, L21, L22, L23, L29, L35, L40]
agents_dispatched: 3
findings_total: 23
findings_by_severity: { P0: 0, P1: 2, P2: 7, P3: 14, false_alarm: 2 }
reviewed_commit: dafc25230d7ad74090e712737e3c0e3e634f54e0
verdict: accepted
---

# Hermes Pass: the end of the free AI, database to screen

Seats without context, **Sonnet** (the founder's standing rule), none with the live database: the migration and the seams
at ec1f227a8, the migration again at bc8c5fb4a and, by the same seat, the text that was applied (sha256 1d0ba6a5). The
byte comparison at the reviewed commit is in the code review (seat G). Accepted by the author under the founder's
delegation (2026-12-16): every finding is terminal.

## L2, L14, L22, L23, L35: migration 240
- P1, dates the owner can write moved the end: **fixed**. The sign-up is `auth.users`'; the onboarding lies between it and now; the start is bounded.
- P1, an infinite date made every call fail, which the server reads as open: **fixed**, with the largest date there is, found while fixing. A sweep of 576 date pairs: no error, no NULL, no later end.
- P2, a phone clock days behind stored a week less: **fixed** by the same bound.
- P2, a late start of an account older than 14 days is stored a week early: **accepted**, three rare things at once; the other way would let an owner move the date along.
- P2, the rehearsal had no such cases: **fixed**, 16 more checks (74); each bound broken once is red.
- P3: a read-only transaction failed (**fixed**); a new account gets new weeks (**accepted**, no rule of the database can tell); `lock_timeout` (**false alarm**, set and used inside one statement); old accounts end at once (**by decision**); the backfill holds writes to `users` for its time (**accepted**, 52 accounts); header lines, a missing `auth.users` row (**accepted**, unreachable).
- Clean: grants as each role, both arbiters, two first calls at once, `search_path`, a second run, week and midnight edges, the cascade.

## L1, L21, L29, L40: database to screen
- P2, the way back does not reach phones: **fixed** (code review, B1).
- P2, old builds: **settled by the order** (F3). P2, a plan said the migration was live before it was: true now.
- P2, the founder cannot see who is stopped: **no fault**, `paywall_shown`, `paywall_dismissed` and `paywall_upgrade_tapped` carry the feature name of this lock, and no other lock uses it.
- P3: two reads per free call (**accepted**), "4 free weeks" is not true for a Saturday start (**fixed**, no number), old words in two notes (**fixed**; one is an archived copy), an old client's start (**accepted**), a missing function fails open (**by design**, the database went first).

## Live, 2026-12-30
Applied 21:18 IST. The six functions deployed with the switch off. A throwaway account, 60 days old, tried every door with
the switch off, on, and on for PRO: refused only when free and on; no unit spent by a refusal; the help lines came with
a chest pain and with a crisis. Account deleted, switch off again.
