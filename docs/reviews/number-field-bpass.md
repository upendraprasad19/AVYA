---
reviewed_at: 2026-12-14T19:57:44+05:30
staged_against: 480521ad27d1
branch: number-field
blast_radius: account
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink]
findings_count: 6
verdict: accepted
verdict_note: 0 P0/P1; three P2 test holes and one nit fixed in this PR, each re-proven by the reviewer's own mutant; one doc nit fixed; one false alarm
---

# B-pass: the shared number field and the water target typing fix (PR 518, plan 3a-0)

This is a context-blind review of `git diff origin/main...HEAD` at
`480521ad2`, with CI green on that head. The reviewer ran 15 mutants in a
`git archive` copy and never touched the worktree.

## Finding 1 (P2, guard_without_its_mirror): the water range edges were unpinned
- **file:line:** `lib/features/home/widgets/water_quick_sheet.dart` (`_typedInRange`)
- **claim:** changing `>=` to `>` (floor 2500) or `<=` to `<` (ceiling 4000)
  left every test green.
- **fix:** `water_target_typing_test.dart` now has "the range edges: 2500 and
  4000 save, 2499 and 4001 do not", which checks SAVE and the range-line colour.
  The M5 and M6 mutants each turn 1 test red.
- **status:** fixed

## Finding 2 (P2, guard_without_its_mirror): the `last` / Next closure was untested
- **file:line:** `lib/shared/widgets/wardroom/ward_number_input.dart` (`_editingComplete`)
- **claim:**
  - If `last` is disabled, Done calls `nextFocus()`. Focus then wraps to the
    first field, and the old test (`bNode.hasFocus == false`) could not tell
    the difference.
  - The `nextFocus()` branch never ran, because the Next test passed no
    `onEditingComplete`.
- **fix:**
  - The Done test also asserts that the first field did not take focus.
  - A new case passes a caller `onEditingComplete` to both fields. It asserts
    that the callback runs, that Next moves focus to the second field, and
    that Done leaves no field focused.
  - M8 turns 2 tests red and M14 turns 1 red.
- **status:** fixed

## Finding 3 (P2, guard_without_its_mirror): the old-value rule was pinned on the decimal side only
- **file:line:** `lib/core/utils/number_input.dart` (`numberInputAccepts`, the `intLimit` line)
- **claim:** removing the old-value allowance for whole digits left every
  test green.
- **fix:** a new case, "a prefilled 12345 in a 4-digit field stays editable
  (the int side)", edits to 1234 and 12346 and refuses a new sixth digit. M1
  turns 1 test red.
- **status:** fixed

## Finding 4 (nit): the caller's `onEditingComplete` and the widget's own focus move both run
- No caller moves focus today. The field's doc comment and the class comment
  now say that the callback runs first, that the widget then moves focus, and
  that a callback must never move focus itself.
- **status:** fixed (documented)

## Finding 5 (nit): `_focusedAtDown` can be stale on a tap that has no pointer (accessibility)
- The worst case is one extra or one missing select-all. It is never a text
  change.
- **status:** false_alarm

## Finding 6 (nit): removing "follow the typed value" (`_selectedMl`) survived
- That line is the stepper fallback after the field is cleared.
- **fix:** a new case, "cleared after an in-range value: + steps from that
  value". M13 turns 1 test red.
- **status:** fixed

## Checked clean (reviewer)
- SoT cites for `water_quick_sheet.dart` were shifted by +1 because of the
  new import. No other cite moved.
- The SDK claims hold in Flutter 3.41.4:
  - `selectAllOnFocus` is skipped on internal focus changes.
  - `onTap` runs after the caret is placed.
  - A set `onEditingComplete` suppresses the SDK's default Next / Done.
- The formatter and parser behave as claimed. Mutants M2, M3, M4, M7, M9, M10,
  M11, M12 and M15 all went red.
- `WardNumberInput` has one caller, so the blast radius matches.
- No secrets were found, and no unawaited futures were added.

## Founder triage notes
None needed.

## Tuning entry
- **2026-12-14** - blast-radius account - 6 findings; 1 false_alarm; tuning: a "Done unfocuses" assertion on the LAST field is vacuous when the mutant wraps focus to the FIRST field, so assert that no field holds focus; and a guard that is only reached when a caller passes a callback needs a test that passes one.
