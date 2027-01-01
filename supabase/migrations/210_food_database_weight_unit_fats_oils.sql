-- Intent: OI-685 (2026-12-13, founder decision): ghee and the liquid cooking oils read ml in the Grams view like the other liquids. Marks 16 library rows weight_unit = 'ml' in the cloud food_database so the coach (suggestMeal servingUnitOf) and a restore agree with the app asset; the asset marks the same 16 ids and the seed bumps to v11. standard_serving_g and every per-100 / _std value are NOT touched (they feed calories_std and the golden-pinned plan catalog).
-- Destructive?: no   -- additive data update: NULL -> 'ml' on 16 rows, forward-only; no other column is read or written, no row is deleted, no constraint changes
-- Rollback strategy: inline   -- UPDATE public.food_database SET weight_unit = NULL WHERE weight_unit = 'ml' AND id IN (the 16 ids below);
-- Linked diagnose-doc: a6c3e8   -- docs/diagnoses/2026-12-13-ghee-oils-ml-unit-a6c3e8.md (OI-685); plan docs/plans/ghee-oils-ml.md
-- DRAFT: lives here until the founder's go; then copy byte for byte to supabase/migrations/210_food_database_weight_unit_fats_oils.sql (cmp), rehearse (test/sql/food_database_weight_unit_fats_oils_local.sh, F=<file>), apply, and commit file + backups/applied_migrations.json together.

-- Ids are the library's own: food_database.id is the uuid v5 of 'food_database|<asset id>' (namespace
-- 5a1f0b0c-9dad-11d1-80b4-00c04fd430c8), the derivation migration 202 used. A different count at apply time
-- aborts the whole migration. Pinned by test/contracts/food_database_weight_unit_migration_pin_test.dart.

SET LOCAL lock_timeout = '5s';

DO $do$
DECLARE
  n integer;
BEGIN
  UPDATE public.food_database
     SET weight_unit = 'ml'
   WHERE id IN (
    ('e587278d-823e-5d9d-a7c1-15557321d1e2'),  -- F0402 Ghee
    ('cfcb0b93-fc50-5af8-ad83-60c5956e6595'),  -- F1345 Amul gee
    ('a8cb4aef-93e4-5310-98f5-f6d8404c4ef8'),  -- F0717 Olive Oil
    ('2b32b8f4-eb87-5489-a3e0-a10bf605f085'),  -- F0718 Mustard Oil
    ('8e15bde4-a3dc-5cff-8e0f-a05070138531'),  -- F0719 Coconut Oil
    ('1053042f-9f63-58a9-817a-d6bdcb46a54e'),  -- F0720 Sunflower Oil
    ('a11523a7-e0a0-5eed-a563-612531a8ed7e'),  -- F0721 Groundnut Oil
    ('568223fd-bb7c-5265-8b74-dd0cad0dd465'),  -- F0722 Sesame Oil
    ('4a8c5aa6-7a01-5e8d-86c5-4149cd9692a5'),  -- F0945 MCT Oil
    ('8995fd1b-2a02-5db1-85c4-7a36193558f8'),  -- F0946 Avocado Oil
    ('0f27d1e5-bd56-56f8-9bed-d0d241f2a8af'),  -- F0947 Flaxseed Oil
    ('d7b59728-a2f4-5652-9ac2-382b1947bf8a'),  -- F1172 Canola Oil
    ('f8490c6e-27cd-5f1d-b343-d799e4284ee3'),  -- F1173 Vegetable Oil
    ('f7feeb2c-4c6a-578e-b8c7-009f92e60e58'),  -- F1174 Walnut Oil
    ('428342b2-0b72-5a62-ae6b-a5455f32b1ae'),  -- F1175 Sesame Oil (Toasted)
    ('abacf610-ad3f-5fb9-86b4-b92b0d6f7917')   -- F1354 Fortune Premium kachi ghani pure mustard oil
  );
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 16 THEN
    RAISE EXCEPTION 'food_database_weight_unit_fats_oils: expected 16 ml rows, updated %', n;
  END IF;
END
$do$;

-- Rollback (inline, run by hand):
-- UPDATE public.food_database SET weight_unit = NULL WHERE weight_unit = 'ml' AND id IN (<the 16 ids above>);
