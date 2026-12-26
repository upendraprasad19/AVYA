-- Intent: OI-701 (2026-12-18, founder decision in chat): eight library rows are tagged vegan whose usual recipe or label holds an animal product (Imarti: ghee; Thai Green / Red / Yellow Curry: fish sauce or shrimp paste; Kimchi: fish sauce or salted shrimp; Worcestershire Sauce: anchovy; Ferrero Rocher: milk; Winkies Fruit Cake: egg and milk solids). Sets is_vegan = false on them in the cloud food_database, as the app asset does at food library v13, so the coach's meal suggestions (suggestMeal passesFoodType) and the app's food search keep giving a vegan the same foods. is_veg and every other column are NOT touched.
-- Destructive?: no   -- data update: is_vegan true -> false on 8 rows, forward-only; no other column is read or written, no row is deleted, no constraint changes
-- Rollback strategy: inline   -- UPDATE public.food_database SET is_vegan = true WHERE is_vegan = false AND id IN (the 8 ids below);
-- Linked diagnose-doc: d7a701   -- docs/diagnoses/2026-12-18-doubtful-vegan-tags-d7a701.md (OI-701)
-- DRAFT: lives here until it is reviewed; then read the eight ids live (a SELECT), mint a number (sh scripts/mint_migration.sh), copy byte for byte to supabase/migrations/<n>_doubtful_vegan_tags.sql (cmp), rehearse (test/sql/doubtful_vegan_tags_local.sh, F=<file>), apply (founder go given 2026-12-18), and commit file + backups/applied_migrations.json together, deleting this draft in that commit.

-- Ids are the library's own: food_database.id is the uuid v5 of 'food_database|<asset id>' (namespace
-- 5a1f0b0c-9dad-11d1-80b4-00c04fd430c8), the derivation migrations 202, 210 and 212 used (and 213, OI-700). Each row is
-- updated on its own and must change exactly one row: a missing row, or one that is already not vegan, aborts
-- the whole migration and names the id. Pinned by test/contracts/doubtful_vegan_tags_draft_pin_test.dart.

SET LOCAL lock_timeout = '5s';

DO $do$
DECLARE
  n integer;
  v_id uuid;
  v_ids uuid[] := ARRAY[
    'debe545d-0925-5889-9c9b-fe21ddae8ca0',  -- F0591 Imarti
    '79108d3a-f9d1-5b1b-ba98-885b7415e87a',  -- F0779 Thai Green Curry
    '46094532-3381-5474-b887-7ffe6e19fdd3',  -- F0780 Thai Red Curry
    '0298246b-5cf9-5b58-9cae-89222d5a0ccd',  -- F0781 Thai Yellow Curry
    '212c1966-7cb1-5887-aa14-0469c941f7fc',  -- F1063 Kimchi
    'a1655316-d832-50d4-a52c-023261d51ac2',  -- F1189 Worcestershire Sauce
    '08f809ac-d985-54aa-b593-ebbbdcda68a9',  -- F1222 Ferrero Rocher
    'cc7407d2-bc6f-57c6-a5a8-229e22c709a8'   -- F1364 Winkies Fruit Cake
  ]::uuid[];
BEGIN
  FOREACH v_id IN ARRAY v_ids LOOP
    UPDATE public.food_database
       SET is_vegan = false
     WHERE id = v_id
       AND is_vegan = true;
    GET DIAGNOSTICS n = ROW_COUNT;
    IF n <> 1 THEN
      RAISE EXCEPTION 'doubtful_vegan_tags: expected 1 vegan row for %, updated %', v_id, n;
    END IF;
  END LOOP;
END
$do$;

-- Rollback (inline, run by hand):
-- UPDATE public.food_database SET is_vegan = true WHERE is_vegan = false AND id IN ('debe545d-0925-5889-9c9b-fe21ddae8ca0', '79108d3a-f9d1-5b1b-ba98-885b7415e87a', '46094532-3381-5474-b887-7ffe6e19fdd3', '0298246b-5cf9-5b58-9cae-89222d5a0ccd', '212c1966-7cb1-5887-aa14-0469c941f7fc', 'a1655316-d832-50d4-a52c-023261d51ac2', '08f809ac-d985-54aa-b593-ebbbdcda68a9', 'cc7407d2-bc6f-57c6-a5a8-229e22c709a8');
