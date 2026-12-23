---
reviewed_at: 2026-12-24T01:44:00+05:30
staged_against: 2bae5cec6c4680e841ea1554c76589b0eb710b7d
blast_radius: account
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, sync_and_restore, chained_state, test_passes_for_wrong_reason, documents_against_code]
findings_count: 3
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal, CI was green on the reviewed commit (PR 621)
---

# Code Review: 2bae5cec6 (OI-734, PR 621)

## Finding 1 — P3 — a dropped day returns in the hold
- **claim:** the class of fault fixed for `moved` stays for `dropped`: a hold of a week with a dropped session has that session planned again, one more than the user did that week.
- **status:** false_alarm: the board entry decides it ("A `dropped` day coming back is right: the user dropped it for one week only"), and a test pins it (plan, section 5).

## Finding 2 — P3 — comment
- **file:line:** lib/core/services/workout_schedule_write_service.dart:356
- **claim:** "sets the rest" does not say what the caller sets.
- **status:** fixed: the comment names date, status and hold stamps.

## Finding 3 — P3 — test hygiene (a suspicion)
- **claim:** `hold()` sets the test clock and no tearDown resets it.
- **status:** false_alarm: both files call `resetTestClock()` in their `tearDown` (hold_week_mechanic:113, chosen_training_days:81).

## What the seat did
39 tests of the two files green; 6 mutants of its own choice, all caught (the status check, the count of the chosen days, the weekday of the rest row, the removal of the stamps, one stamp left out, the moved row's exercises in the rest row). It checked every writer of `status: moved` (one, `tool_dispatcher.dart`) and every key a reschedule stamps (seven, all in `_rescheduleStamps`), and that a move cannot leave its week.
**Not done by the seat:** its 7th mutant (the rest row's `type` taken from the moved row) had no result; the author ran the same mutant afterwards and it is caught. `workout_schedule_write_path_behavioral_test`, analyze and the full suite ran in CI on the reviewed commit.

## Tuning entry
- **2026-12-24** - blast-radius account - 3 findings, 2 false_alarm; tuning: none (both false alarms were labelled as suspicions and each is answered by one line of the board or of the test file).
