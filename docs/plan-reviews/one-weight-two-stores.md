---
branch: one-weight-two-stores
date: 2026-12-26
plan: docs/plans/one-weight-two-stores.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/c263c05b8-review.md
---

# Plan-review record: a changed weight is a weigh-in, and an imported weigh-in is the profile's weight

**Ground truth.** Read at 29b71a895: every writer of a `weight_` row and of `current_weight_kg`, the health import, the sync and the restore of weigh-ins, the readers of both.

## Round 1 (2026-12-26, a context-blind seat on 2d7b3dcf8): needs-changes, 1 P2, 7 P3

| Finding | Answer |
|---|---|
| 1 (P2): a profile on the phone does not say that the weigh-ins came back, nor that it is not weeks old; the import ran before the restore and could put its row over the account's own, and push an old profile | Right. The reading now waits in memory until this start's restore is over and every part of the user's own logs came back within seven days (`ownLogsBackForCurrentUser`, OI-744). It hears both ends of a restore. |
| 2 (P3): the instant of the sync's start, not of the read | The clock is read when the reading is stored. |
| 3 (P3): a throw of the profile write skipped the rest of the sync | `ImportedWeighIns.take` never throws; the weigh-in stood and the screens heard of it (changed after the code review: it is taken back). |
| 4a (P3): Edit Profile drops the result of `logWeight` | Kept: the failure is reported there (`health_write_service_log_weight`), the profile WAS saved, and the next weigh-in puts the forecast right. Named in `athlete-state.md`. |
| 4b (P3): an open form writes an old weight back | An untouched weight is not written at all. |
| 4c (P3): the form replaces a weigh-in of the same day | Kept and said in the plan: the last word of the day counts, as with two weigh-ins on Home. |
| 5 (P3): the import's change is silent | One callback in the app widget: charts, profile and targets read again from every path, moved targets said with their numbers; snapshot pushed, badges counted. Home's own refresh is gone. |
| 6 (P3): breaks that stay green | The day in India, tomorrow, the typed weigh-in, the moment of measuring (`newestWeightOf`), the refresh: each has a test now. Edit Profile's two invalidations got theirs after the code review. |
| 7 (P3): no lock against a weigh-in typed meanwhile | The profile patch asks under its lock whether the row is still the import's and still the newest. |
| 8 (P3): small false statements | Corrected. |

## Round 2 (2026-12-26, a second context-blind seat on 47097b900): needs-changes, 1 P2, 6 P3

| Finding | Answer |
|---|---|
| 1 (P2): round 1 said the owner has a test, and it had none; five more guards stay green | Right, corrected above. Tests: the next account on the phone (the waiting reading and the profile write), two readings that wait, the hand-over in the health sync, the pushes, the context of the sentence. |
| 2 (P3): an older reading over a profile weight changed before this version | Named in the plan. |
| 3 (P3): a reading seven days old moves the targets alone | Right. The import asks for six days. |
| 4 (P3): another phone's weigh-in after a start without a network; a second reading of one day | The first is named in the plan. The second is changed: a later reading of the same day replaces the import's own. |
| 5 (P3): a restore that ends without all parts sends no signal | Named in the plan. |
| 6 (P3): the health app belongs to the phone | Named in the plan. |
| 7 (P3): loose statements; Edit Profile counts no badges | Corrected. Edit Profile counts none: it is opened from Profile, whose badge row counts whenever it is shown. |

## Code review (2026-12-27, a context-blind seat on c263c05b8): 1 P2, 6 P3, all answered

The P2: an import whose profile write failed left the row, and every later start found the day done, so the profile never got the weight. The row is taken back now. Findings and answers: `docs/reviews/c263c05b8-review.md`.
