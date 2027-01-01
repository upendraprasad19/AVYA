---
reviewed_at: 2026-12-15T00:18:48+05:30
staged_against: 469200ad5
branch: number-field-3b
blast_radius: platform
reviewer: claude-sonnet-via-skill (context-blind adversarial B-pass, self-initiated, §4.3)
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, function_exception_swallow]
findings_count: 4
verdict: accepted
verdict_note: 0 P0/P1; both P2 fixed in this PR and mutation-proven; nit 1 fixed; nit 2 accepted (the validator blocks it)
---

# B-pass: one shared number field in nutrition and sleep (PR 524, number-field 3b)

This was a context-blind review of `git diff origin/main...HEAD` at `469200ad5`, with CI green on that head. The reviewer ran 14 mutants in an archive copy and never touched the worktree. All 14 turned red.

The reviewer checked these and found them clean:
- The portion sheet's in-range, edited and stepper paths: no stranding, and nothing out of range gets through.
- Every `typedFields` caller.
- Comma handling: every typed save path goes through the formatter.
- The locked custom food fields.
- The scan editor's `.round()`.
- The sleep bounds.
- Every shifted SoT anchor.

## Finding 1 (P2, guard_without_its_mirror): a legacy negative stored total was zeroed by an unrelated save
- **file:line:** `lib/features/nutrition/widgets/edit_macros_sheet.dart` (`editMacrosSavePlan`)
- **claim:** The sheet prefills a stored `-5` as `-5`, and `parseNumberInput` reads that as null, which saves 0. So a save that changed only calories rewrote the field.
- **fix:** A field whose text still equals its prefill sends the prefill's own value (`double.tryParse`, as before). A changed field is parsed with `parseNumberInput`.
- **test:** `test/contracts/nutrition_number_fields_test.dart`, 'an untouched field keeps its prefill value'.
- **mutation:** Removing the untouched branch turns 1 test red.
- **status:** fixed

## Finding 2 (P2, writer_reader_drift): `statedByWholeNumber` and the AI card's Save parsed differently
- **file:line:** `lib/core/services/logged_unknown_rules.dart` (`statedByWholeNumber`), `lib/features/nutrition/widgets/ai_breakdown_card.dart` (Save)
- **claim:** `statedByWholeNumber` used `int.tryParse`, but Save used `parseNumberInput(...)?.round()`. So `3.5` was not a statement, yet Save stored 4.
- **fix:** Both now use one function, `wholeNumberOf` (`parseNumberInput`, rounded). `3.5` is a statement and stores 4. A sign or a word is neither a statement nor a value.
- **test:** `test/contracts/saved_food_item_rules_test.dart` (the rewritten statement cases).
- **mutation:** `statedByWholeNumber` back on `int.tryParse` turns 1 test red. `wholeNumberOf` as `int.tryParse` turns 1 test red.
- **status:** fixed

## Nit 1: the sleep sheet's State class had a public name
- **status:** fixed (renamed `_ManualSleepSheetState`)

## Nit 2: the custom food value fields take 6 integer digits; the validator caps at 100000
- **status:** accepted (`999999` can be typed, but the Save validator refuses it, so nothing out of range is saved)

## Founder triage notes
Self-triaged under the founder's standing authorisation. Nothing needs a founder decision.

## Tuning entry
- **2026-12-15** - blast-radius platform - 4 findings; 0 false_alarm; tuning: none (when a parser moves to a stricter one, the prefill of an UNTOUCHED field must still round-trip, so check every field that is saved whole and not only the edited one).
