---
reviewed_at: 2026-12-24T04:08:00+05:30
staged_against: 633faf8ceb3388665315d6d4fb2af76877c2cbbb
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [unsafe_direction, writer_reader_drift, null_and_wrong_types, switch_off_parity, test_passes_for_wrong_reason, documents_against_code]
findings_count: 5
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16); every finding is terminal, CI was green on the reviewed commit (PR 624)
---

# Code Review: 633faf8ce (OI-730, PR 624)

## Finding 1 — P2 — building the plan again in the middle of a phase
- **file:line:** lib/shared/repositories/plan_engine/plan_generator.dart:244, lib/features/profile/screens/edit_profile_screen.dart:2437
- **claim:** phase 2, bench 40 kg, asked 10, did 10: a rebuild gives 42.5 for the rest of the phase, and after the next session a further rebuild 45. The founder's sentence says "the next phase"; the diagnose document says "as before".
- **status:** fixed in the text, the code stays: the plan states it (section 3: "so it can give the next small step") and two reviewers read it. The number appears in the plan preview and the coach's log sheet only; the workout screen prefills the last logged weight. Each step needs a new session done as asked, and a session at the top of the range always gave it. The diagnose document says so now, and it is named to the founder.

## Finding 2 — P3 — a stored weight that is no number
- **file:line:** lib/shared/repositories/plan_engine/next_load.dart:84
- **claim:** `weight_kg: 'NaN'` makes `lowReps!` throw and `'Infinity'` makes the small step throw; the resolver then answers no weight for every lift. Both did not throw before.
- **status:** fixed: such a set (and such a top number) is no set; test `a weight that is no number is no set`; both guards removed once, both times red.

## Finding 3 — P3 — a row restored without reps says '10'
- **file:line:** lib/core/services/sync/sync_workout.dart:2280, :2892; lib/core/services/template_service.dart:363
- **status:** not changed, written into the diagnose document: held inside the range, the worst case is one small step too early.

## Finding 4 — P3 — `_leftOutByThePlan` (a suspicion)
- **claim:** a log dated in the future counts as a training day; a day can be off by one across a clock change.
- **status:** not changed: no screen logs into the future, and the day arithmetic is the one of `detrainingFactorSince`, which this rule only suspends.

## Finding 5 — P3 — dates and words
- **claim:** the documents say 2026-12-24 and the founder's go is of the 23rd; "small step" can equal the full one.
- **status:** false_alarm: the commit is of 24 December, 01:09 IST, and the go is dated the 23rd in every text; the plan says "at most the full step".

## What the seat did
55 tests of three files green; 18 mutants of its own choice, 16 caught, the two others change nothing (two matches make `.single` throw, which is caught; `lift < 8` stands beside a cut that starts on day 8). It read every branch for "never less than before, never more than today's full step" and found no input that breaks it.
**Not done by the seat:** the frozen parity test, the graded, decay and id tests, the goldens, the gates and analyze; all of them ran in CI on this commit, and the parity test again after the fix. The asked reps of weeks 3 and 4 against a real plan are in `prescribed_reps_behavioral_test.dart`, which logs four generated weeks.

## Tuning entry
- **2026-12-24** - blast-radius platform - 5 findings, 1 false_alarm; tuning: ask for stored numbers as text "NaN" and "Infinity" whenever a comparison is rewritten: `w <= best` drops NaN and `w < best` lets it through.
