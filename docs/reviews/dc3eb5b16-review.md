---
reviewed_at: 2026-12-23T21:05:00+05:30
staged_against: dc3eb5b16
blast_radius: platform
reviewer: claude-sonnet-via-skill (two context-blind seats)
lens_set: [guard_without_its_mirror, cross_user_leak, asserted_fixture_value, silent_fallback, blast_radius_mismatch, secrets_in_tree]
findings_count: 9
verdict: accepted
verdict_note: triaged by the author; both seats said accept with fixes; every P1 and P2 is fixed or answered below; nothing is live, the migration and the deploy each wait for the founder's go
---

# Code review: a full reload in one database statement (PR 616, dc3eb5b16, CI green)

Seat A: security and correctness. Seat B: tests, CI and rollout. Both read-only.

- **1 (P1, A; P2, B):** the time limit of one statement (57014) was answered with a 500. A user with much data on a slow server would never get a reload again, where the old reads work; ADR-0017 had rejected the plain RPC for this reason. Fixed: 57014 goes to the reads; the comparison in CI now proves it with a statement that sleeps. Only no connection, no resources or no answer is a 500.
- **2 (P1, B):** the draft was a plain CREATE, so another branch would fail once the live structure holds the function. Fixed: CREATE OR REPLACE, a rule in both READMEs, and a test that turns red when a draft stays behind next to its migration.
- **3 (P2, B):** the hang test waited a fixed 5 s for the API. Fixed: it polls.
- **4 (P2, B):** stale words (index.ts header, ADR-0017, functions and migrations rules, plan). Fixed; ADR-0017 carries an amendment.
- **5 (P2, A):** over 8 MB the statement runs for nothing before the reads. Accepted: about half a second for two busy years and more; `reason=too_large` in the log says how often.
- **6 (P3, B):** the comparison took `true` for `1` and could not see a lost order inside a meal or a template. Fixed.
- **7 (P3, B):** `empty_columns` counts an empty list as filled, and the made-up rows do not know every column type. Accepted: an unknown type stops the seed with its name.
- **8 (P3, A):** a signed-in user can call the function directly, as often as they like. Accepted: the same rows they can read today, at most 8 s and 8 MB a call.
- **9 (P3, A):** which status PostgREST sends for each code was taken from knowledge. Answered: the code decides first, and 57014 is now measured in CI.

Sound, checked by seat A against the policies, grants and every read: no way to another user's rows, no server-only column, the same filters, orders and limits, an index for every correlated read.

32 harmful changes to the SQL and the function, one by one: all noticed. One more (the second fence on the template's owner) changes nothing because row security hides the row already.

## Founder triage notes

None yet. The founder approved building and testing step 4a-1 (2026-12-23) and merges of this programme once CI is green and the review accepted.

## Tuning entry

- **2026-12-23** - blast-radius platform - 9 findings; 0 false_alarm; tuning: none.
