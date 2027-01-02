---
hermes_pass_id: 2027-01-02-hermes-delete-cancels-subscription
ran_at: 2027-01-02T10:00:00+05:30
batch_scope: branch delete-cancels-subscription (PR 782), origin/main...f4f753533, its fixes up to 537425440
lens_set: [L1, L2, L14, L21, L22, L23, L29, L35, L40]
agents_dispatched: 3
findings_total: 12
findings_by_severity: { P0: 0, P1: 0, P2: 5, P3: 7 }
reviewed_commit: 62173bcc2f62aba8e674257260720220f8393184
verdict: accepted
---

# Hermes pass: deleting an account stops its subscription

Seats without context, **Sonnet** (the founder's standing rule), none with the live systems. Two read the whole branch at
f4f753533, side by side with the code review; the third read the fixes, twice, and its findings (9 to 13) stand in
`docs/reviews/537425440-review.md`. Every finding was checked against the code by the author.

## L1, L2, L21, L23, L40: money and failures
- P2, an id Razorpay does not know never ends: **kept on purpose** (code review, 8).
- P2, "we will keep trying" is untrue when our table could not be read: **fixed**, the web text no longer says it.
- P2, a job goes when the account is still there: **by decision**, nobody cancels the plan of a living account; the alert says so now.
- P2, one store stopped, the other not, and the user is not told: **fixed**, a user with a Google Play plan reads that its renewal may be off.
- P3, a function cut off after the account leaves the customer at RevenueCat: **fixed**, every deletion writes its job before the account goes and removes it at the end.
- P3, the text of the alert for older apps and the operator; one hanging store uses the time of the other: **fixed**, both; the stores are asked side by side.
- Clean: each store alone, both, a lost answer, a cancel not shown yet, RevenueCat unreadable with and without a trace, no secret, the switch, the webhook afterwards.

## L14, L22, L29, L35: security, privacy, database
- P2, the user's id stays in alerts, in the log of deletions and in an unfinished job: known, **OI-763** extended; named in the note for the website.
- P3, the kept record leads to the person at Razorpay or Google, and goes only with a later deletion: the comment of the table is **corrected**; the purge is **kept**, no record falls due earlier than eight years after its payment.
- P3, a sender's address can be forged: **fixed**, the runbook asks the address of the account and waits for a yes.
- P3, the operator path did not look the account up: **fixed**, before any store is asked.
- P3, `lock_timeout` outside a DO block, `anon` not checked: **fixed**, both.
- P3, the body is read before the caller is known: **kept**, the gateway refuses a bad token before the function starts.
- Clean: definer rights, grants, RLS, the cascade by the sign-in service, a second run, the comparison of the key, no address or secret in the diff.
