---
reviewed_at: 2026-12-18T10:35:06+05:30
staged_against: e0d3db5ea
blast_radius: platform
verdict: accepted
verdict_note: accepted by the author seat 2026-12-18 after all four findings were fixed on the fix commit and the seven surviving mutants were re-run red; CI green required before the merge
reviewer: independent B-pass (fresh agent), lenses 1, 3, 6, 13
---

# B-pass review of PR 564 (commit e0d3db5ea), OI-699 step 2

Ran: targeted Deno files suggestMeal_app_diet_filter_test.ts and suggestMeal_test.ts (61 passed at the head), 17 mutants in a /tmp clone, `TZ=Asia/Kolkata flutter test test/contracts/coach_one_rule_registry_test.dart` (32 passed), `deno check` of suggestMeal.ts (clean). The worktree was not touched.

Mechanism verified: the only library call site of `veganRowAllowed` on the app-rule path was `suggestMeal.ts:516` (now `&& !appFilter`); `ownNameAllowed` (`:337`) still calls it; the kill-switch path still calls it. `appFilter` is read once per call (`:425`). The failed-profile path (`stored === null`, type vegan) goes through the same line, so it loses the name check too; this is tested. The bundled asset (1,444 rows) has 0 vegan-tagged rows the name check rejects (my own scan with the three regexes); the migration 212 corrected five. Registry line shifts are right: `285-614` to `286-617` (hunks +1 at the header comment, +2 at the call site), `205-614` to `205-617` twice; 1-9999 ranges unaffected. No tool note or description promises a name-level vegan check (the only `dairy|honey` words in the tool's text are code comments; `captain_manual.ts:497` is the model's own instruction about what a vegan eats, not a claim about the filter).

## Finding 1 - P2 - mutation_survivor (rule 21, lens 6 "Fallback-masks-the-mutant")
- **file:line:** supabase/functions/_shared/tools/__tests__/suggestMeal_app_diet_filter_test.ts:119-141 and :223-247
- **claim:** the removal is pinned only on the plain Balanced vegan request with no exclude, no cuisine, no mealType. Re-adding the name check for a vegan under any other argument shape still passes all 61 tests.
- **verification:** in a clone, replaced `if (type === "vegan" && !appFilter) rows` with `if (type === "vegan" && (!appFilter || X)) rows` for X = `strategy === "keto"`, `strategy === "low_carb"`, `strategy !== "balanced"`, `args.cuisine === "indian"`, `args.mealType !== undefined`, `args.remainingKcal < 300`, and a non-empty `excludeIngredients`: ALL SEVEN SURVIVED (61 passed). Killed: `strategy === "balanced"`, `|| stored === null`, `|| args.isVeg === true`, port skipped when `stored !== null`, `ownNameAllowed` vegan branch without the name check, a name check inside the eggetarian/pescatarian branch for vegan-tagged rows. The golden holds 10 vegan Keto and Low carb cases (`diet: vegan`, strategies keto and low_carb, 5 each) and the golden has two vegan-tagged rows the check rejects (Honey Oats, Pav Bhaji), but the narrowed `sameRule` now excludes every vegan case and the new block only runs for `c.strategy === "balanced"`, so those 10 are asserted by nothing except the count `differsByDefault >= 20`. (They were never pinned equal before either; the change makes them the one hole, because they are the cases the removal moves.)
- **suggested-fix:** run the new block for every vegan golden case (strategy-agnostic): the same three assertions (never fewer candidates; every new pick is a vegan-tagged row that `passesFoodType` accepts and the name check hides), dropping the `balanced` condition; plus one hand test with a name-denied vegan-tagged row under `{ strategy keto/low_carb, cuisine indian, excludeIngredients, mealType }`.
- **status:** fixed (a hand test runs a vegan-tagged, name-denied row under Balanced, Low carb, Keto, cuisine, meal type, a small budget, an excluded ingredient, a protein ask, isVeg and a combination: offered on the new path, hidden with the switch; all seven of the seat's mutants and two more, a protein ask and isVeg, are red now. The golden block stays on the Balanced vegan cases: for Low carb and Keto the answers also move because the per-food cap is gone, so 'every new pick was hidden by the name check' is not true of them)

## Finding 2 - P3 - skip_hole
- **file:line:** suggestMeal_app_diet_filter_test.ts:130-133
- **claim:** `if (before.has(p.name) || saved.has(p.name)) continue;` skips by NAME, so a new LIBRARY pick that shares a name with a saved food of the case is never judged (the own pick and a library pick of one name are distinguishable by `p.own`). `veganDiffers >= 1` is satisfied by the plain case alone, so it does not guard this.
- **verification:** read; the golden's saved foods do not share names with its library today, so no mutant reddens; the hole is latent only.
- **suggested-fix:** skip on `p.own === true` instead of `saved.has(p.name)`.
- **status:** fixed (the golden block skips a pick by its own flag, not by a saved food's name)

## Finding 3 - P3 - stale_record_text
- **file:line:** docs/audit/open_issues.md OI-699 "What" paragraph (the sentence "so `suggestMeal` keeps its own name check for a vegan ... That name check is the one place where the coach still judges a library food's type by a rule the app does not have (registry row `tool:suggestMeal`, this OI)")
- **claim:** still written in the present tense and still points at a registry row that this commit removes (`docs/architecture/coach-one-rule.md`, the `OI-699` row). Only the Step 2 paragraph below it is current. The "Done when (2)" text is corrected by the Step 2 note, but the "What" paragraph is not. Also `test/contracts/server_diet_filter_parity_test.dart:299` still says the vegan count 638 is "the number the coach's own name check gave" (true as history, false as a statement of what the coach does now).
- **verification:** `grep -n "keeps its own name check" docs/audit/open_issues.md`; read test line 299.
- **suggested-fix:** prefix the sentence with "Before step 2:" or past-tense it; reword the test comment.
- **status:** fixed (OI-699's What paragraph carries a dated note that the check left the library path and the registry row is removed; the comment in server_diet_filter_parity_test.dart says the same)

## Finding 4 - P3 - behavior_note (not a defect, record it)
- **file:line:** supabase/functions/_shared/tools/nutrition/suggestMeal.ts:512-520 and :355 area (`ownKeys`, `matchKey`)
- **claim:** a saved food held back by `ownNameAllowed` is not in `ownKeys` (built from the ALLOWED own picks only), so a vegan-tagged library row of the same name is offered; the model can then say a library "Honey Oat Bar" suits the vegan while the user's own saved "Honey Oat Bar" was judged not to. The test comment says "a held-back saved food does not hide a same-named library row" but no test in the new block proves it (the saved-food loop uses a library with no row of that name). This is the same as before for rows the check let through; it is now reachable for the name-denied rows.
- **verification:** read `:520-545` and the test at suggestMeal_app_diet_filter_test.ts:238-246; no assertion covers the same-name pair.
- **suggested-fix:** add the pair to the test (library "Honey Oat Bar" tagged vegan plus saved "Honey Oat Bar": expect one library pick, no own pick) so the decision is pinned either way; or record it in the `own:` saved-foods registry row.
- **status:** fixed (a test pins it: a held-back saved food does not hide a same-named library row tagged vegan, and the pick is the library row)

## Checks that came back clean
1. Worse-for-the-mirror: besides a vegan-tagged row with a dairy/honey/egg/pav word, the new path offers nothing the old code hid. The query keeps `.eq("is_vegan", true)` and the port still hides a missing `is_veg` or `is_vegan` (null), `is_vegan === false`, both exact-name lists and `NON_VEG_NAMES`; the port's vegan branch does not read the egg/fish family nor `is_veg === false`, exactly as the app. A vegan-tagged meat-named row passed before and passes now (the old check had no meat words). Honest residue: any cloud row with a wrong vegan tag is now offered; OI-701 (Ferrero Rocher) shows such a row exists, and OI-700's 13 missing rows enter the table with the asset's tags (only Vegetable Raita among them is non-vegan; asset is_vegan false, so it stays hidden).
2. Kill switch: answers on the switch path stay byte-identical (the golden test, 76+ cases, passes; mutant "read the switch twice" is equivalent to `!appFilter`, not a defect).
3. Registry rows: the `own:` rows for the capsule, the Keto/Low carb strategy and the saved-food rule are still present and still true; the removed row was the only one about the vegan name check; the registry test passes (32). Text of the capsule row says "a non-vegetarian's rows are not name-filtered": still true.
4. Lens 1 cites: the three `suggestMeal.ts` `line_range:` entries in `docs/sot_registry.yaml` are correctly shifted. The only other file:line cite is `docs/audit/coach-parity-l4f.closure.yaml:59` (`:180-181`, `:261`), a closed ledger that was already stale; no nested CLAUDE.md or the diagnose doc cites a line of this file.
5. OI-699/700/701 and the diagnose addition: "no answer moved today" is true for the asset (0 of 638 vegan rows rejected, my scan) and is stated as a live read of the cloud table (not re-verifiable here, no database); OI-701's rows were not checked row by row (the OI says so). Not overstated beyond Finding 3.

## Founder triage notes

## Tuning entry
- **2026-12-18** - blast-radius platform - 4 findings; 0 false_alarm; tuning: none. Observation for the skill: when a PR removes a filter from one path, mutate by re-adding it under EACH argument shape of the handler (strategy, cuisine, exclude, budget), not only the plain case; seven of seventeen mutants of this kind survived.
