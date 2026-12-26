-- Intent: Let an account that holds logged meals be deleted again: the two trigger functions on nutrition_logs and nutrition_log_items step aside for the sign-in service's own role (OI-752).
-- Destructive?: no   -- two CREATE OR REPLACE FUNCTION; each gets one early return, the one for the meals loses its guard on the depth. No table, row, grant, policy or trigger changes.
-- Rollback strategy: inline   -- the bodies of migration 181 stand at the end of this file
-- Linked diagnose-doc: c752d4   -- docs/diagnoses/2026-12-25-account-with-meals-cannot-be-deleted-c752d4.md

-- ---------------------------------------------------------------------
-- Plan docs/plans/delete-account-with-meals.md.
--
-- delete-account ends in auth.admin.deleteUser: GoTrue runs DELETE FROM auth.users as
-- supabase_auth_admin and the foreign keys take the user's rows along. The cascaded
-- DELETE itself runs as the owner of the table, but the AFTER triggers of its rows are
-- queued to GoTrue's own statement: they run as supabase_auth_admin, at depth 1.
-- Migration 181 put two such triggers on meals. The one on the foods updates
-- nutrition_logs, the one on the meals (nutrition_logs_tombstone_trg) asks public.users;
-- that role has neither right, so every account with a meal answered 42501 and stayed.
-- The guard "pg_trigger_depth() > 1" of the second is never true in a cascade and goes.
--
-- Both keep the caller's rights. With the owner's rights the deletion would work too, but
-- every user's write would then run past the policies of nutrition_logs, for the sake of
-- one statement of one role that has nothing to do here.
-- ---------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.nutrition_log_items_rev_trg()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
BEGIN
  -- An account is being deleted: the sign-in service does that under its own role,
  -- which may neither read nor write our tables. The rows go with their user, so
  -- there is no revision to raise. That role touches meals at no other time.
  IF current_user = 'supabase_auth_admin' THEN
    RETURN NULL;
  END IF;
  IF coalesce(current_setting('app.nutrition_rpc', true), '') = 'on' THEN
    RETURN NULL;
  END IF;
  -- The explicit rev change defeats the redundant-update suppression when
  -- entries is already null; the parent trigger then sees NEW.rev <> OLD.rev
  -- and does not bump a second time.
  IF TG_OP = 'DELETE' THEN
    UPDATE public.nutrition_logs SET rev = rev + 1, entries = NULL WHERE id = OLD.log_id;
  ELSE
    UPDATE public.nutrition_logs SET rev = rev + 1, entries = NULL WHERE id = NEW.log_id;
    IF TG_OP = 'UPDATE' AND OLD.log_id IS DISTINCT FROM NEW.log_id THEN
      UPDATE public.nutrition_logs SET rev = rev + 1, entries = NULL WHERE id = OLD.log_id;
    END IF;
  END IF;
  RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION public.nutrition_logs_tombstone_trg()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $$
BEGIN
  -- An account is being deleted: the sign-in service does that under its own role,
  -- which may neither read nor write our tables. The rows go with their user, so
  -- there is no other device to tell. That role touches meals at no other time.
  IF current_user = 'supabase_auth_admin' THEN
    RETURN NULL;
  END IF;
  IF coalesce(current_setting('app.nutrition_rpc', true), '') = 'on' THEN
    RETURN NULL;
  END IF;
  -- An account deleted by a role that may read users (the SQL editor): the marker's
  -- link to a user who is gone would fail.
  IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = OLD.user_id) THEN
    RETURN NULL;
  END IF;
  INSERT INTO public.nutrition_slot_tombstones (
    user_id, date, meal_type, rev, legacy_rev, deleted_at)
  VALUES (OLD.user_id, OLD.date, OLD.meal_type, OLD.rev + 1, OLD.rev + 1, clock_timestamp())
  ON CONFLICT (user_id, date, meal_type) DO UPDATE SET
    rev = EXCLUDED.rev,
    legacy_rev = EXCLUDED.legacy_rev,
    deleted_at = clock_timestamp();
  RETURN NULL;
END;
$$;

-- Rollback (accounts with meals cannot be deleted again after it):
-- CREATE OR REPLACE FUNCTION public.nutrition_log_items_rev_trg()
-- RETURNS trigger
-- LANGUAGE plpgsql
-- SECURITY INVOKER
-- SET search_path = public
-- AS $$
-- BEGIN
--   IF coalesce(current_setting('app.nutrition_rpc', true), '') = 'on' THEN
--     RETURN NULL;
--   END IF;
--   -- The explicit rev change defeats the redundant-update suppression when
--   -- entries is already null; the parent trigger then sees NEW.rev <> OLD.rev
--   -- and does not bump a second time.
--   IF TG_OP = 'DELETE' THEN
--     UPDATE public.nutrition_logs SET rev = rev + 1, entries = NULL WHERE id = OLD.log_id;
--   ELSE
--     UPDATE public.nutrition_logs SET rev = rev + 1, entries = NULL WHERE id = NEW.log_id;
--     IF TG_OP = 'UPDATE' AND OLD.log_id IS DISTINCT FROM NEW.log_id THEN
--       UPDATE public.nutrition_logs SET rev = rev + 1, entries = NULL WHERE id = OLD.log_id;
--     END IF;
--   END IF;
--   RETURN NULL;
-- END;
-- $$;
-- CREATE OR REPLACE FUNCTION public.nutrition_logs_tombstone_trg()
-- RETURNS trigger
-- LANGUAGE plpgsql
-- SECURITY INVOKER
-- SET search_path = public
-- AS $$
-- BEGIN
--   IF coalesce(current_setting('app.nutrition_rpc', true), '') = 'on' THEN
--     RETURN NULL;
--   END IF;
--   -- A cascade (account deletion: auth.users -> public.users -> nutrition_logs)
--   -- must not insert a tombstone: its FK to users would raise 23503.
--   IF pg_trigger_depth() > 1 THEN
--     RETURN NULL;
--   END IF;
--   IF NOT EXISTS (SELECT 1 FROM public.users WHERE id = OLD.user_id) THEN
--     RETURN NULL;
--   END IF;
--   INSERT INTO public.nutrition_slot_tombstones (
--     user_id, date, meal_type, rev, legacy_rev, deleted_at)
--   VALUES (OLD.user_id, OLD.date, OLD.meal_type, OLD.rev + 1, OLD.rev + 1, clock_timestamp())
--   ON CONFLICT (user_id, date, meal_type) DO UPDATE SET
--     rev = EXCLUDED.rev,
--     legacy_rev = EXCLUDED.legacy_rev,
--     deleted_at = clock_timestamp();
--   RETURN NULL;
-- END;
-- $$;
