---
reviewed_at: 2026-12-06T09:55:00+05:30
staged_against: ml-food-share-part2 (PR 442, build commit 095dae2f0, CI green on that head) vs main
blast_radius: platform
reviewer: four fresh-context Sonnet seats (A: server code; B: the app side and the tests as guards; C: records, registry, docs and gates; D: whole-branch live behaviour and deploy order), read-only, mutants only on scratchpad copies; the migration itself was reviewed by the separate SQL B-pass docs/reviews/food-database-weight-unit-sql-bpass.md
lens_set: [writer_reader_drift, guard_without_its_mirror, blast_radius_mismatch, test_passes_for_wrong_reason, source_grep_test_blindness]
findings_count: 17
verdict: accepted
verdict_note: no P0 and no P1; 17 distinct findings (20 reported, several by two or three seats), 16 folded in the fold commit and 1 accepted with a reason; no false alarm; every claim was checked by the author against the file or by a mutant before anything changed
---

# Code Review (B-pass) - the one unit rule, suggestMeal serving_unit, the promotion copy (programme step 6e part 2b, OI-590)

Scope: the build commit `095dae2f0` on top of the applied migration 202: `_shared/serving_unit.ts` `servingUnitOf` and the app's `customFoodServingUnit` as the one rule per side, `suggestMeal` (both handlers) carrying `serving_unit` and one note, `promoteFoods` copying the unit, the coach-one-rule row, the registry, the ledger and the nested docs. The Edge Function deploys are not part of the review (each is the founder's own go).

## Findings

1. **P2, test_passes_for_wrong_reason (seat A).** All 14 `suggestMeal` tests seeded a profile row, so moving the note push inside `if (stored !== null)` stayed green while a failed profile read lost the ml note (verified with the mutant and a probe). Fixed: two default-handler cases (profile read failing; a meal type with a keto cap). The corrected mutant reddens one test.
2. **P2, guard_without_its_mirror (seat B).** `saved_foods.ts` had no runtime guard for the unit rule and no import pin: a `.toLowerCase()` spelling hid from the grep (mutant: 44 green). Fixed: every fixture row also runs through `candidateFromRow`, and a test says the three server readers import and call `servingUnitOf`. Mutants red.
3. **P2, guard_without_its_mirror (seat B).** The app consumers (`isLiquidFood`, `freePickItem`) had no test with junk units and the Dart pin was spelling-bound. Fixed: every fixture row runs through both consumers, and the Dart pin is a whole-text match for both operand orders, a cast, `?.toString()` and a split line. Mutants red.
4. **P3 (seats A, B, D).** The server source pin missed the bracket spelling, a cast and a non-null assertion. Fixed (wider pattern, mutant shapes listed in the test).
5. **P3 (seat A).** The note's meaning was pinned only by `includes`. Fixed: the exact string; the reworded mutant reddens.
6. **P3 (seat A).** A failed copy of an ml food counts nowhere (the column gone after a rollback of migration 202). Accepted behaviour (the loop logs and continues, a gram food is unaffected, plan 6.3 orders the rollback); the missing test is added (`{promoted: 0, skipped: 0}`, never marked approved).
7. **P3 (seat B).** The fixture had no row separating `startsWith("ml")`. Fixed: four rows (`"ml "`, `"mls"`, `"millilitre"`, `"mL"`); the mutant reddens.
8. **P3 (seat D).** Plan 6.3 called the deploy order not load-bearing; with promote v25 alone live an ml food would be copied with its unit while ai-proxy v133 still reads it as grams. Fixed: `ai-proxy` first, then `promote-community-item` (plan, OI-590, ledger, memory).
9. **P3 (seat D).** Stale "verbatim" wording about the legacy handler (a kill-switch row, a test title). Fixed.
10. **P3 (seat C).** The `diet_serving_view` registry range started at an import line. Fixed (20-56).
11. **P3 (seat C).** Ledger C9 still said the test pins ml not promotable. Fixed.
12. **P3 (seats B, C).** The e6b1f4 diagnose doc front matter and one deploy sentence stated part 1 facts (and one claimed an ml food would be copied without its unit, false while v24 is live). Fixed, with a part 2 tier row.
13. **P3 (seat C).** OI-590's "What" paragraph read as current. Fixed.
14. **P3 (seat C).** PR 442 carried the part 2a title. Fixed (retitled).
15. **P3 (seat C).** OI-599 cited `suggestMeal.ts` lines this commit shifted. Fixed (re-cited).
16. **P3 (seat C).** No bug-class entry for the one-rule-per-side pattern. Fixed (2.189 second instance).
17. **P3 (seat B).** The pins' comment stripper is fooled by a `//` inside a string. Accepted: every `/*` and `//` in the scanned trees was checked by seat B (no hit today, a test file only); the runtime guards above are what see a hidden spelling.

## Checked and clean
- `servingUnitOf` and `customFoodServingUnit` agree on all 16 fixture rows; both tests loop the fixture and assert at least ten rows.
- Only `suggestMeal` and `promoteFoods` touch `food_database` among the Edge Functions; no client reads the tool result (an extra key breaks nothing); the added bytes per answer are about 100.
- The note is pushed from the final top picks only (never on an early return, an excluded row, or a row outside the top five).
- A gram food's insert is byte-identical to the pre-202 insert (key set pinned), so a rollback of the column cannot break it.
- Live state read by SELECT: the column exists, 145 ml rows of 1431, no other value; live `get-community-review-items` v14 selects `weight_unit`; live `promote-community-item` is v24 and `ai-proxy` v133.
- All read-only gates passed; the context-artifact budget is inside its band.

## Founder triage notes
Folded; nothing outstanding in the code. The deploys of `ai-proxy` (v133 to v134) and then `promote-community-item` (v24 to v25) each need the founder's own go.

## Tuning entry

- **2026-12-06** - blast-radius platform - 17 findings (16 folded, 1 accepted with a reason), 0 false_alarm; tuning: a source pin on a unit rule is defeated by an alias or a `.toLowerCase()`, so give EVERY consumer a runtime test that feeds it the shared fixture's junk rows (the pin then only guards the spelling of the revert), and when a note is pushed after a profile-dependent branch, test it with that branch failing; a mutant script must remove the ORIGINAL line before it inserts the moved one.
