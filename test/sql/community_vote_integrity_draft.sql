-- Intent: programme OI-624 (founder decision 2026-12-06): community vote integrity. (1) A reviewer cannot vote on their OWN item: a BEFORE INSERT trigger on community_reviews (SECURITY DEFINER, so it can read the owner's row that RLS hides from the voter) refuses a vote whose reviewer_id equals the item's user_id in user_custom_foods (item_type food) or user_custom_exercises (item_type exercise). The trigger acts only when reviewer_id equals auth.uid(): a spoofed reviewer_id is left to the insert policy, so the trigger is no ownership or existence oracle for another user's id. (2) A vote on an item that does not exist is refused too: without that rule the owner-check is bypassed by voting FIRST on a uuid of the voter's choosing (the insert policy of user_custom_foods and user_custom_exercises lets a client pick the id) and creating the item afterwards. (3) Votes do not outlive their item: BEFORE INSERT and BEFORE UPDATE OF id triggers on user_custom_foods and user_custom_exercises delete the votes of an id that no item row holds yet, so a deleted-and-recreated (or re-id'd) item starts with no votes and no old vote of its new owner. (4) A vote is immutable after insert: the policy "Users can update own review" is dropped and UPDATE on community_reviews is revoked from anon and authenticated. Nothing else changes: the AFTER INSERT approval trigger and its function are untouched; no existing row is written.
-- Destructive?: yes   -- the block contains DROP POLICY IF EXISTS (the migration 154 precedent tags that yes: no data is read, written or lost, but supautils takes ACCESS EXCLUSIVE locks on auth, realtime and storage tables for any DROP POLICY, so the founder chooses a branch dry run or the always-aborting prod dry run and signs off before the apply)
-- Rollback strategy: inline   -- the last block of this file recreates the policy, re-grants UPDATE and drops the five triggers and two functions (nothing else depends on them)
-- Linked diagnose-doc: docs/diagnoses/2026-12-06-community-vote-integrity-02f70d.md (plan docs/plans/community-vote-integrity.md)

-- DRAFT until the founder's go (CLAUDE.md 4.3): rehearsed in a local database by
-- test/sql/community_vote_integrity_local.sh; applied as one transaction (MCP
-- apply_migration); then committed as supabase/migrations/<N>_community_vote_integrity.sql
-- with its backups/applied_migrations.json entry (migration CLAUDE.md, draft-first).
-- Apply off-peak. LOCKS: CREATE OR REPLACE TRIGGER takes SHARE ROW EXCLUSIVE on its own table
-- only (community_reviews, user_custom_foods, user_custom_exercises); REVOKE takes no lock on the
-- auth schema. DROP POLICY is the one statement that does: the supautils hook takes ACCESS
-- EXCLUSIVE on the auth, realtime and storage tables (migration 154 header: deadlock risk with
-- GoTrue), so it is the LAST statement and lock_timeout = 5s turns a blocked apply into a
-- rolled-back, retryable one (the transaction holds only the earlier, table-local locks until then).
-- The live state this was written against (read 2026-12-06, project dedsavbjuwgarrhphgnl):
-- three policies on community_reviews (insert own, read own, update own), grants for anon and
-- authenticated on the table (ALL privileges, the platform default), the trigger
-- trg_auto_approve_community (AFTER INSERT, untouched), reviewer_id nullable with
-- FK users(id) ON DELETE SET NULL (the account-deletion pseudonymisation of migration 049: the
-- SET NULL is an UPDATE run by the foreign-key action as the table owner, which the REVOKE below
-- does not affect), 7 votes, none by the owner of the item, none on a missing item. The owner
-- tables each carry one trigger, trg_suppress_redundant_updates (BEFORE UPDATE), which this file
-- does not touch. auth.uid() is the live coalesce(request.jwt.claim.sub, request.jwt.claims->>'sub').
-- An item whose owner column is NULL (a pseudonymised owner) has no owner to compare with: the
-- vote is accepted as today. An item that does not exist is refused (23503): live 2026-12-06 has
-- 0 votes on a missing item, the review list offers only existing items, and a vote on an item
-- deleted since the list was loaded is refused instead of stored uselessly.
-- TRUSTED PATHS: a statement run without a user JWT (service_role, a postgres session, a logical
-- restore) has auth.uid() NULL, differs from any reviewer_id, and so passes the vote trigger
-- unchecked. The purge triggers fire for every role: a restore of items AFTER their votes would
-- purge those votes; restore the owner tables first (or set session_replication_role = replica).
-- KNOWN LIMIT (OI-619): until the owner's UPDATE of approved / approved_for_library is closed, an
-- owner can approve their own item directly; this migration makes the vote tally honest, not the
-- column it feeds.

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
  -- Only a user's own vote is judged here. Any other reviewer_id (a spoof, or a trusted path with no
  -- JWT) returns first, so this trigger never answers "does that item exist / is that id its owner"
  -- for a caller who cannot pass the insert policy anyway (a BEFORE trigger runs before RLS).
  IF auth.uid() IS DISTINCT FROM NEW.reviewer_id THEN
    RETURN NEW;
  END IF;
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

CREATE OR REPLACE FUNCTION public.purge_orphan_community_votes()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_type text := TG_ARGV[0];
  v_exists boolean;
BEGIN
  -- Votes belong to the item that held the id when they were cast. A row that takes an id no item
  -- row holds (a new item, or an id update) must not inherit votes left behind by an earlier item.
  -- An id that an item already holds is left alone: a sync upsert of an existing item fires this
  -- BEFORE INSERT trigger too, and must not wipe its votes.
  IF v_type = 'food' THEN
    v_exists := EXISTS (SELECT 1 FROM public.user_custom_foods f WHERE f.id = NEW.id);
  ELSIF v_type = 'exercise' THEN
    v_exists := EXISTS (SELECT 1 FROM public.user_custom_exercises e WHERE e.id = NEW.id);
  ELSE
    RETURN NEW;
  END IF;
  IF NOT v_exists THEN
    DELETE FROM public.community_reviews r WHERE r.item_type = v_type AND r.item_id = NEW.id;
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.purge_orphan_community_votes() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.purge_orphan_community_votes() TO service_role;

CREATE OR REPLACE TRIGGER trg_refuse_own_community_vote
  BEFORE INSERT ON public.community_reviews
  FOR EACH ROW EXECUTE FUNCTION public.refuse_own_community_vote();

CREATE OR REPLACE TRIGGER trg_purge_orphan_votes_ins
  BEFORE INSERT ON public.user_custom_foods
  FOR EACH ROW EXECUTE FUNCTION public.purge_orphan_community_votes('food');
CREATE OR REPLACE TRIGGER trg_purge_orphan_votes_id
  BEFORE UPDATE OF id ON public.user_custom_foods
  FOR EACH ROW WHEN (OLD.id IS DISTINCT FROM NEW.id)
  EXECUTE FUNCTION public.purge_orphan_community_votes('food');
CREATE OR REPLACE TRIGGER trg_purge_orphan_votes_ins
  BEFORE INSERT ON public.user_custom_exercises
  FOR EACH ROW EXECUTE FUNCTION public.purge_orphan_community_votes('exercise');
CREATE OR REPLACE TRIGGER trg_purge_orphan_votes_id
  BEFORE UPDATE OF id ON public.user_custom_exercises
  FOR EACH ROW WHEN (OLD.id IS DISTINCT FROM NEW.id)
  EXECUTE FUNCTION public.purge_orphan_community_votes('exercise');

REVOKE UPDATE ON public.community_reviews FROM anon, authenticated;
DROP POLICY IF EXISTS "Users can update own review" ON public.community_reviews;

-- Rollback (inline, run by hand): back to the live state read 2026-12-06.
-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_ins ON public.user_custom_foods;
-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_id ON public.user_custom_foods;
-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_ins ON public.user_custom_exercises;
-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_id ON public.user_custom_exercises;
-- DROP TRIGGER IF EXISTS trg_refuse_own_community_vote ON public.community_reviews;
-- DROP FUNCTION IF EXISTS public.purge_orphan_community_votes();
-- DROP FUNCTION IF EXISTS public.refuse_own_community_vote();
-- GRANT UPDATE ON public.community_reviews TO anon, authenticated;
-- CREATE POLICY "Users can update own review" ON public.community_reviews FOR UPDATE TO public USING ((SELECT auth.uid()) = reviewer_id) WITH CHECK ((SELECT auth.uid()) = reviewer_id);
