---
branch: payment-record-period
date: 2027-01-02
plan: docs/plans/payment-record-period.md
blast_radius: catastrophic
review_rounds: 2
ground_truth_verified: true
existing_code_checked: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/419288479-review.md
hermes: accepted
hermes_report: docs/audit/2027-01-02-hermes-payment-record-period.md
---

# Plan-review record: how long the payment record of a deleted account stays

**Ground truth.** Migrations 161, 182, 187 and 242, the mirror and the live table read on 2027-01-02. The periods: Companies Act s.128(5), CGST Act s.36 and Income-tax Rule 46, from public copies of their text; an accountant has not confirmed them.

## Round 1 (context-blind seat on ec9871567, CI green): needs minor changes, 0 P0, 0 P1, 2 P2, 4 P3

| Point | Answer |
|---|---|
| 1, P2: the website still says 8 years | In the plan; the founder is told and changes it after the merge |
| 2, P2: the rehearsal accepts wrong versions | True. Four cases and four breaks added |
| 3: the plan's line on days of grace is false | True, corrected |
| 4: the draft check compares names as words | True. By number, and only the newest may be named |
| 5: no statement that checks the grant | Read live after the apply instead |
| 6: what was searched is thin | Completed |

## Round 2 (another context-blind seat, on 33b7fc67c, CI green): converged after two small fixes, 0 P0, 0 P1, 2 P2, 3 P3

| Point | Answer |
|---|---|
| 1, P2: no diagnose line in the header | Added before the apply |
| 2, P2: the plan reserves no number | Added; 243 reserved before the apply |
| 3: the rollback is thin | True: a new migration, with the comment |
| 4: a start in the future | Stays longer, never shorter |
| 5: the Razorpay line says tax law | Another claim; unchanged |

**Converged.** The code review (two seats) and the two Hermes seats stand in the files named above.

**Live** (founder's go 2027-01-02 for the sentence, the apply and the merge): migration 243 at 18:23 IST, read back: the body of the file, rights unchanged, 15 subscriptions, no kept record.
