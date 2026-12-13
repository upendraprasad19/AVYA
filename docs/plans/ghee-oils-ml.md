# Ghee and cooking oils read ml in the Grams view (OI-685)

Founder decision 2026-12-13, observed on build +51: the diet chart Grams view shows Coconut Milk (Canned) as `60 ml` but Ghee as `10 g`. The unit is a per-row flag `weight_unit: "ml"` in `assets/data/food_database.json`, read by `isLiquidFood` (`lib/features/nutrition/providers/diet_serving_view_provider.dart:47`, through `customFoodServingUnit`, `custom_food_rules.dart:225`). It was set on 145 audited rows (`docs/plans/diet-grams-toggle.md` section 3, OI-517); the plan does not record why ghee and the oils were left out (section 5 only audited drinks, soups and rasam).

Tier: M by the S/M/L rule (seed_service and a migration are outside the S paths); review rounds 1 and 2 done, round 2 found the Gate 14 draft rule and the missing rehearsal, both fixed. Execution mode: inline, one worktree `ghee-oils-ml`.

## 1. The audit (done, read from the asset and live)

Method: every row of the 1444 with `calories_per_100g >= 700`, plus every row whose name or description matches ghee / gee / ghi / oil / butter / fat / cream / margarine / lard / vanaspati / dalda / honey / syrup / sauce / dressing / mayo / vinegar / ketchup, plus brand words (Saffola, Fortune, Dhara, Sundrop, Gemini, Figaro, rice bran, sarson, ...). Read row by row.

**Flagged `weight_unit: "ml"` (16 rows, all liquid at room temperature, all in the live `food_database`, none yet carrying a unit: read-only SELECT 2026-12-13, 16 of 16):**

| id | name | desc | g |
|---|---|---|---|
| F0402 | Ghee | 1 tsp | 5 |
| F1345 | Amul gee | 14g | 14 |
| F0717 | Olive Oil | 1 tbsp | 14 |
| F0718 | Mustard Oil | 1 tbsp | 14 |
| F0719 | Coconut Oil | 1 tbsp | 14 |
| F0720 | Sunflower Oil | 1 tbsp | 14 |
| F0721 | Groundnut Oil | 1 tbsp | 14 |
| F0722 | Sesame Oil | 1 tbsp | 14 |
| F0945 | MCT Oil | 1 tbsp | 14 |
| F0946 | Avocado Oil | 1 tbsp | 14 |
| F0947 | Flaxseed Oil | 1 tbsp | 14 |
| F1172 | Canola Oil | 1 tbsp | 14 |
| F1173 | Vegetable Oil | 1 tbsp | 14 |
| F1174 | Walnut Oil | 1 tbsp | 14 |
| F1175 | Sesame Oil (Toasted) | 1 tbsp | 14 |
| F1354 | Fortune Premium kachi ghani pure mustard oil | 13.65g | 13.7 |

Coconut oil (F0719) and ghee are solid below about 24 and 28 C; they are flagged because the app's serving is the melted tablespoon / teaspoon and the founder asked for ghee in ml. Stated, not hidden.

**Stay grams (decided):** butter F0403 F0404 F0405 F1231 F1273 F1402 (solid), Lard F1176, Margarine F1177 (solid), every nut butter (paste), Cream Cheese, Tuna / Sardines / Anchovies in oil (the food is the fish), Fish Oil Capsule F0846 (a capsule), Mayonnaise (emulsion, semi-solid).

**Adjacent liquids NOT flagged, founder decision (not part of "ghee and cooking oils"):** Cream (Whipping) F0406, Heavy Cream F1098, Honey F0723 / F1320, Maple Syrup F0724, soy / Tabasco / Worcestershire / hoisin / teriyaki / ketchup / BBQ / Sriracha / marinara and tomato sauces F0967-F0974 F1186-F1192, vinegars F0976 F0977, dressings F1178-F1184. Listed to the founder in the report; flagging any of them is the same two-line change plus a migration.

## 2. Hard constraint, kept

The change ONLY adds `weight_unit: "ml"`. `standard_serving_g`, `standard_serving_desc` and every per-100 / `_std` value are untouched (they feed `calories_std`, every plan item and the golden-pinned catalog, `curated_diet_plan_generator.dart:178-196`). Flagged to the founder, not changed: oils are about 0.92 g/ml and ghee about 0.91 g/ml, so the stored `14` for "1 tbsp" (15 ml) reads `14 ml` (true about 15 ml) and `5` for "1 tsp" reads `5 ml` (true about 5.5 ml). One ml is taken as one g, the same rule every existing liquid row uses (`ml scales as 1 g`, migration 202 comment). A density-correct value is a separate founder decision with its golden footprint measured first.

## 3. The change

1. `assets/data/food_database.json`: `weight_unit: "ml"` on the 16 ids (append only; the file round-trips `json.dumps(indent=2, ensure_ascii=False)` byte-for-byte, so the diff is the 16 fields and their comma lines).
2. `lib/core/services/seed_service.dart`: `_foodLibraryVersion` 10 -> 11 with a v11 comment. Without it an installed Hive food box never gains the field (OI-517 section 3).
3. DRAFT `test/sql/food_database_weight_unit_fats_oils_draft.sql` (number 210 reserved; a file in `supabase/migrations/` cannot be committed before its apply, Gate 14): data-only, `UPDATE food_database SET weight_unit='ml' WHERE id IN (16 uuid v5 ids)`, count guard `n <> 16` raises, `SET LOCAL lock_timeout`. NOT APPLIED; rehearsed in local docker (`test/sql/food_database_weight_unit_fats_oils_local.sh`, 7 cases, two SQL mutants). After the go: copy the draft to `supabase/migrations/210_...sql` (cmp), apply, commit file + `backups/applied_migrations.json` together. A live apply needs the founder's explicit go (CLAUDE.md 4.3). Rollback inline. The coach reads the cloud column (`suggestMeal` through `servingUnitOf`, `_shared/serving_unit.ts`); until 210 is applied the coach says `5 g` ghee while the app says `5 ml` (rule 25: the difference closes with the apply, tracked in OI-685).
4. Tests (each fails without its change):
   - `food_weight_unit_asset_test.dart`: expected set 145 -> 161; new test: every row named ghee / gee / oil with >= 800 kcal/100 is in the ml list (an omission detector for a future oil), butter / lard / margarine stay unflagged, and `standard_serving_g` of four fat rows is unchanged.
   - `food_library_v4_upgrade_behavioral_test.dart`: pins 10 -> 11, new test "a v10 food box gains weight_unit ml on ghee and the cooking oils": strips the field from the 16 rows (the old rows are built from the asset), marks the box v10, runs the real `SeedService.seedIfNeeded()`, asserts `ml` on all 16, solid fats unflagged, `standard_serving_g` and `calories_std` equal the asset, version 11. Mutants run: constant left at 10 (9 tests red incl. the new one), F0402 unflagged in the asset (4 red).
   - `food_database_weight_unit_migration_pin_test.dart`: asset ml set 145 -> 161 must each be marked by SOME migration; new test pins migration 210's whole text (16 distinct ids, guard 16); the "only 202 names the column" test lists 202 and 210.
5. Docs: `docs/naming_conventions.md` (weight_unit row, seed version), `docs/sot_registry.yaml` (`food_weight_unit` description and version notes, two seed_service line ranges recomputed by anchor), `lib/features/nutrition/CLAUDE.md` (two version mentions), diagnose-doc.

Checked and unchanged: `custom_food_rules.dart` (the ONE unit rule `customFoodServingUnit`: `weight_unit == 'ml'`, anything else grams; no change), `servingUnitOf` and its fixture (rule 25: reads the same stored value; the 16 rows need no new fixture row, the fixture covers the rule), `promote-community-item` (copies the unit of a community item; library rows are not promoted), `scripts/patch_food_database_v4.dart` (rewrites the asset with `JsonEncoder.withIndent`, the field survives).

## 4. Device check (founder, after the build)

Diet chart, Grams view: ghee and oils read `ml` (`5 ml`, `14 ml`), Coconut Milk still `60 ml`, butter still grams. Calories and macros identical in both views. Weekly shopping and the food log rows unchanged. Switch to Portions: the description text is unchanged, with ONE carve-out found by review round 1: a free-picked off-step amount of a flagged row (Search any food, `diet_plan_free_item.dart:136-137`) writes `"7 ml"` instead of `"7 g"` in both views, exactly as it already does for the 145 existing liquids (consistent, accepted).
