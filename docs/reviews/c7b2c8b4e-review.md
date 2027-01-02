---
reviewed_at: 2026-12-23T16:20:00+05:30
staged_against: c7b2c8b4e
blast_radius: platform
reviewer: claude-sonnet-via-skill (two context-blind seats)
lens_set: [guard_without_its_mirror, orphaned_body, unawaited_no_error_sink, asserted_fixture_value, blast_radius_mismatch, secrets_in_tree]
findings_count: 17
verdict: accepted
verdict_note: triaged by the author; no P0; the two P1 are fixed in the commit that adds this file; the founder approved merges of this programme on 2026-12-23
---

# Code review: push later, never lose an edit (PR 611, c7b2c8b4e, CI green)

Seat A: data loss and account isolation, with experiments. Seat B: callers, tests, words, records, read-only. Both: accept with fixes.

- **1 (P1, A):** a meal push that steps aside without reporting it (a pull is running, no re-baseline yet, no RPC, over budget, a slot left in conflict) still took the mark away, so a sign-out right then lost the meal without a question. Fixed: the section says so (`notAllSent`), the mark stays, and
  a sign-out or a coach turn waits for the running pull first (`whenIdle`). The author found the same in the exercise logs, which step aside for a running restore; same fix.
- **2 (P1, A):** a write while the sign-out question is open was not marked, so "stay" left it unsent. Fixed.
- **3 (P2, A and B):** the switch left old marks in force for 14 days, sent on `hidden`, and pushed at two new places. Fixed: marks count only while the delay is on; the new places do nothing.
- **4 (P2, A):** the PRO ensure waited up to a minute after midnight, but Train's repair must find it started. Fixed: at once, as before. It asks the server only for a PRO user whose phase just ended, so nothing was gained by spreading it.
- **5 (P2, A):** a second sign-out tap could show the question again, and "stay" lifted the seal of the running one. Fixed.
- **6 (P2, A):** 20 s per launch and restore for what is owed, on a server that hangs. Fixed: 8 s; the restore leaves the rows alone anyway.
- **7 (P2, A):** a template pass stopped by the identity migrator took the mark away. Fixed.
- **8 (P2, A):** a session that ends by itself is flushed with a dead token. Accepted; in the plan's risks.
- **9 (P2, B):** nothing proved that the wipe waits for the flush. Added: a real sign-out with a held write.
- **10 (P2, B):** nothing pinned the real waiting times. Added.
- **11 (P2, B):** launch order and wiring by presence only. The launch order is pinned (`checkAndSync` needs an initialised Supabase); the send itself is tested through the restore.
- **12 (P3, B):** leaving no longer pushes rows of a writer that never asks for a push. Enumerated: launch migrators and flags only; the daily sweep sends them. In the plan.
- **13 (P3, B):** a meal logged in the minute before 20:00 can come too late for that evening's alert. In the plan.
- **14 (P3, B):** event order, live region of the saving text. Fixed. The registry keeps the event under `failure_op_types`: it has no other place for it.
- **15 (P3, A):** a midnight timer survives `dispose`. Accepted: it checks the account and that the observer is attached.
- **16 (P3, A):** a mark noted while the boxes switch may land in the other account's box. Accepted: one needless question, no data.
- **17 (P3, A):** a mark that never clears costs one pass at each leaving. Accepted.

17 mutants of these fixes, each applied and restored, each caught.

## Founder triage notes
None yet.

## Tuning entry
- **2026-12-23** - blast-radius platform - 17 findings; 0 false_alarm; tuning: none.
