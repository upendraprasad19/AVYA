---
reviewed_at: 2026-12-07T07:35:00+05:30
staged_against: oi-623-coach-saved-foods (PR 463, head ac94e984f; CI green on that head) vs main
blast_radius: platform
reviewer: two fresh-context Sonnet seats (1: the server code, `_shared/saved_foods.ts` and `_shared/tools/nutrition/suggestMeal.ts`; 2: the new tests, the two fixtures, the registry rows, the docs and the process)
lens_set: [writer_reader_drift, guard_without_its_mirror, secrets_in_tree, unawaited_no_error_sink, test_passes_for_wrong_reason, blast_radius_mismatch]
findings_count: 17
verdict: accepted
verdict_note: no P0; one P1 (seat 2, a corrupted registry block, repaired); every P2 folded; the P3s folded or accepted with a stated reason in the diagnose doc (dd4ebc)
---

# Code Review (B-pass) - the Coach's suggestMeal offers the user's own saved foods (OI-623)

Two seats on the committed head `7c2c51d12` (merged with main as `ac94e984f`), after CI was green on it. Both reports were treated as data; each claim was checked against the code before a fix.

## Seat 1 (server code), 7 findings
- **P2:** a hidden filler (U+3164, U+115F, U+1160, U+FFA0, variation selectors) inside an animal word defeated `ownNameAllowed`; the rules now read the name without them (folded, mutated red).
- **P3:** a saved name reaches the model unfenced (accepted: the user's own words, 64 characters, a JSON field, the note says data); the carbs cap and the calorie ceiling compare the rounded serving value (accepted: the number the app shows); near-duplicate saved names filled the top five (folded: once by match key); a wording slip ("your" for "the user's", folded); an unknown protein with no target ranks below every library row (accepted: the plan's "never a hit" rule); a thrown error is delayed by up to 1.5 s by the awaited read (accepted: bounded, no leak).
- Verified clean: the library-only answer is byte for byte the one before the change (4 diets x 4 targets x cuisine x switch, bad=0); step 7's `loadSavedFoodCandidates` is unchanged; no timer or rejection leak; no uuid reaches the answer; weird values (strings, NaN, huge, negative) are rejected or unknown.

## Seat 2 (tests, fixtures, registry, docs), 10 findings
- **P1:** `docs/sot_registry.yaml` was corrupted by the commit's own insertion (the new reader sat inside the `saved_food_item.dart` reader's block; no gate saw it). Repaired, and the block read against the commit.
- **P2:** 17 mutants survived the new tests (own-first on a tie, the shown name, the unknown-carbs count, the note's words, the density value, the empty description, the missing serving, an ml own food, the candidate count, the unknown order, a missing `user_id`, a 0.4 kcal serving, the inclusive cap, `startsWith`, a failed read beside an empty library, a plain lower-case dedupe, the `>` hit rule); all red now. "Byte-identical" had been proven only new against new: a golden recorded from `7c2c51d12^` is replayed (6 cases).
- **P2 (process):** the diagnose doc cited a plan-review record that did not exist yet (written with this fold).
- **P3:** promised tests missing (a source pin, "Egg Plant Curry"), folded; the fixture note named the wrong test file, the third registry row's wording and the CLAUDE.md "dropped" claim were too broad, folded.
- Verified clean: all 11 serving rows re-derived by hand and in JS against `customFoodStdFields`; test counts; registry ranges; OI-623 moved intact, OI-639 filled; the registry test passes.

## Founder triage notes
none (no founder decision needed; the `ai-proxy` deploy and the device check stay founder-owned).

## Tuning entry
- **2026-12-07** - blast-radius platform - 17 findings; 0 false_alarm; tuning: none to the skill; two traps recorded: (1) a registry insertion is verified by READING the block (no gate sees a field landing in the wrong list item), and (2) a brief must never tell a reviewer to restore mutants with `git checkout --` in the shared worktree (it wiped uncommitted fixes; bug class 2.129): reviewers mutate a `git archive` copy.
