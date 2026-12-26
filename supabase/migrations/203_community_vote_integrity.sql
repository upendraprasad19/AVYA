-- Intent: programme OI-624 (founder decision 2026-12-06): community vote integrity. (1) A reviewer cannot vote on their OWN item: a BEFORE INSERT trigger on community_reviews (SECURITY DEFINER, so it can read the owner's row that RLS hides from the voter) refuses a vote whose reviewer_id equals the item's user_id in user_custom_foods (item_type food) or user_custom_exercises (item_type exercise). The trigger acts only when reviewer_id equals auth.uid(): a spoofed reviewer_id is left to the insert policy, so the trigger is no ownership or existence oracle for another user's id. (2) A vote on an item that does not exist is refused too: without that rule the owner-check is bypassed by voting FIRST on a uuid of the voter's choosing (the insert policy of user_custom_foods and user_custom_exercises lets a client pick the id) and creating the item afterwards. (3) Votes do not outlive their item: BEFORE INSERT and BEFORE UPDATE OF id triggers on user_custom_foods and user_custom_exercises delete the votes of an id that no item row holds yet, so a deleted-and-recreated (or re-id'd) item starts with no votes and no old vote of its new owner. (4) A vote is immutable after insert: UPDATE on community_reviews is revoked from anon and authenticated (the privilege check runs before any row-level policy, so the leftover policy "Users can update own review" is inert; it is deliberately NOT dropped: any DROP POLICY takes ACCESS EXCLUSIVE locks on 23 live auth, realtime and storage tables). (5) The client roles lose DELETE on public.users: the live policy users_delete_own let ONE account delete its own users row, which sets its items' user_id and its votes' reviewer_id to NULL by FK action (every FK touching this surface is ON DELETE SET NULL), after which its own items count as 'no owner' (the vote trigger now refuses a vote on those too) and its votes no longer collide on UNIQUE (reviewer_id, item_type, item_id): ten cycles of delete row, insert row, vote approve gave ten approves on its own item from one account (round 3, seat F, reproduced). Account deletion runs in the delete-account Edge Function with the service role (auth.admin.deleteUser; the public.users row goes by the FK from auth.users, run as the table owner), so no client path deletes that row. Nothing else changes: the AFTER INSERT approval trigger and its function are untouched; no existing row is written.
-- Destructive?: no   -- no data is read, written or lost; two functions, five triggers and two revoked privileges; no DROP of any kind, so none of the supautils auth-table locks
-- Rollback strategy: inline   -- the last block of this file drops the five triggers and two functions and re-grants UPDATE and DELETE (nothing else depends on them); it runs as ONE transaction with its own lock_timeout
-- Linked diagnose-doc: docs/diagnoses/2026-12-06-community-vote-integrity-02f70d.md (plan docs/plans/community-vote-integrity.md)

-- DRAFT until the founder's go (CLAUDE.md 4.3): rehearsed in a local database by
-- test/sql/community_vote_integrity_local.sh; applied through MCP apply_migration (the whole
-- body is ONE DO block, so it commits or rolls back together and SET LOCAL lock_timeout holds
-- whatever apply_migration does with the file: migration 154's technique); then committed as supabase/migrations/<N>_community_vote_integrity.sql
-- with its backups/applied_migrations.json entry (migration CLAUDE.md, draft-first).
-- LOCKS (measured in the harness, supautils loaded): CREATE OR REPLACE FUNCTION, CREATE OR REPLACE
-- TRIGGER and REVOKE hold NO ACCESS EXCLUSIVE lock; the three triggers take SHARE ROW EXCLUSIVE on
-- their own table (community_reviews, user_custom_foods, user_custom_exercises), which waits for
-- running writers of that table and queues later ones behind it: at most lock_timeout = 5s, then the
-- whole block rolls back and is retried. The file has no DROP POLICY and no DROP TRIGGER on purpose:
-- supautils (supautils.policy_grants and supautils.drop_trigger_grants, 24 tables, 23 of them live,
-- incl. storage.objects, auth.sessions and auth.users) takes ACCESS EXCLUSIVE on all of them for ANY
-- DROP POLICY / DROP TRIGGER, even IF EXISTS (migration 154's header: deadlock risk with GoTrue).
-- The inline ROLLBACK block below does contain DROP TRIGGER: run it off-peak, as the single
-- transaction it is written as.
-- Do not apply between 20:25 and 20:40 UTC: promote_community_item_daily and morning_alert_generate
-- both run at 20:30 UTC (02:00 IST); the promote job reads community_reviews.
-- The live state this was written against (read 2026-12-06, project dedsavbjuwgarrhphgnl):
-- three policies on community_reviews (insert own, read own, update own), grants for anon and
-- authenticated on the table (ALL privileges, the platform default), the trigger
-- trg_auto_approve_community (AFTER INSERT, untouched), reviewer_id nullable with
-- FK users(id) ON DELETE SET NULL (the account-deletion pseudonymisation of migration 049: the
-- SET NULL is an UPDATE run by the foreign-key action as the table owner, which the REVOKE below
-- does not affect), 7 votes, none by the owner of the item, none on a missing item. The owner
-- tables each carry one trigger, trg_suppress_redundant_updates (BEFORE UPDATE), which this file
-- does not touch. auth.uid() is the live coalesce(request.jwt.claim.sub, request.jwt.claims->>'sub').
-- public.users: RLS on, policies users_select_own / users_insert_own / users_update_own / users_delete_own
-- (all auth.uid() = id), ALL table privileges for anon and authenticated, no trigger; the foreign keys
-- that reference it are CASCADE (the user's own data tables) or SET NULL (user_custom_foods,
-- user_custom_exercises, community_reviews, food_corrections, promo_code_uses, subscription_events,
-- referral_redemptions). The policy users_delete_own is left in place, inert behind the revoked privilege.
-- An item that does not exist, or whose owner column is NULL (a pseudonymised owner after a real
-- account deletion), is refused (23503): live 2026-12-06 has 0 votes on a missing item and 0 NULL-owner
-- items, the review list offers neither (get-community-review-items filters user_id <> caller, which
-- is never true for NULL), and the own-vote rule must not depend on HOW an owner became NULL (round 3,
-- seat G: with it accepted, any route that NULLs an owner would reopen the self-approval).
-- TRUSTED PATHS: a statement run without a user JWT (service_role, a postgres session, a logical
-- restore) has auth.uid() NULL, differs from any reviewer_id, and so passes the vote trigger
-- unchecked. The purge triggers fire for every role: a restore of items AFTER their votes would
-- purge those votes; restore the owner tables first (or set session_replication_role = replica).
-- KNOWN LIMIT (OI-619), stated plainly: until the owner's own UPDATE of approved /
-- approved_for_library is closed, a hostile client with ONE account can set that column itself in
-- one request, so this migration protects nothing against it; it makes the vote TALLY honest (an
-- owner's vote no longer counts, a vote cannot be rewritten, ids cannot carry votes over), not the
-- column the tally feeds. Both fixes are needed for an item to be safe.

DO $mig$
BEGIN
SET LOCAL lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public.refuse_own_community_vote()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_owner uuid;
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
  -- FOR KEY SHARE: read the item row WITH a lock, so that a concurrent DELETE or id UPDATE of it
  -- (which holds a conflicting lock until it commits) is waited for, and READ COMMITTED then
  -- re-reads the row as gone. A plain SELECT would still see a row whose delete is in flight, accept
  -- the vote, and let the voter re-create the id under the committed vote (round 2, seat B).
  IF NEW.item_type = 'food' THEN
    SELECT f.user_id INTO v_owner FROM public.user_custom_foods f WHERE f.id = NEW.item_id FOR KEY SHARE;
  ELSIF NEW.item_type = 'exercise' THEN
    SELECT e.user_id INTO v_owner FROM public.user_custom_exercises e WHERE e.id = NEW.item_id FOR KEY SHARE;
  ELSE
    RETURN NEW;  -- an unknown item_type is rejected by the CHECK constraint, which runs after BEFORE triggers
  END IF;
  -- No row leaves v_owner NULL (SELECT INTO without STRICT), the same as a row whose owner is NULL: one refusal.
  IF v_owner IS NULL THEN
    RAISE EXCEPTION 'community_reviews: the item does not exist or has no owner' USING ERRCODE = '23503';
  END IF;
  IF v_owner = NEW.reviewer_id THEN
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
  -- FOR KEY SHARE for the same reason as in refuse_own_community_vote: a delete or id update of the
  -- item that is still in flight must be waited for, not read as 'the row still exists'.
  IF v_type = 'food' THEN
    PERFORM 1 FROM public.user_custom_foods f WHERE f.id = NEW.id FOR KEY SHARE;
    v_exists := FOUND;
  ELSIF v_type = 'exercise' THEN
    PERFORM 1 FROM public.user_custom_exercises e WHERE e.id = NEW.id FOR KEY SHARE;
    v_exists := FOUND;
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

REVOKE DELETE ON public.users FROM anon, authenticated;
REVOKE UPDATE ON public.community_reviews FROM anon, authenticated;
END
$mig$;

-- Rollback (inline, run by hand): back to the live state read 2026-12-06. One transaction, capped.
-- BEGIN;
-- SET LOCAL lock_timeout = '5s';
-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_ins ON public.user_custom_foods;
-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_id ON public.user_custom_foods;
-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_ins ON public.user_custom_exercises;
-- DROP TRIGGER IF EXISTS trg_purge_orphan_votes_id ON public.user_custom_exercises;
-- DROP TRIGGER IF EXISTS trg_refuse_own_community_vote ON public.community_reviews;
-- DROP FUNCTION IF EXISTS public.purge_orphan_community_votes();
-- DROP FUNCTION IF EXISTS public.refuse_own_community_vote();
-- GRANT UPDATE ON public.community_reviews TO anon, authenticated;
-- GRANT DELETE ON public.users TO anon, authenticated;
-- COMMIT;
