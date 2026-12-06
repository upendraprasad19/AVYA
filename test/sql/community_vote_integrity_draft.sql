-- Intent: programme OI-624 (founder decision 2026-12-06): community vote integrity. (1) A reviewer cannot vote on their OWN item: a BEFORE INSERT trigger on community_reviews (SECURITY DEFINER, so it can read the owner's row that RLS hides from the voter) refuses a vote whose reviewer_id equals the item's user_id in user_custom_foods (item_type food) or user_custom_exercises (item_type exercise). (2) A vote on an item that does not exist is refused too: without that rule the owner-check is bypassed by voting FIRST on a uuid of the voter's choosing (the insert policy of user_custom_foods and user_custom_exercises lets a client pick the id) and creating the item afterwards. (3) A vote is immutable after insert: the policy "Users can update own review" is dropped and UPDATE on community_reviews is revoked from anon and authenticated. Nothing else changes: the AFTER INSERT approval trigger and its function are untouched, no row is written.
-- Destructive?: no   -- one new function and trigger; one policy dropped and one privilege revoked (an UPDATE path no client uses: the app only INSERTs a vote); no table, row or other grant is touched
-- Rollback strategy: inline   -- the last block of this file recreates the policy, re-grants UPDATE and drops the trigger and function (nothing else depends on them)
-- Linked diagnose-doc: docs/diagnoses/2026-12-06-community-vote-integrity-02f70d.md (plan docs/plans/community-vote-integrity.md)

-- DRAFT until the founder's go (CLAUDE.md 4.3): rehearsed in a local database by
-- test/sql/community_vote_integrity_local.sh; applied as one transaction (MCP
-- apply_migration); then committed as supabase/migrations/<N>_community_vote_integrity.sql
-- with its backups/applied_migrations.json entry (migration CLAUDE.md, draft-first).
-- The live state this was written against (read 2026-12-06, project dedsavbjuwgarrhphgnl):
-- three policies on community_reviews (insert own, read own, update own), grants for anon and
-- authenticated on the table (ALL privileges, the platform default), the trigger
-- trg_auto_approve_community (AFTER INSERT, untouched), reviewer_id nullable with
-- FK users(id) ON DELETE SET NULL (the account-deletion pseudonymisation of migration 049: the
-- SET NULL is an UPDATE run by the foreign-key action as the table owner, which the REVOKE below
-- does not affect), 7 votes, none by the owner of the item, none on a missing item.
-- An item whose owner column is NULL (a pseudonymised owner) has no owner to compare with: the
-- vote is accepted as today. An item that does not exist is refused (23503): live 2026-12-06 has
-- 0 votes on a missing item, the review list offers only existing items, and a vote on an item
-- deleted since the list was loaded is refused instead of stored uselessly.

SET LOCAL lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.refuse_own_community_vote()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_owner uuid;
  v_found boolean;
BEGIN
  IF NEW.reviewer_id IS NULL THEN
    RETURN NEW;
  END IF;
  IF NEW.item_type = 'food' THEN
    SELECT f.user_id INTO v_owner FROM public.user_custom_foods f WHERE f.id = NEW.item_id;
    v_found := FOUND;
  ELSIF NEW.item_type = 'exercise' THEN
    SELECT e.user_id INTO v_owner FROM public.user_custom_exercises e WHERE e.id = NEW.item_id;
    v_found := FOUND;
  ELSE
    RETURN NEW;  -- an unknown item_type is rejected by the CHECK constraint, which runs after BEFORE triggers
  END IF;
  IF NOT v_found THEN
    RAISE EXCEPTION 'community_reviews: the item does not exist' USING ERRCODE = '23503';
  END IF;
  IF v_owner IS NOT NULL AND v_owner = NEW.reviewer_id THEN
    RAISE EXCEPTION 'community_reviews: a reviewer cannot vote on their own item' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.refuse_own_community_vote() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.refuse_own_community_vote() TO service_role;

DROP TRIGGER IF EXISTS trg_refuse_own_community_vote ON public.community_reviews;
CREATE TRIGGER trg_refuse_own_community_vote
  BEFORE INSERT ON public.community_reviews
  FOR EACH ROW EXECUTE FUNCTION public.refuse_own_community_vote();

DROP POLICY IF EXISTS "Users can update own review" ON public.community_reviews;
REVOKE UPDATE ON public.community_reviews FROM anon, authenticated;

-- Rollback (inline, run by hand): back to the live state read 2026-12-06.
-- DROP TRIGGER IF EXISTS trg_refuse_own_community_vote ON public.community_reviews;
-- DROP FUNCTION IF EXISTS public.refuse_own_community_vote();
-- GRANT UPDATE ON public.community_reviews TO anon, authenticated;
-- CREATE POLICY "Users can update own review" ON public.community_reviews FOR UPDATE TO public USING ((SELECT auth.uid()) = reviewer_id) WITH CHECK ((SELECT auth.uid()) = reviewer_id);
