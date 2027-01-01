---
reviewed_at: 2026-12-30T12:30:00+05:30
staged_against: 7eb954d692a3688640e021642136e7c3b0c551c0
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 1
verdict: accepted
---

# Code Review — body-fat-tape (tape measurements)

No P0, P1 or P2. One P3 and two notes.

## Finding 1 — P3 — unawaited_no_error_sink
- **file:line:** lib/features/profile/services/tape_estimate_offer.dart (after the dialog answer)
- **claim:** nothing caught a throw from the save or the target recompute; a throw
  after the figure was written also skipped the screen refresh and the open
  Edit Profile form.
- **status:** fixed. The apply is inside a try/catch with a non-fatal and a
  message; refresh, push and `onApplied` run whenever the figure was written.
  Test: "a failed target recompute is said, and the screens still take the stored
  figure".

## Note 1 — old app, new server
An app build without neck shows no card for a neck log while the coach says it
saves. All accounts are testing accounts until the store launch. Accepted.

## Note 2 — kill switch bytes
The proxies pass the neck swap with `DISABLE_WRITE_CLAIM_RULE` on, as they do the
water sizes. The module comment now says so.

## Founder triage notes
Accepted under the standing merge approval of 2026-12-30.

## Tuning entry
- **2026-12-30** - blast-radius platform - 1 finding (P3); 0 false_alarm; tuning: none.
