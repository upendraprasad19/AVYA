---
reviewed_at: 2026-12-15T13:23:03+05:30
staged_against: 5daa410a
branch: oi-689-coach-reps-60
blast_radius: account
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, function_exception_swallow]
findings_count: 4
verdict: accepted
verdict_note: 0 P0/P1; the P2 and one nit fixed; one nit no change (by design); one nit confirmed
---

# B-pass: a custom exercise's default reps cap at 60 (PR 531, OI-689)

The reviewer saw no conversation context. It reviewed `git diff origin/main...HEAD` at `5daa410a`, with CI green on that head (sweeps ran). It ran mutants in a scratch copy and did not touch the worktree. All were killed:
- the record's `repsMax` at 61: 5 Dart tests red;
- the tool's `.max(61)`: 1 Deno test and the Dart parity test red;
- `kLogRepsMax` at 59: the parity test red;
- the formatter base at 3: the formatter test red;
- the formatter base at 1: the formatter test red.

Checked and found clean:
- `createCustomExercise.ts` is the only `defaultReps` schema, and only `ai-proxy` bundles it;
- the parity declarations carry description text only;
- the Dart readers (the dispatcher, the create writer, the sheet) and `promote-community-item` only copy the value;
- the registry ranges are unshifted (line counts unchanged);
- the formatter's legacy and deletion cases;
- the changed-fields-only edit check, both ways;
- the deploy order.

## Finding 1 (P2): the 3c closure ledger still named the gap as open
- **file:line:** `docs/audit/number_field_3c.closure.yaml:71-72`
- **fix:** the sentence now says the gap was OI-689, closed 2026-12-15 (founder call: 60, PR 531). Gate 40 passes.
- **status:** fixed

## Finding 2 (nit): the helper line `Logged sets allow up to 60` is now redundant
- **status:** no change. It is still true, it states the limit before SAVE (the bound message shows only after a refused save), and `custom_exercise_sheet_bounds_test.dart` pins it.

## Finding 3 (nit): the formatter doc comment ran past 80 columns
- **fix:** re-wrapped.
- **status:** fixed

## Finding 4 (nit): the diagnose doc's "5 Dart tests red" for the record mutant was unconfirmed by the reviewer
- **status:** confirmed. My own run read 5, and the reviewer's own record-61 mutant also gave 5.

## Founder triage notes
None needed: no P0/P1.

## Tuning entry
- **2026-12-15** - blast-radius account - 4 findings; 0 false_alarm; tuning: none (a closure ledger that names an open OI is history the closing PR must re-read; lens 1's moved-prose sub-check already asks for old locations).
