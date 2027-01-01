---
reviewed_at: 2026-12-23T16:35:00+05:30
staged_against: 7de80c343
blast_radius: platform
reviewer: claude-sonnet-via-skill (two context-blind seats)
lens_set: [guard_without_its_mirror, orphaned_body, unawaited_no_error_sink, asserted_fixture_value, blast_radius_mismatch, secrets_in_tree]
findings_count: 9
verdict: accepted
verdict_note: triaged by the author; no P0 or P1; the fixes are in the commit that adds this file; the founder approved merges of this programme and one ai-proxy deploy on 2026-12-23
---

# Code review: a coach turn has an end (PR 613, 7de80c343, CI green)

Seat A: correctness, money and abuse, with experiments (accept). Seat B: tests, client, deploy, read-only (accept with fixes).

- **1 (P2, B):** a turn that took over 30 s and had finished when the phone re-sent it still takes a second message. Accepted and written down (plan, bug report): the row has no completion time, and the app reuses its key for a deliberate repeat.
- **2 (P2, A and B):** two sends at the same moment both pass the read before either reserves. Not new; written down.
- **3 (P2, A):** a row whose closing write failed locks the same words for 75 s. Accepted; written down.
- **4 (P2, B):** the planned check after the deploy sent the pair at the same moment and could not tell. Changed: 1 to 2 s apart.
- **5 (P3, A and B):** the new alert source still said "Gemini exhausted all attempts". Fixed, with a test.
- **6 (P3, A and B):** the direct HTTP fallback of the app re-sends once more on the 503 before it says "still working". Accepted: no app change in this unit, and the answer costs nothing.
- **7 (P3, A):** the second write of a batch can be cut. Intended.
- **8 (P3, B):** stale words: "30 s dedup" in two places, the limit missing in `docs/architecture/ai.md`. Fixed.
- **9 (P3, B):** the request gate counts every 503 against the server's health. Accepted, not new.

Confirmed by experiment (seat A): a late rejection reaches nobody; an aborted body read is an `AbortError`; microsecond timestamps parse. The 3-a-day refund budget is enforced in SQL.

28 mutants: 25 caught, one equivalent, one removed line, one sharper test.

## Founder triage notes
None yet.

## Tuning entry
- **2026-12-23** - blast-radius platform - 9 findings; 0 false_alarm; tuning: none.
