---
reviewed_at: 2026-11-29T11:01:45+05:30
staged_against: f67b603ccc5d4b4acecf4361846848d18eae605a
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, missing_input, asserted_fixture_value]
findings_count: 5
verdict: accepted
verdict_note: triaged by the author; all five fixed in the branch. The fix diff was not re-reviewed (its tests and mutations are the check).
---

# Code Review (B-pass) - hand-pick-any-exercise

One fresh, context-blind Sonnet reviewer on the CI-green head `f67b603c` (three-dot diff against
`origin/main`, 40 files). Read-only: it ran targeted tests (two runs, 135 and 90 passing) and could not
mutate code. Its `diagnose_stanza` passed `scripts/validate_agent_diagnose_stanza.dart`. No P0 or P1.

## Finding 1 - P2 - guard_without_its_mirror / L1
- **file:line:** `lib/core/services/swap_service.dart` `ownCustomRow`; `getCustomExercises` injects the key as `id`.
- **claim:** an own exercise stored with no `id` value (the first create sheet, `708d2910`) is offered by its
  Hive key, which the swap write could not look up: `exercise_not_found` after APPLY. With one row per name the
  own row also hides its working built-in twin. Whether any device still holds such a row is not known.
- **verification:** new test `an own custom saved with no id value swaps in by its Hive key` failed with
  `exercise_not_found` before the fix.
- **status:** accepted - fixed. `ownCustomRow` matches the key and returns the key as the id. Recurrence of the
  "Hive key not injected as id" class (f4c9e1).
- **found while fixing:** the two coach swap cards named the target by their own lookup, which could differ from
  the write's. New `SwapService.targetRow` is the one lookup for the write and both cards
  (`test/ai_coach/coach_swap_card_target_name_test.dart`, red before the fix).

## Finding 2 - P3 - test coverage
- **claim:** the swap sheet's outgoing-row removal in the non-matching bucket and the template search over both
  non-matching buckets had no test; one test name said "apostrophe" and exercised case and spacing.
- **verification:** each named mutation applied and run.
- **status:** accepted - fixed: three tests, each red under its mutation; the test renamed.

## Finding 3 - P3 - records
- **claim:** `docs/naming_conventions.md` said the picker's added fields are never written to Hive; a template
  saved from such a row stores the whole map.
- **verification:** `template_builder_screen.dart` `onSelect` adds the map; `upsertTemplate` puts it.
- **status:** accepted - the sentence corrected (nothing reads the two fields from a template; the cloud push
  picks named fields).

## Finding 4 - P3 - SoT registry
- **claim:** `custom_exercises_mutations` declares a complete reader manifest without `picker_rows.dart` or
  `SwapService.ownCustomRow`.
- **verification:** `grep -n "picker_rows\|ownCustomRow" docs/sot_registry.yaml`.
- **status:** accepted - both readers added; the two moved line ranges re-pointed.

## Finding 5 - P3 - performance
- **claim:** greying re-normalised every taken name for every row; the template search re-arranged the library on
  every keystroke.
- **verification:** timed in a throwaway test on the bundled 872 rows, 8 taken names, build PC: greying 29 ms per
  redraw (old set lookup 0.9 ms); `arrange` 22 ms per call.
- **status:** accepted - fixed. `PickerRows.takenMatcher` prepares the names once (4.2 ms on the same PC); the
  template search arranges once per sheet and again after the create sheet. Not measured on a phone. The swap
  sheet still builds every row's widget on each keystroke, as it already did for a full-gym profile.

## Also fixed in this pass (from the reviewer's "Declined to judge")
- The mid-workout picker's category chip narrowed a typed search, so the new refusal copy "Search its name to
  add it" could come up empty. A typed search now reads every category, as the swap sheet does.
- The 8 info lints in `picker_rows.dart` (private typedef in a public API).

## Rulings on the rest of "Declined to judge"
- D1, D6, D8 and the unchanged "Applied" pill: recorded decisions, nothing shown wrong.
- `identical()` for the coach list's ticked row has no test for a built-in and an own row sharing an id. Their id
  formats differ, so no stored data reaches it. No change.
- `partial_errors`: six dispatcher paths write it and no widget reads it. Older than this branch and not part of
  this change; raised with the founder as its own task.
- The OI-403 injury-tag defect stays open on the board.

## Verification after the fixes
Every test file touching the changed areas (68 files): 862 passed, 1 skipped, 2 failed. One failure was this
pass's own new test (it stored its row after the sheet had opened; fixed, and its mutation re-run red). The other
was a 5 s wait in `swap_confirm_sheet_test.dart` that ran out in the full run; that file passes on its own with
the corrected template test (23/23). Production code did not change after the 68-file run. 14 mutations, all RED.
CI on the pushed head is the full-suite check.

## Lenses the reviewer found clean
Writer/reader (planner judges the row the write uses), removed refusal and name exception (no
`equipment_unavailable` left in code or tests), no other hand-pick list, plan engine (doc comments only),
secrets / unawaited / function invokes (no added lines), stored-row safety of `arrange`, confirm and snackbar
outcomes, Review Focus 1-7.

## Tuning entry
- **2026-11-29** - blast-radius platform - 5 findings; 0 false_alarm; tuning: none.
