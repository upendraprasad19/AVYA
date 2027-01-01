---
reviewed_at: 2026-12-15T10:34:20+05:30
staged_against: d924072c
branch: number-field-3c-2c
blast_radius: account
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, function_exception_swallow]
findings_count: 5
verdict: accepted
verdict_note: 0 P0/P1; two P2 and two nits folded and mutation-proven; one nit by design (plan v7)
---

# B-pass: the edit-workout-log sheet on the shared field (PR 528, number-field 3c-2c)

The reviewer saw no conversation context. It reviewed `git diff origin/main...HEAD` at `d924072c`, with CI green on that head (sweeps ran). It ran 20 mutants in an archive copy and did not touch the worktree:
- 16 turned red;
- M2 (the cardio duration re-read from its text), M7 (`round` to `floor`) and M19 (no `trim`) are equivalent mutants;
- M17 survived (Finding 1).

Checked and found clean:
- an untouched save gives the same update map as `main`, including the value types (int reps and sets, double weight and km, stored cardio seconds);
- every OI-50 / OI-389 guard (F5 duration, `hadPerSetDuration`, the km twins, the blank-text rules, `hasAggregateData`);
- the hidden duration box of a `distance` row;
- the `repsAboveCeiling` swap inside `validateSetInputs` (`reps()` is reached only for the three rep types);
- the copy clauses and their other callers;
- keyboard order;
- the `log_exercise_logic.dart` registry shifts.

## Finding 1 (P2, test gap): the partial line's reps sentence was unpinned at the sheet (M17 survived)
- **fix:** a sheet test refuses one row for reps 61 while another saves, and expects the partial line with `kRepsTooHighMessage`.
- **mutation:** dropping the argument makes 1 test red.
- **status:** fixed

## Finding 2 (P2): the `_loadRows` cite started at the class line
- **fix:** both entries now read `line_range: 74-83` and `method: _loadRows (in _EditWorkoutLogSheetState)`, starting at the signature. The parity gate does not check this method shape: a deliberately wrong range passed. So the range was read by hand.
- **status:** fixed

## Finding 3 (nit): a positive km below 5 m showed as "0"
- **fix:** `editLogDecimalPrefill` uses 2 decimals but falls back to the raw value when they would read "0". A 0.004 km shows "0.004", and an untouched save keeps 0.004.
- **mutation:** the prefill showing "0" makes 1 test red.
- **status:** fixed

## Finding 4 (nit): Done on each set row's last box
- **claim:** the keyboard closes at the end of each set row.
- **status:** no change. This is the design in plan v7 (`last: true` on each row's final box), and the same as the live set row (Done on every box, 3c-2a).

## Finding 5 (nit, already there on main): mixed failures could pair one row's code with another row's type
- **fix:** `EditSheetFirstFailure` records the first failed row's code, type and raw together.
- **mutation:** not keeping the first record makes 1 test red.
- **status:** fixed

Every fold mutant was applied in place with an asserted single match and restored afterwards (`git diff` showed only the intended changes). Each failure was a test failure, not a compile error.

## Founder triage notes
None needed: no P0/P1.

## Tuning entry
- **2026-12-15** - blast-radius account - 5 findings; 0 false_alarm; tuning: none (a parity gate that does not read a prose `method:` shape is already lens-1's inserted-lines sub-check; the reviewer applied it).
