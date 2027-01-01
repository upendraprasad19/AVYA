---
reviewed_at: 2027-01-01T15:25:00+05:30
staged_against: 6c50fbcad884c93a685516b5c4640c2ad14f8f1c
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 5
verdict: accepted
---

# Code Review: 6c50fbcad (coach-answer-buttons)

One fresh reviewer, no context. No P0, no P1.

## Finding 1 — P2 — a failed write of the "dismissed" marker was silent
**Confirmed.** `reject` is now the one writer of it for three doors. Fixed: the failure goes to `ErrorTelemetry` (`coach_dismissed_marker`); the no itself still does not wait.

## Finding 2 — P3 — two quick taps on "Aye, show me" open two sheets
**No defect.** The navigator takes no tap between a push and the next frame. Shown by a test with two taps and no frame between them; a guard added for it changed nothing and was taken out again.

## Finding 3 — P3 — some sentences kept an old button name
**Confirmed** for "Tap APPLY or SKIP." (half renamed), "the card's APPLY" and "APPLY" with Hindi letters after it. Fixed, each with a literal sentence in the test; "Tap Aye or SKIP the warm-up." stays, it is advice.

## Finding 4 — P3 — one test computes its expected words with the function under test
**False alarm.** That test is about WHICH line shows. The wording is pinned by literal sentences in `coach_answer_buttons_test.dart`, which the reviewer had not opened.

## Finding 5 — P3 — the quiet line no longer names the card
**Intended**, in the plan: the line stands in the card's own place, under the reply that proposed it.

## Tuning entry

- **2027-01-01** - blast-radius account - 5 findings; 2 false_alarm; tuning: a double-tap claim on a route push needs a run (two taps, no pump); the navigator absorbs the second.
