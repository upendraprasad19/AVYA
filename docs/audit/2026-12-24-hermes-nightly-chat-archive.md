---
hermes_pass_id: 2026-12-24-hermes-nightly-chat-archive
ran_at: 2026-12-24T11:33:00+05:30
batch_scope: branch as6b2a-chat-archive (AS6b-2a always on, AS6b-2b dark), the staged diff over 63a6b8728
lens_set: [L1, L11, L15, L16, L21, L22, L23, L29, L40]
agents_dispatched: 2
findings_total: 9
findings_by_severity: { P0: 0, P1: 0, P2: 3, P3: 6 }
verdict: accepted
---

# Hermes Pass: the nightly chat memory (rolling-context)

Two context-blind seats, **Sonnet** (the founder's standing Sonnet-only rule). Each read the whole shipped files, not only
the diff. Neither had access to the live database: the live figures are the coordinator's reads of 2026-12-24. Accepted by
the author under the founder's delegation (2026-12-16): every finding below is terminal.

## Summary
- 0 P0, 0 P1. Three P2: the full batch that came back every night, the earlier summary behind blank rows (dark part), the
  steps of the deploy. All three fixed.
- No path was found that deletes a turn whose words are not kept, but for the hard-coded apology rows (known, written down).

## Findings by lens
### Seat 1: L1 writer/reader drift, L21 function correctness, L22 schema, L11/L15/L16
- P3 REAL: a turn archived by the job was dated by the night of the run, and its metadata by the UTC day. The coach is shown
  the row's `created_at` as the day it was said. Fixed: the row carries the turn's `created_at`, the metadata its IST day.
- P2 PARTIAL (dark part): five blank `fitness_summary` rows in a row would hide the last real one, and the new summary would
  replace it. Fixed: the read leaves blank texts out.
- P3 PARTIAL: the day's row is read, then written; a phone that sends its day between the two loses those keys until its next
  sync. Accepted: milliseconds at 02:30 IST, as before; stated in the plan's risks.
### Seat 2: L23 reach, L29 cost and correctness, L40 privacy, stored injection, the deploy
- P2 REAL: a refused summary deleted nothing, so a full batch came back every night (also Finding 1 of the code review).
  Fixed: when the batch was full its kept turns go; the stored summary stays.
- P3 REAL: a text over 1,500 characters is asked for twice while the embedding service is down, and the summary is made all
  the same. Accepted: bounded by one batch a night and safe; stated in the plan's risks.
- P3 PARTIAL: a database error's `details` can hold the user's words, and the insert's error is now logged. Fixed: the log
  takes the code and the message only.
- P3 REAL: nobody is alerted by `error_summary` on a successful night. Accepted: what is left undeleted is safe; the registry
  row and the plan say who reads it and when.
- P3 PARTIAL (dark part): a text a user plants in their own summary is carried on. Own account only. Written into the row of
  the ship-dark ledger, for the review of the switch.
- P2 REAL (procedure): the steps of the deploy. Fixed in the plan: save the live version first, deploy from a tree with the
  latest main, `verify_jwt` false, no POST with the cron secret as a test, read the first night's row.

## Checked, none
- Deletion promises: "Clear this chat" only hides; an account's deletion cascades over all three tables.
- Another user's reach: every read and the memory read carry `user_id`; ids for the delete come from the user's own read.

## Action items (all terminal)
- [x] five fixed in code or tests (the date, the blank rows, the full batch, the log line, the deploy steps) - coordinator
- [x] four accepted with the reason above - coordinator

## Self-evolution
- 2026-12-24 / nightly chat memory / 9 records, 3 P2 / 2 Sonnet seats. Signal: both seats and the code review met the same
  point from three sides: a refusal whose set to try again is the OLDEST rows never changes with new input. Lesson: for every
  "deletes nothing, tomorrow again", ask whether tomorrow's input can differ.
