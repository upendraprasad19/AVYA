---
reviewed_at: 2026-12-15T11:53:37+05:30
staged_against: 7d92e6d9
branch: number-field-3c-2d
blast_radius: account
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, function_exception_swallow]
findings_count: 6
verdict: accepted
verdict_note: 0 P0/P1; two P2 and three nits folded and mutation-proven; one nit judged harmless (no change)
---

# B-pass: custom exercise default bounds (PR 529, number-field 3c-2d)

The reviewer saw no conversation context. It reviewed `git diff origin/main...HEAD` at `7d92e6d9`, with CI green on that head (sweeps ran).

Checked and found clean:
- the bounds equal the coach tool's zod schema (`createCustomExercise.ts`), so no coach call that zod accepts is refused;
- the writer refusal uses `invalid_input`, which the dispatcher already passes through;
- the edit check reads the cloud twin `default_duration_secs`;
- restore and `upsertCustomExercise` stay unbounded (legacy rows survive);
- the registry shifts in `workout_repository.dart` and the sheet.

## Finding 1 (P2): a blank Default Sets was checked as 0
- **claim:** the hint says `3 if empty`, but the pre-check parsed blank as 0 and refused.
- **fix:** `_sets` falls back to 3, the value the writer stores.
- **mutation:** fallback 3 -> 0 makes 1 test red.
- **status:** fixed

## Finding 2 (P2): a hidden reps box still blocked an edit
- **claim:** after switching the type to Timed, an out-of-range reps text left in the hidden box refused the save.
- **fix:** `default_reps` joins the edited map only while the reps box is shown.
- **mutation:** always including it makes 1 test red.
- **status:** fixed

## Finding 3 (nit): a stale error line stayed after the user fixed the value
- **fix:** `_clearError()` runs on every number-box and reps change, and at the start of each save.
- **mutation:** removing either clear makes 1 test red.
- **status:** fixed

## Finding 4 (nit): the class doc comment still described the old fields
- **fix:** rewritten.
- **status:** fixed

## Finding 5 (nit): the edit compare treated `" 4"` vs `4` as changed
- **fix:** both sides trimmed before the compare.
- **mutation:** dropping the trim makes 1 behavioural test red.
- **status:** fixed

## Finding 6 (nit): IME composing text could pass the reps formatter mid-composition
- **status:** no change. The formatter checks the final value of every edit, and the writer re-checks at save, so a composed value outside the rule is never stored.

The fold mutants were applied in place with an asserted single match and restored afterwards (`git diff` showed only the intended changes). Each failure was a test failure, not a compile error. The sheet tests now use an 800x1600 view, because the 85% sheet cap hid SAVE on the default view. The earlier mutants were re-run on that view and are all still red.

## Founder triage notes
None needed: no P0/P1. OI-689 (coach default reps up to 100 vs a logged set's 60) waits on a founder call.

## Tuning entry
- **2026-12-15** - blast-radius account - 6 findings; 0 false_alarm; tuning: none (a hint that promises a fallback value is a mirror case of lens 6: the pre-check must read blank the way the writer stores it).
