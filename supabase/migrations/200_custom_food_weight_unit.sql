-- Intent: programme step 6b (OI-558 item 3): a custom food or drink is measured in g or ml. Adds ONE nullable text column user_custom_foods.weight_unit (null = grams, 'ml' = millilitres; every create and edit by the app states 'g' or 'ml' except under its debug-only kill switch, so its merge-duplicates push overwrites the cloud value; a row never edited sends no key), the same field name and meaning OI-517 gave the library rows (docs/naming_conventions.md weight_unit). No default, no backfill: every existing row and every row an older app pushes stays valid.
-- Destructive?: no   -- additive, nullable, no data touched; the CHECK is satisfied by every existing row (all NULL)
-- Rollback strategy: inline   -- ALTER TABLE public.user_custom_foods DROP COLUMN weight_unit; (drops its CHECK with it; no database object depends on the column, but a build that pushes weight_unit fails on every pass once it is gone: engage the app switch disable_custom_food_unit or roll the client back first)
-- Linked diagnose-doc: docs/diagnoses/2026-12-04-custom-food-weight-unit-7d3f9a.md (plan docs/plans/custom-food-unit.md)

-- Rehearsed and mutation-checked in a local database by test/sql/custom_food_weight_unit_local.sh; applied as one
-- transaction (MCP apply_migration).

SET LOCAL lock_timeout = '5s';

ALTER TABLE public.user_custom_foods
  ADD COLUMN IF NOT EXISTS weight_unit text;

ALTER TABLE public.user_custom_foods
  DROP CONSTRAINT IF EXISTS user_custom_foods_weight_unit_check;
ALTER TABLE public.user_custom_foods
  ADD CONSTRAINT user_custom_foods_weight_unit_check
  CHECK (weight_unit IS NULL OR weight_unit IN ('g', 'ml'));

COMMENT ON COLUMN public.user_custom_foods.weight_unit IS
  'Unit of standard_serving_g and of the per-100 values: NULL or g = grams, ml = millilitres (1 ml scales as 1 g). Same field as the library rows weight_unit (OI-517).';

-- Rollback (inline, run by hand; nothing else depends on the column, and the CHECK goes with it):
-- ALTER TABLE public.user_custom_foods DROP COLUMN weight_unit;
