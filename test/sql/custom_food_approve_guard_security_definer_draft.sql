-- Intent: programme step 4c (OI-588): guard the community approval itself. The live trigger function auto_approve_community_item() (SECURITY DEFINER, AFTER INSERT on community_reviews via trg_auto_approve_community) set user_custom_foods.approved = true at the 10th approve vote with no test of the food: a food its owner withdrew from review (an edit sets submitted_to_db false), blanked (a null calories, protein, carbs or fat) or measured in ml (never promotable) was approved by a late vote, and the app now LOCKS an approved food. The food UPDATE gains the server twin of promote-community-item isPromotableFood (submitted, the four per-100 g values known, unit not ml) and approved IS NOT TRUE (a NULL approved was never matched by = false). The exercise branch is unchanged. CREATE OR REPLACE keeps the owner, the ACL and the trigger binding; SECURITY DEFINER and the search_path are restated (a replace drops them otherwise).
-- Destructive?: no   -- one function body replaced; no table, row or grant is touched; foods approved before this stay approved
-- Rollback strategy: inline   -- re-run the previous function text kept in the last block of this file (the live definition read 2026-12-05); CREATE OR REPLACE again, nothing else changed
-- Linked diagnose-doc: docs/diagnoses/2026-12-05-custom-food-lock-a2d7c5.md (plan docs/plans/custom-food-lock.md)

-- DRAFT until the founder's go (CLAUDE.md 4.3): rehearsed in a local database by
-- test/sql/custom_food_approve_guard_local.sh; applied as one transaction (MCP
-- apply_migration); then committed as supabase/migrations/<N>_custom_food_approve_guard_security_definer.sql
-- with its backups/applied_migrations.json entry (migration CLAUDE.md, draft-first).
-- Re-approval: the count is ALL approve rows for the item (>= 10), so a re-shared
-- food that already holds 10 or more approve votes is approved by the NEXT approve
-- INSERT of a new reviewer (a reviewer votes once per item) and by the daily cron
-- promoteFoods, which sets approved itself for a promotable food.

CREATE OR REPLACE FUNCTION public.auto_approve_community_item()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  approve_count int;
  v_item_type text;
  v_item_id uuid;
BEGIN
  v_item_type := NEW.item_type;
  v_item_id := NEW.item_id;

  IF NEW.vote = 'approve' THEN
    SELECT count(*) INTO approve_count
    FROM community_reviews
    WHERE item_type = v_item_type AND item_id = v_item_id AND vote = 'approve';

    IF approve_count >= 10 THEN
      IF v_item_type = 'food' THEN
        UPDATE user_custom_foods
        SET approved = true
        WHERE id = v_item_id
          AND approved IS NOT TRUE
          AND submitted_to_db = true
          AND calories_per_100g IS NOT NULL
          AND protein_per_100g IS NOT NULL
          AND carbs_per_100g IS NOT NULL
          AND fat_per_100g IS NOT NULL
          AND weight_unit IS DISTINCT FROM 'ml';
      ELSIF v_item_type = 'exercise' THEN
        UPDATE user_custom_exercises SET approved_for_library = true WHERE id = v_item_id AND approved_for_library = false;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

-- Rollback (inline, run by hand): the live text before this migration, read 2026-12-05.
-- CREATE OR REPLACE FUNCTION public.auto_approve_community_item()
--  RETURNS trigger
--  LANGUAGE plpgsql
--  SECURITY DEFINER
--  SET search_path TO 'public'
-- AS $function$
-- DECLARE
--   approve_count int;
--   v_item_type text;
--   v_item_id uuid;
-- BEGIN
--   v_item_type := NEW.item_type;
--   v_item_id := NEW.item_id;
--
--   IF NEW.vote = 'approve' THEN
--     SELECT count(*) INTO approve_count
--     FROM community_reviews
--     WHERE item_type = v_item_type AND item_id = v_item_id AND vote = 'approve';
--
--     IF approve_count >= 10 THEN
--       IF v_item_type = 'food' THEN
--         UPDATE user_custom_foods SET approved = true WHERE id = v_item_id AND approved = false;
--       ELSIF v_item_type = 'exercise' THEN
--         UPDATE user_custom_exercises SET approved_for_library = true WHERE id = v_item_id AND approved_for_library = false;
--       END IF;
--     END IF;
--   END IF;
--
--   RETURN NEW;
-- END;
-- $function$;
