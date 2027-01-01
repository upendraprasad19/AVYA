---
reviewed_at: 2027-01-01T15:45:00+05:30
staged_against: a09ffed92d330e087ed6f004cdad1d1755e4db7d
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 7
verdict: accepted
---

# Code Review: a09ffed92 (coach-speaks-first)

One fresh reviewer, no context. No P0, no P1.

## Finding 1 — P2 — words of hurting oneself did not silence the coach's first line
**Confirmed** for a turn whose answer failed: an answer that came through names a helpline, and that was seen. Fixed: the plain words in English, Hindi and Hinglish, and ache and numbness.

## Finding 2 — P2 — "Clear conversation" took the silence away with the words
**Confirmed.** Fixed: `CoachInteractionRepository.talkSince` reads the rows a clear hides.

## Finding 3 — P2 — a message sent from another screen stored a line nobody had seen
**Confirmed** (the progress review sends from Profile). Fixed: the chat screen hands the line it shows to `send`; no other caller has one.

## Finding 4 — P2 — the stored line could differ from the one on the screen
**No defect on its own:** the screen watches the provider, so a read there gives the drawn value. Closed by the fix of 3 all the same.

## Finding 5 — P3 — "Morning" stays on a page left open for hours
**Accepted.** The day itself turns at midnight; only the greeting word can be old, until the page is looked at again.

## Finding 6 — P3 — the cost of each rebuild
**Accepted.** One copy of a map of weigh-ins, when the thread or the day changes.

## Finding 7 — P3 — on a new phone it spoke before the history was back
**Confirmed.** Fixed: `ownLogsBackProvider`, as every other judge of the user's own logs.

Each fix was broken once, and a test was red each time.

## Tuning entry

- **2027-01-01** - blast-radius account - 7 findings; 1 false_alarm; tuning: for a rule that silences on what was said, ask what hides the words (a clear, a failed answer, a restore under way).
