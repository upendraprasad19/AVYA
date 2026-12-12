-- Intent: OI-626: four shared-library food rows carry one wrong column each (an import slip in openfoodfacts_india_v2): F1211 Parle G biscuit calories 3.4 for 454 (the source gave kJ beside kcal), F1346 Haldiram khatta mitha carbs 0.1 for 57.4 (a unit slip), F1388 Cadbury CHOCOBAKES fat 0.1 for 21.9, F1219 Balaji wheels protein 75 for 7.5. The coach ranks suggestMeal by protein_std * 100 / calories_std, which put F1211 first in every vegetarian answer. Each row is corrected, not removed; the app side ships through the seed version 10.
-- Destructive?: no   -- four rows' numeric columns rewritten, forward-only (8 values); no row is deleted, no column or constraint is added or dropped, no other column is read or written; every UPDATE is guarded by the old wrong value, so a drifted row aborts the whole migration
-- Rollback strategy: inline   -- the reverse UPDATE with the old values, in the comment block at the end of this file
-- Linked diagnose-doc: a26d20   -- docs/diagnoses/2026-12-07-food-library-calories-macros-a26d20.md; plan docs/plans/food-library-calories-macros-repair.md

-- Rehearsed and mutation-checked in a local database by
-- test/sql/food_database_calories_macros_repair_local.sh; applied as one transaction (MCP apply_migration).
-- The ids are the library's own: food_database.id is the uuid v5 of 'food_database|<asset id>' (namespace
-- 5a1f0b0c-9dad-11d1-80b4-00c04fd430c8); all four exist live with the old values (read by SELECT 2026-12-07).
-- The live table has no updated_at column, so none is set. A row that is missing, already corrected or
-- drifted updates 0 rows and aborts the whole migration.

SET LOCAL lock_timeout = '5s';

DO $do$
DECLARE
  n integer;
BEGIN
  -- F1211 Parle G biscuit
  UPDATE public.food_database SET calories_per_100g = 454, calories_std = 454 WHERE id = '91063c05-8d64-5dcc-8aea-fb24b8d87509' AND calories_per_100g = 3.4 AND calories_std = 3.4;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 1 THEN
    RAISE EXCEPTION 'food_database_calories_macros_repair: F1211 expected 1 row, updated %', n;
  END IF;

  -- F1346 Haldiram khatta mitha
  UPDATE public.food_database SET carbs_per_100g = 57.4, carbs_std = 11.5 WHERE id = 'ebeed0e7-91f0-5b29-96b1-a378e57cb79a' AND carbs_per_100g = 0.1 AND carbs_std = 0;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 1 THEN
    RAISE EXCEPTION 'food_database_calories_macros_repair: F1346 expected 1 row, updated %', n;
  END IF;

  -- F1388 Cadbury CHOCOBAKES CHOC- LAYERED CAKES
  UPDATE public.food_database SET fat_per_100g = 21.9, fat_std = 21.9 WHERE id = '22ae694f-31bd-5b48-aa46-399e0696e263' AND fat_per_100g = 0.1 AND fat_std = 0.1;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 1 THEN
    RAISE EXCEPTION 'food_database_calories_macros_repair: F1388 expected 1 row, updated %', n;
  END IF;

  -- F1219 Balaji wheels
  UPDATE public.food_database SET protein_per_100g = 7.5, protein_std = 7.5 WHERE id = 'f681f7d1-d6a2-5687-866c-4b4a8a2c7aaa' AND protein_per_100g = 75 AND protein_std = 75;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 1 THEN
    RAISE EXCEPTION 'food_database_calories_macros_repair: F1219 expected 1 row, updated %', n;
  END IF;
END
$do$;

-- Rollback (inline, run by hand; the reverse of the four UPDATEs above):
-- UPDATE public.food_database SET calories_per_100g = 3.4, calories_std = 3.4 WHERE id = '91063c05-8d64-5dcc-8aea-fb24b8d87509';
-- UPDATE public.food_database SET carbs_per_100g = 0.1, carbs_std = 0 WHERE id = 'ebeed0e7-91f0-5b29-96b1-a378e57cb79a';
-- UPDATE public.food_database SET fat_per_100g = 0.1, fat_std = 0.1 WHERE id = '22ae694f-31bd-5b48-aa46-399e0696e263';
-- UPDATE public.food_database SET protein_per_100g = 75, protein_std = 75 WHERE id = 'f681f7d1-d6a2-5687-866c-4b4a8a2c7aaa';
