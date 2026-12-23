---
reviewed_at: 2026-12-23T12:35:00+05:30
staged_against: 62a4b063f
blast_radius: platform
reviewer: claude-sonnet-via-skill (two context-blind seats)
lens_set: [guard_without_its_mirror, orphaned_body, unawaited_no_error_sink, asserted_fixture_value, blast_radius_mismatch, secrets_in_tree]
findings_count: 14
verdict: accepted
verdict_note: triaged by the author; no P0 or P1; the fixes are in the commit that adds this file; the founder approved merges of this programme on 2026-12-23
---

# Code review: the request gate (PR 608, 62a4b063f, CI green)

Seat A: gate logic with experiments. Seat B: tests, words, records, read-only.

- **1 (P2, A):** a background write was aborted after 45 s and then sent again whole. Fixed: 150 s, and it does not count against the server.
- **2 (P2, A and B):** the weekly report could be sent four times, against the plan. Fixed: once. `admin-dashboard-data` keeps its cap of one; the plan now says so.
- **3 (P3, A, proven):** a failure that is no ClientException (TLS) left the gate raw, so postgrest sent it again. Fixed.
- **4 (P3, A):** the 5 min ceiling also held for foreground work. Fixed: only where the work waits.
- **5 (P3, A):** a timer that fires a moment early could strand the queue. Fixed.
- **6 (P3, A):** reading the token could throw while a place is given back. Fixed.
- **7 (P3, A):** `restore-user-snapshot` loses the long cold-start wait. Not taken: no such retry in 30 days of logs, and the careful retry of PR 604 follows.
- **8 (P3, A):** telemetry's `error_code` changes to GateException or GateTimeout. Accepted: no alert or query in the repo is keyed on the old names.
- **9 (P2, B):** the plan named other places for the background mark, and `Retry-After` for functions. Plan corrected.
- **10 (P2, B):** no test for the banner, three foreground marks, 408, 429 and a time-out in the restore exit, the coach cap, HEAD, a function's `Retry-After`. Added, each broken once.
- **11 (P2, B):** two tests passed for the wrong reason (the waits). Rewritten; the shorter wait in slow mode turned out never to matter and is removed.
- **12 (P3, B):** six stale comments. Fixed.
- **13 (P3, B):** the measured table has no committed reproduction. Accepted: the test asserts the bounds; the old numbers need 80 s of real waiting.
- **14 (P3, B):** the abort listener has no error sink. Accepted: nothing in the app passes an abort trigger that can fail.

## Founder triage notes
None yet.

## Tuning entry
- **2026-12-23** - blast-radius platform - 14 findings; 0 false_alarm; tuning: none.
