-- Intent: OI-599 (2026-12-18): five library rows are tagged vegan and hold dairy or honey (Vada Pav, Pav Bhaji, Cold Coffee, Honey Chilli Potato, Honey). Sets is_vegan = false on them in the cloud food_database, as the app asset does at seed v12, so the coach's meal suggestions (suggestMeal passesFoodType) and the app's food search give a vegan the same foods. is_veg and every other column are NOT touched.
-- Destructive?: no   -- data update: is_vegan true -> false on 5 rows, forward-only; no other column is read or written, no row is deleted, no constraint changes
-- Rollback strategy: inline   -- UPDATE public.food_database SET is_vegan = true WHERE is_vegan = false AND id IN (the 5 ids below);
-- Linked diagnose-doc: b5c599   -- docs/diagnoses/2026-12-18-coach-food-type-rule-differs-from-app-b5c599.md (OI-599); plan docs/plans/coach-one-rule-batch5.md PR 3
-- DRAFT: lives here until the founder's go; then read the five ids live (a SELECT), mint a number (sh scripts/mint_migration.sh), copy byte for byte to supabase/migrations/<n>_coach_vegan_tags.sql (cmp), rehearse (test/sql/coach_vegan_tags_local.sh, F=<file>), apply, and commit file + backups/applied_migrations.json together, deleting this draft in that commit.

-- Ids are the library's own: food_database.id is the uuid v5 of 'food_database|<asset id>' (namespace
-- 5a1f0b0c-9dad-11d1-80b4-00c04fd430c8), the derivation migrations 202 and 210 used. Each row is updated
-- on its own and must change exactly one row: a missing row, or one that is already not vegan, aborts the
-- whole migration and names the id. Pinned by test/contracts/coach_vegan_tags_draft_pin_test.dart.

SET LOCAL lock_timeout = '5s';

DO $do$
DECLARE
  n integer;
  v_id uuid;
  v_ids uuid[] := ARRAY[
    'ad5aed4a-bd28-55a4-ad87-6001b8fcc05c',  -- F0055 Vada Pav
    '1ebf69b8-c28e-5116-8152-f1829aadd860',  -- F0056 Pav Bhaji
    'd0997c5e-0c72-5ff8-bd71-53ade5a2b9b1',  -- F0068 Cold Coffee
    'aee32a90-a684-5db2-a8a4-05ada3f70334',  -- F0262 Honey Chilli Potato
    '85419469-0b2f-5985-8a2b-813373fc189d'   -- F0723 Honey
  ]::uuid[];
BEGIN
  FOREACH v_id IN ARRAY v_ids LOOP
    UPDATE public.food_database
       SET is_vegan = false
     WHERE id = v_id
       AND is_vegan = true;
    GET DIAGNOSTICS n = ROW_COUNT;
    IF n <> 1 THEN
      RAISE EXCEPTION 'coach_vegan_tags: expected 1 vegan row for %, updated %', v_id, n;
    END IF;
  END LOOP;
END
$do$;

-- Rollback (inline, run by hand):
-- UPDATE public.food_database SET is_vegan = true WHERE is_vegan = false AND id IN ('ad5aed4a-bd28-55a4-ad87-6001b8fcc05c', '1ebf69b8-c28e-5116-8152-f1829aadd860', 'd0997c5e-0c72-5ff8-bd71-53ade5a2b9b1', 'aee32a90-a684-5db2-a8a4-05ada3f70334', '85419469-0b2f-5985-8a2b-813373fc189d');
