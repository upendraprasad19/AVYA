---
reviewed_at: 2026-12-24T14:33:00+05:30
staged_against: dc7c2aa9f (PR 637, diff b8a793291..dc7c2aa9f; CI green on that head)
blast_radius: account
reviewer: claude-opus-via-agent
lens_set: [writer_reader_drift, guard_without_its_mirror, unawaited_no_error_sink, blast_radius_mismatch, missing_input, asserted_fixture_value]
findings_count: 11
verdict: accepted
verdict_note: accepted by the author under the founder's delegation, every finding terminal
---

# Code Review: meals by day, and LOG AGAIN TODAY (PR 637)

Counts: P0 0, P1 0, P2 5, P3 6. The seat worked in its own copy (`git archive`): the six new test files 65 green, own probes for every finding, 18 mutants. Each finding marked "fixed" had its test red on dc7c2aa9f first.

## Finding 1 - P2 - missing_input (a screen reader cannot pick a day)
- **file:line:** lib/features/nutrition/widgets/meal_day_picker_sheet.dart:159
- **claim:** `Semantics(button: true, excludeSemantics: true)` drops the InkWell's tap action and carries none of its own: 31 buttons without an action. The trap is named in food_type_tag.dart and week_selector.dart.
- **verification:** semantics dump: `btn=true tap=false` for every day.
- **suggested-fix:** `onTap` on the Semantics.
- **status:** fixed. Test "a screen reader can pick a day, knows the shown one, and cannot pick a day that is off".

## Finding 2 - P2 - writer_reader_drift (the title reads out what is beside it)
- **file:line:** lib/features/nutrition/widgets/meals_by_day_section.dart:90; past_meal_card.dart:40
- **claim:** header and live region without `container: true`: today it also announced the logged meals, on a past day the empty meals.
- **verification:** semantics dump: one node `TODAY'S MEALS|LUNCH|· 10:30 AM|613 kcal`.
- **suggested-fix:** a container for the title and for the empty card.
- **status:** fixed, both. Test "a screen reader hears the title alone, and each empty meal by its own name".

## Finding 3 - P2 - guard_without_its_mirror (saved, but no bar and no UNDO)
- **file:line:** lib/features/nutrition/widgets/meals_by_day_section.dart:212
- **claim:** `|| !mounted` drops the result when the section was scrolled away during the write, although everything after it was captured before the await for that very case.
- **verification:** gated write, list scrolled: `bar: 0 undo: 0`.
- **suggested-fix:** drop the `mounted` term.
- **status:** fixed. Test "scrolled away while it is saved: still said, still undone".

## Finding 4 - P2 - guard_without_its_mirror (an undone meal comes back after a lost answer)
- **file:line:** lib/core/services/sync/nutrition_slot_engine.dart, `_pushSlot`
- **claim:** the server stored the put, the answer was lost, the user takes the meal back: the ledger does not know the entry, so the merge takes it for another device's.
- **verification:** two-device harness: 400 kcal back on both; the same for an ordinary log and delete, so older than this change. Run again by the author, same numbers.
- **suggested-fix:** none small; remember sent entries before the RPC.
- **status:** filed as OI-740 (sync engine, tier L, its own plan).

## Finding 5 - P2 - asserted_fixture_value (regressions no test noticed)
- **file:line:** nutrition_write_service.dart:2350-2405 and the readers
- **claim:** 16 mutants stayed green; the ones that matter: LOG AGAIN or UNDO never syncs, a failed write reported as added, a failed undo reported as removed, the total row summing the foods.
- **verification:** each run against the seven test files.
- **suggested-fix:** tests for A, B, C, D, G; F and H are cheap.
- **status:** fixed. New tests for all of them; 23 of 25 mutants red. The two green ones (no watch of the restore tick in the two readers) are equivalent: `dailyNutritionProvider`, which both watch, follows the tick through the targets.

## Finding 6 - P3 - guard_without_its_mirror (bars can still queue)
- **claim:** the own bar was remembered in the State; scrolling away and back forgets it.
- **status:** fixed. It is kept with the messenger. Test "also after the section was scrolled away and back, no bar waits behind another".

## Finding 7 - P3 - guard_without_its_mirror (a failure waits behind the success bar)
- **status:** fixed. One method shows both. Test "a failure right after a success is seen at once".

## Finding 8 - P3 - missing_input (UNDO leaves a food that was moved out of the copy)
- **claim:** `moveMealItem` gives the moved food its own `entry_id`; UNDO then removes the rest only.
- **status:** accepted, written at `undoRelog`: within ten seconds the user has made a new entry of it by hand, and it can be deleted like any other.

## Finding 9 - P3 - writer_reader_drift (the first day ignores a meal without a type)
- **file:line:** lib/features/nutrition/services/past_meals.dart:115
- **claim:** `firstMealDay` skips such a row, this section shows it under snacks, so its day could not be reached.
- **status:** fixed. Test "a meal with no meal type starts the calendar too: its day shows it".

## Finding 10 - P3 - missing_input (an item that holds only `food_name`)
- **claim:** it would be copied with an empty name.
- **status:** no change. No writer stores such an item: `toLocalEntries` maps `food_name` to `name`, the old restore merge writes both keys.

## Finding 11 - P3 - blast_radius (cost with 10,000 rows)
- **claim:** 63 ms for the days, 28 to 63 ms for one past day (debug mode, desktop), when the day's food changes, not on every rebuild.
- **status:** no change; the same walk the day total makes twice already. Not measured on a phone.

## Checked and found right
LOG AGAIN during a pull of the same slot from another device (both end at the same total); a closed box; the account changing while the calendar is open; the bar of a deleted meal; 320 dp at text scale 1.3; the copied row against every reader of the sync; midnight; UNDO after an account change (entry ids are unique).

## Founder triage notes
Triage by the author under the founder's delegation: 7 fixed (1, 2, 3, 5, 6, 7, 9), 1 filed as OI-740 (4), 1 accepted (8), 2 no change (10, 11).

## Tuning entry
- **2026-12-24** - blast-radius account - 11 findings; 0 false_alarm; tuning: none in the lenses. The two screen-reader findings came from a semantics dump, which the author's 42 mutants and the browser check could not show: a new tappable widget with `excludeSemantics`, or a `header` or `liveRegion` without `container`, needs a test that reads the semantics node.
