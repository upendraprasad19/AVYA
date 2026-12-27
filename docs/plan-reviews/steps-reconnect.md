---
branch: steps-reconnect
date: 2026-12-27
plan: docs/plans/steps-reconnect.md
blast_radius: account
review_rounds: 1
ground_truth_verified: true
verdict: pending
---

# Plan-review record: Health Sync after a new install (OI-776)

**Ground truth.** Read at 45b7691ab: the switch's writers and readers, the health service, the sheet and its two doors, Home's row, the restore's tick; live: the founder's step rows and sign-ins of December; Android's and Google Play's documents on Health Connect.

## Round 1 (at 2edadf377, six findings, no P0 or P1)

| Finding | Answer |
|---|---|
| After a sign-out the sheet comes again and says something untrue (P2) | The sync comes back by itself where the phone still allows it; the mark lives in a box a sign-out leaves alone |
| A read can lower the day's count, here and in the cloud (P2) | Stored only when it is more than the row holds |
| "Read today" can be the cloud's time, beside an older weight | The time is this phone's own read; an older weight names its day |
| Home counts as in front under another tab | Asked in Home's own and in the app's navigator, with the tab |
| Texts: the app's name in Android, one window, Health Connect as a separate app, tier | Corrected |
| A read that hangs blocks the next; a permission taken back is not seen | Ten seconds for each question; the phone is asked each time what it allows; a start opens no window any more |

The three breaks no test found are found now.
