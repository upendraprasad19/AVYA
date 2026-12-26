---
reviewed_at: 2026-12-05T08:18:36+05:30
staged_against: custom-food-logged-values (PR 431, head 1dddecf7b) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (A: every writer, copier and restorer of a logged entry, the guards and their mirrors, the extraction of the Edit Macros sheet; B: the tests, the ground truth of every doc claim, the switch, the UI and the process)
lens_set: [writer_reader_drift, guard_without_its_mirror, function_exception_swallow, unawaited_no_error_sink, blast_radius_mismatch, source_grep_test_blindness]
findings_count: 13
verdict: accepted
verdict_note: no P0, no P1; four P2 and nine P3; every code, test or doc defect folded in the same batch with its own mutant or pin, the rest are stated limits recorded in the diagnose doc; findings_count is seat A's 5 plus seat B's 8
---

# Code Review (B-pass) - a logged meal entry remembers which values were unknown (programme step 6d-i, OI-587)

One round of two seats on `1dddecf7b` (CI green on that head). Client only: no migration, no Edge Function change.

## Seat A (copiers, guards, extraction)

- **A1 P3 false doc claim** (nested CLAUDE.md rows, diagnose): said the client payload already carries the key and only `toLocalEntries` drops it. `NslotEngine.buildPayload` builds each entry and item from a fixed key set and `_localItem` / `toLocalEntries` rebuild without it, so the key is carried in NEITHER direction (the RPC would store it, migration 181). Fix: reworded in the two nested CLAUDE.md rows, the registry reader note, the diagnose doc, OI-587. fixed.
- **A2 P3 mirror** (`sync_nutrition.dart` legacy restore merge, kill-switch path): `mergedRow` is the cloud row plus the union items, so a local item that says unknown survives while the entry key is lost. Fix: the pure `nutritionMergedSlotRow` derives the entry key from the union items; 2 behavioral tests; mutant F1 (no derivation) red. fixed.
- **A3 P3** (`logFood` vs `customFoodValueKnown`): a row with a per-100 g null and a numeric `_std` is "known" for 6a and logged as 0 unmarked. `customFoodStdFields` derives each `*_std` from the per-100 g value (null exactly when it is null), so no writer or restore of a writer's row produces that shape (a hand-edited cloud row only). verified_clean.
- **A4 P3 design limit** (`typedFields` / `editMacrosSavePlan`): a field cleared to blank, and a retyped identical text, are no statement; the old sheet turned a blank into 0. This is the recorded plan decision (an unchanged text is never a statement, because the prefill rounds). Fix: both behaviors are now PINNED by a widget test and recorded as impact item 7 in the diagnose doc (the founder may prefer "blank on a mixed field means 0"). verified_clean.
- **A5 P3 silent refusal** (`edit_macros_sheet.dart` owner guard): the sheet popped with no message while the Move sheet says "That meal changed. Open it again." Fix: same words through the root messenger captured before the pop, plus an `edit_macros_owner_changed` event; mutant F2 (no message) red. fixed.

## Seat B (tests, ground truth, switch, UI, process)

- **B1 P2 false doc claim**: the same as A1, found independently in five places (two nested rows, registry note, diagnose, OI-587 REMAINING list, which also lacked `buildPayload`). fixed with A1.
- **B2 P2 test gap**: no widget test saved through the RETAG route, so deleting `statedFields` there, or sending an untouched protein, carbs or fat as 0 in its hand-built map, stayed green. Fix: a retag test (untouched fractional 12.6 / 8.4 / 3.6 stay 13 / 8 / 4 with all three marked; a typed protein clears only itself); mutants W10 (stated dropped), W11, W12, W13 (each field always sent): red. fixed.
- **B3 P2 test gap**: carbs and fat omit-untouched had no writer-level test (the F group covered protein only). Fix: `updateFoodLog` with fractional 8.4 / 3.6; mutants B21, B22 red. fixed.
- **B4 P2 UI** (the hint is the only sign in a blank unknown field): five fields in one row leave about 40 px of text width at 360 px, and "unknown" (DM Sans 12 px) is 50.4 px (4.201 em, measured from the font file's advances), so it was cut. Fix: two rows (3 + 2), side padding 10 to 6 (at 320 px and text scale 1.3 the hint needs 65.5 px and the box was 62.7), and a test that measures the rendered hint at 0.6 and 0.78 over the 1 em test font (the same advance); mutants W14 (five columns) and W15 (padding 10) red. fixed.
- **B5 P3 overclaim**: the switch doc and the naming row said a stored marker is kept by "every copier"; a saved-meal or recent relog creates a NEW entry through `logMeal`, so the engaged switch strips it. Fix: docs reworded; the behavior is pinned by a test (G3). fixed.
- **B6 P3 registry ranges**: `splitMealRows` 1787 (blank line; 1788 agrees with `nutrition_item_move`), `relogItem` 389-417 (ends 411). Fix: corrected; the other 54 cites recomputed from the final tree by the shift script with no cite inside a hunk. fixed.
- **B7 P3 small mutants**: the unreadable-box polarity of the switch getter and the order of `_applyStatedFields` after the items union had no test. Fix: both tested (B24, B23 red). fixed.
- **B8 P3 nits**: the owner refusal is silent (= A5, fixed); OI-587 "Done when" said "shows protein as unknown on its card" while the card shows 0 by design (reworded to the Edit Macros sheet); the `updateFoodLog` doc ran two paragraphs together (separated). The caption says "leaves it out" while the 6a log-tap notice says "count as 0": both true, and the Wardroom CLAUDE.md has no copy-voice section to judge against. fixed (three), verified_clean (caption).

Mutation proof after the folds: 51 mutants in total (39 in the first run, two real survivors closed before it was believed, and 12 for these findings), all red; every file restored and hash-checked.

## Founder triage notes
None yet.

## Tuning entry
- **2026-12-05** - blast-radius platform - 13 findings; 0 false_alarm; tuning: none to the skill; a test that removes the guard under test must give the unguarded path a VICTIM (the other account's box needed a row with the same key, or the write found nothing and the guard looked unneeded), and a width claim about the real font is measured from the font file, never from the test font.
