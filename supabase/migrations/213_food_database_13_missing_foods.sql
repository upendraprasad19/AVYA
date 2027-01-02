-- Intent: OI-700 (2026-12-18): the cloud food_database lacks the app asset's 13 newest library foods (asset ids F1432 to F1448: Soya Chunks (Nutrela, dry), Sattu, Chana (Black Chickpeas, boiled), Soy Flour, Pumpkin Seeds, Green Peas (dried), Kanda Poha, Vegetable Dalia, Khaman Dhokla, Besan Chilla, Moong Dal Chilla, Vegetable Raita, Kachumber Salad), so the coach's meal suggestions (suggestMeal reads this table) can never offer foods the app's own search and diet plan show. Inserts the 13 rows with the asset's values. No existing row is read for change, updated or deleted.
-- Destructive?: no   -- 13 INSERTs, forward-only; aborts as a whole if any of the 13 ids or names is already in the table
-- Rollback strategy: inline   -- DELETE FROM public.food_database WHERE id IN (the 13 ids below);
-- Linked diagnose-doc: n/a   -- data completion, tracked as OI-700 (docs/audit/open_issues.md); no code path changes
-- DRAFT: lives here until the founder's go; then read live that none of the 13 ids or names exists (a SELECT), mint a number (sh scripts/mint_migration.sh), copy byte for byte to supabase/migrations/<n>_food_database_13_missing_foods.sql (cmp), rehearse (test/sql/food_database_13_missing_foods_local.sh, F=<file>), apply, and commit file + backups/applied_migrations.json together, deleting this draft in that commit.

-- Ids are the library's own: food_database.id is the uuid v5 of 'food_database|<asset id>' (namespace
-- 5a1f0b0c-9dad-11d1-80b4-00c04fd430c8), the derivation of scripts/seed_food_database.js and migrations
-- 202, 210 and 212. Every column is written explicitly (no column default decides a value except
-- created_at = now()); weight_unit is NULL (a gram food) for all 13, as in the asset. The values are the
-- asset's, pinned row by row by test/contracts/food_database_13_missing_foods_draft_pin_test.dart.

SET LOCAL lock_timeout = '5s';

DO $do$
DECLARE
  n integer;
  v_ids uuid[] := ARRAY[
    'b13180e0-8bb8-54c5-8edf-ff993905e6f3',
    '84752e57-b56a-57d2-998e-e704f2ec11cf',
    '031ae31d-7476-5740-9244-187673512861',
    '86ca0545-5669-528f-a726-36a4c890316d',
    'd4041e42-a059-531b-a9a8-0b41805b0718',
    '298773c1-d1b5-5023-9baf-d3030ef0adf7',
    'c3f304ce-119d-5333-8a00-a878a7e851e3',
    'a149983e-d240-5f04-8a73-677db52f8ed7',
    '532426d6-be94-5008-b742-f01d0344d590',
    'ec3dd3c9-7588-5e87-a6af-a56c99facc1f',
    '03985226-1c89-5542-ab9f-3b016fa669c7',
    '86d83401-6955-5121-a949-971f445d19fe',
    '6390d4c3-e742-5e36-a248-fd62a5368442'
  ]::uuid[];
  v_names text[] := ARRAY[
    'Soya Chunks (Nutrela, dry)',
    'Sattu (Roasted Chana Flour)',
    'Chana (Black Chickpeas, boiled)',
    'Soy Flour',
    'Pumpkin Seeds',
    'Green Peas (dried)',
    'Kanda Poha',
    'Vegetable Dalia',
    'Khaman Dhokla',
    'Besan Chilla',
    'Moong Dal Chilla',
    'Vegetable Raita',
    'Kachumber Salad'
  ]::text[];
BEGIN
  SELECT count(*) INTO n FROM public.food_database WHERE id = ANY (v_ids) OR name = ANY (v_names);
  IF n <> 0 THEN
    RAISE EXCEPTION 'food_database_13_missing_foods: % of the 13 ids or names already exist, nothing inserted', n;
  END IF;

  INSERT INTO public.food_database (
    id, name, category,
    calories_per_100g, protein_per_100g, carbs_per_100g, fat_per_100g, fiber_per_100g,
    standard_serving_desc, standard_serving_g,
    calories_std, protein_std, carbs_std, fat_std,
    common_additions, is_indian, source, created_at, is_veg, is_vegan, weight_unit
  ) VALUES
    ('b13180e0-8bb8-54c5-8edf-ff993905e6f3', 'Soya Chunks (Nutrela, dry)', 'pulses', 345, 52, 33, 0.5, 13, '50g', 50, 172.5, 26, 16.5, 0.25, '{}'::text[], true, 'icanbefitter_seed_v3', now(), true, true, NULL),  -- F1432
    ('84752e57-b56a-57d2-998e-e704f2ec11cf', 'Sattu (Roasted Chana Flour)', 'pulses', 413, 22, 53, 5, 11, '40g', 40, 165.20000000000002, 8.8, 21.200000000000003, 2, '{}'::text[], true, 'icanbefitter_seed_v3', now(), true, true, NULL),  -- F1433
    ('031ae31d-7476-5740-9244-187673512861', 'Chana (Black Chickpeas, boiled)', 'pulses', 164, 8.9, 27, 2.6, 7.6, '1 bowl', 150, 246, 13.350000000000001, 40.5, 3.9000000000000004, '{}'::text[], true, 'icanbefitter_seed_v3', now(), true, true, NULL),  -- F1434
    ('86ca0545-5669-528f-a726-36a4c890316d', 'Soy Flour', 'pulses', 446, 34.5, 30, 8, 9, '30g', 30, 133.79999999999998, 10.35, 9, 2.4, '{}'::text[], true, 'icanbefitter_seed_v3', now(), true, true, NULL),  -- F1436
    ('d4041e42-a059-531b-a9a8-0b41805b0718', 'Pumpkin Seeds', 'nuts_seeds', 559, 30, 11, 49, 6, '20g', 20, 111.80000000000001, 6, 2.2, 9.8, '{}'::text[], true, 'icanbefitter_seed_v3', now(), true, true, NULL),  -- F1438
    ('298773c1-d1b5-5023-9baf-d3030ef0adf7', 'Green Peas (dried)', 'pulses', 341, 20.5, 60, 1.2, 15, '50g', 50, 170.5, 10.25, 30, 0.6, '{}'::text[], true, 'icanbefitter_seed_v3', now(), true, true, NULL),  -- F1441
    ('c3f304ce-119d-5333-8a00-a878a7e851e3', 'Kanda Poha', 'staples', 167, 3.3, 26.7, 5.3, 1.6, '1 plate', 150, 250.5, 5, 40.1, 8, '{}'::text[], true, 'icanbefitter_seed_v4', now(), true, true, NULL),  -- F1442
    ('a149983e-d240-5f04-8a73-677db52f8ed7', 'Vegetable Dalia', 'staples', 110, 3.5, 19, 2.5, 2.6, '1 bowl', 200, 220, 7, 38, 5, '{}'::text[], true, 'icanbefitter_seed_v4', now(), true, true, NULL),  -- F1443
    ('532426d6-be94-5008-b742-f01d0344d590', 'Khaman Dhokla', 'staples', 160, 6, 21.5, 5.5, 1.8, '2 pieces', 70, 112, 4.2, 15.1, 3.9, '{}'::text[], true, 'icanbefitter_seed_v4', now(), true, true, NULL),  -- F1444
    ('ec3dd3c9-7588-5e87-a6af-a56c99facc1f', 'Besan Chilla', 'staples', 200, 10, 21.5, 8.5, 3.5, '1 chilla', 70, 140, 7, 15.1, 6, '{}'::text[], true, 'icanbefitter_seed_v4', now(), true, true, NULL),  -- F1445
    ('03985226-1c89-5542-ab9f-3b016fa669c7', 'Moong Dal Chilla', 'staples', 171, 11.4, 21.5, 4.3, 3, '1 chilla', 70, 119.7, 8, 15.1, 3, '{}'::text[], true, 'icanbefitter_seed_v4', now(), true, true, NULL),  -- F1446
    ('86d83401-6955-5121-a949-971f445d19fe', 'Vegetable Raita', 'dairy', 60, 3.3, 5.3, 2.7, 0.8, '1 bowl', 150, 90, 5, 8, 4.1, '{}'::text[], true, 'icanbefitter_seed_v4', now(), true, false, NULL),  -- F1447
    ('6390d4c3-e742-5e36-a248-fd62a5368442', 'Kachumber Salad', 'vegetables', 27, 1.3, 5.3, 0.2, 1.4, '1 bowl', 150, 40.5, 2, 8, 0.3, '{}'::text[], true, 'icanbefitter_seed_v4', now(), true, true, NULL)  -- F1448
  ;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 13 THEN
    RAISE EXCEPTION 'food_database_13_missing_foods: expected 13 inserted rows, got %', n;
  END IF;
END
$do$;

-- Rollback (inline, run by hand):
-- DELETE FROM public.food_database WHERE id IN ('b13180e0-8bb8-54c5-8edf-ff993905e6f3', '84752e57-b56a-57d2-998e-e704f2ec11cf', '031ae31d-7476-5740-9244-187673512861', '86ca0545-5669-528f-a726-36a4c890316d', 'd4041e42-a059-531b-a9a8-0b41805b0718', '298773c1-d1b5-5023-9baf-d3030ef0adf7', 'c3f304ce-119d-5333-8a00-a878a7e851e3', 'a149983e-d240-5f04-8a73-677db52f8ed7', '532426d6-be94-5008-b742-f01d0344d590', 'ec3dd3c9-7588-5e87-a6af-a56c99facc1f', '03985226-1c89-5542-ab9f-3b016fa669c7', '86d83401-6955-5121-a949-971f445d19fe', '6390d4c3-e742-5e36-a248-fd62a5368442');
