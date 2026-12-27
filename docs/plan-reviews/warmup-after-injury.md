---
branch: warmup-after-injury
date: 2026-12-27
plan: docs/plans/warmup-after-injury.md
blast_radius: account
review_rounds: 2
ground_truth_verified: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/5b35db8ce-review.md
---

# Plan-review record: the warm-up follows an injury at once

**Ground truth.** Read at eaafe3596: every reader and writer of `warmup` and `cooldown` under `lib/` and `supabase/functions/`, the map of moves and its floor, the reader of the finisher's rule, the order of the coach's writes.

## Round 1 (2026-12-27, a context-blind seat on 9b0ee21ff): needs-changes, 1 P2, 5 P3

It compared the shown day with a new plan over sets of the nine injuries, six kinds of day and two levels: no difference after the lead-in.

| Finding | Answer |
|---|---|
| 1 (P2): six breaks stay green | Each has its test: what `shortenDay` drops and how long the day is after it, a profile that cannot be read, both keys and blanks of a name, the kind of Deep Breathing. |
| 2 (P3): a healthy user is cut while the profile is not on the phone yet | True for the seconds of a restore; said in the plan. Unknown stays "every injury", as for the finisher: the moves that are left harm nobody. |
| 3 (P3): "5 min" would become five seconds | The walk takes the time the minutes count (`SessionBudget.timedItemSeconds`). |
| 4 (P3): a name outside the map stays | Said in the plan. |
| 5 (P3): a shortened day grows when the injury is over | Said in the plan. |
| 6 (P3): the register and three sentences | The missing reader and writers added, the range corrected, the sentences too. |

## Round 2 (2026-12-27, a context-blind seat on 75d638ca6): converged, 4 P3

It compared the shown day with a new plan over all 511 sets of injuries, six kinds of day, two levels, three places in the week, with and without a gym: no difference after the lead-in.

| Finding | Answer |
|---|---|
| 1: only a look at the source guards Home's call | True, and said in the plan. Break the call and that test goes red. |
| 2: the plan names a wrong old move, and days still to come can hold the right ones | Right. Side Bend Stretch and Wrist Rotations stood in plans until 4 November 2026, and a PRO plan runs up to twelve weeks. The rule knows both now, with a test. |
| 3: Spot Jogging without the hip, Push Up without the elbow | Older than this change; a new plan follows the same tags of the library. OI-774. |
| 4: two numbers of the plan | Corrected. |

## Code review (2026-12-27, a context-blind seat on 5b35db8ce): accepted, 5 P3

Three gaps in tests and documents are closed, a scan names the files that may read the stored moves, and the ticks of the warm-up list stay as they are. `docs/reviews/5b35db8ce-review.md`.
