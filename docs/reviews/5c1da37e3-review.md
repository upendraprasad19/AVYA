---
reviewed_at: 2026-12-29T03:20:00+05:30
staged_against: 5c1da37e3cc832b959e2fda1518ad3dc5b01c1ac
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror]
findings_count: 5
verdict: accepted
---

# Code review: first month 1b, finish screen headline and numbers

Context-blind Sonnet reviewer over the commit, static only. No P0 or P1.

## Finding 1 — P2 — the share card could read the plan day, not the day saved
- **status:** fixed (`_showWorkoutReceipt` uses the summary's session date; widget test, break red)

## Finding 2 — P2 — no test could fail on "counts only what was saved"
- **status:** fixed (a real FINISH with a refused write and a carry; both breaks red. The first carry
  fixture had a distance, so its reps were already dropped and the break stayed green.)

## Finding 3 — P3 — totals came from the sets sent, not the sets stored
- **status:** fixed (read back from the written row, this FINISH's sets only, by their times)

## Finding 4 — P3 — plan text and registry did not match the code
- **status:** fixed

## Finding 5 — P3 — after REVIEW there was no way back to the finish screen
- **status:** fixed (the disabled `ALREADY SAVED` button is now `SAVED · SEE SUMMARY`; writes nothing)

## Tuning entry
- **2026-12-29** - blast-radius platform - 5 findings; 0 false_alarm; tuning: none.
