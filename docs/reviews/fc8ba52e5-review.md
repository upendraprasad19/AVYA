---
reviewed_at: 2026-12-14T13:00:00+05:30
staged_against: fc8ba52e5
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 3
verdict: accepted
---

# Code Review - history analyzer reads the app clock (diagnose e84d1a)

Two context-blind reviewers of commit fc8ba52e5, static reading only. No P0, P1 or P2. Both confirmed release behaviour is unchanged and that reverting either line fails two cases of the new test.

## Finding 1 - P3 - diagnose doc
- **claim:** "rows ending the day before the pinned today" is false; the last row is 2 to 4 days before it.
- **status:** accepted, fixed

## Finding 2 - P3 - diagnose doc
- **claim:** `related_bugs` omitted d4c7a1.
- **status:** accepted, fixed

## Finding 3 - P3 - no upper bound on either window (before this commit too)
- **claim:** rows dated after a pinned "now" are counted.
- **status:** false_alarm: `demotedExercises` reads `schedule_*` rows, which include future scheduled days whose swaps must count; a clock pinned backwards exists only in debug and test builds.

## Tuning entry
- **2026-12-14** - blast-radius platform - 3 findings; 1 false_alarm; tuning: none.
