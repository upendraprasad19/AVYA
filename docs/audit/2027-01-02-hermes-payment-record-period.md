---
hermes_pass_id: 2027-01-02-hermes-payment-record-period
ran_at: 2027-01-02T17:30:00+05:30
batch_scope: branch payment-record-period (PR 791), origin/main...33b7fc67c, its fixes up to 419288479
lens_set: [L1, L2, L14, L21, L22, L23, L29, L35, L40]
agents_dispatched: 2
findings_total: 8
findings_by_severity: { P0: 0, P1: 0, P2: 1, P3: 7 }
reviewed_commit: 6e750980b4919186950ea7e922cb6c2de92cc5f1
verdict: accepted
---

# Hermes pass: how long the payment record of a deleted account stays

Two seats without context, **Sonnet** (the founder's standing rule), without the live systems, side by side with the code review,
whose second seat read the fixes. Every finding was checked against the code by the author.

## L1, L2, L21, L23, L40: money and data flow
- P2, records kept under 242 are not corrected: **verified clean**, 0 rows live before and after the apply.
- P3, the ledger note of 242 says 8 years: **kept**, it tells what 242 did.
- P3, a plan longer than a year would be read too early: **fixed**, the header of 243 says so; the writer refuses any other plan today.
- P3, free or promotional periods of Google Play count as paid: **kept**, the record only stays longer.
- Clean: every writer of subscriptions, web and Play, renewals, refund, grace, pause, buying again, referral days; nothing else deletes a row; no other text in lib/ states a period.

## L14, L22, L29, L35: database, security, privacy
- P3, "without your name" says nothing of the payment numbers: **kept**, true, and approved by the founder; they are named in the note for the privacy page.
- P3, a record can stay a year longer when no expiry is known: **verified clean**, the mirror always writes one.
- P3, the website says 8 years until it is changed: **blocked_on_user**, the founder changes it after the merge.
- P3, apply before a payer is deleted: **done**, 18:23 IST.
- Clean: definer rights, search path, grants, time zones, NULL, locks, two deletions at once, rollback.
