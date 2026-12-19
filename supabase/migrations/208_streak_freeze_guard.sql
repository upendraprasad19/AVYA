-- Intent: OI-674 - once settle_streak_freezes owns a user_progress row, a DIRECT client write (PATCH, upsert, delete by `authenticated` or `anon`) can no longer change its streak-freeze columns, ownership flag, gap date or version.
-- Destructive?: no   -- one new trigger function and one trigger on public.user_progress; no column, no row and no existing function changes
-- Rollback strategy: inline   -- DROP TRIGGER user_progress_guard_freezes ON public.user_progress; DROP FUNCTION public._user_progress_guard_freezes();
-- Linked diagnose-doc: 7e4b1d   -- deep review docs/audit/2026-12-11-hermes-streak-freeze-server-settle.md (findings H-01, H-02, H-03, H-23, H-25)

-- WHY (Hermes pass of PR 501, lenses L22/L23/L37).
-- Migration 207 made settle_streak_freezes the one writer of the freeze columns and made
-- update_streak_progress refuse an owned row. One door stayed open: RLS user_progress_update_own
-- lets the signed-in user PATCH (or upsert) their own row, and
--   * an OLDER build upserts streak_freezes_first_pro_grant_done = true itself, which on an owned
--     row would stop the server's first-PRO grant for good;
--   * a crafted request can set the count, the ledger, the weekly stamp, the ownership flag or the
--     gap date, or raise streak_progress_version to the bigint maximum, after which every settle
--     call fails at "version + 1" (the account's freezes stop moving).
--
-- This file adds ONE trigger on public.user_progress. It fires only for a statement run directly
-- as `authenticated` or `anon` (the WHEN clause reads current_user: inside the SECURITY DEFINER
-- functions, and for the service role, it is another role, so server code is not touched). It
-- silently keeps the stored value (no error: an older build's whole-row upsert must not fail):
--   * always: streak_freezes_server_owned, streak_freezes_last_gap_reset (INSERT: false / NULL);
--   * on a server-owned row while the switch streak_settle_config.enabled is on: the count, the
--     ledger, the weekly stamp and the first-PRO flag;
--   * streak_progress_version (the lock token the server functions assign): an UPDATE keeps the
--     stored value, an INSERT is held inside 0 .. 1e12.
-- And it REFUSES (42501) a direct DELETE of a server-owned row while the switch is on: delete, then
-- insert again, would hand the row back to the old path with a ledger, stamp and flag of the
-- client's choosing. No app build deletes this row; account deletion runs as the service role.
-- With the switch off the four freeze columns are writable again (the old device path's rollback).
-- A row that is not server-owned yet is left to the old path, as before.
--
-- Local proof: test/sql/streak_settle_local.sh, cases G0-G13.
-- Additive and idempotent. Rollback: DROP TRIGGER user_progress_guard_freezes ON public.user_progress;
--                                    DROP FUNCTION public._user_progress_guard_freezes();

BEGIN;
SET LOCAL lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public._user_progress_guard_freezes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  c_version_max constant bigint := 1000000000000;
BEGIN
  IF TG_OP = 'DELETE' THEN
    IF OLD.streak_freezes_server_owned
       AND EXISTS (SELECT 1 FROM public.streak_settle_config c WHERE c.id AND c.enabled) THEN
      RAISE EXCEPTION 'a server-owned progress row cannot be deleted by a client'
        USING ERRCODE = '42501';
    END IF;
    RETURN OLD;
  END IF;
  IF TG_OP = 'INSERT' THEN
    NEW.streak_freezes_server_owned := false;
    NEW.streak_freezes_last_gap_reset := NULL;
    IF NEW.streak_progress_version > c_version_max THEN
      NEW.streak_progress_version := c_version_max;
    ELSIF NEW.streak_progress_version < 0 THEN
      NEW.streak_progress_version := 0;
    END IF;
  ELSE
    NEW.streak_progress_version := OLD.streak_progress_version;
    NEW.streak_freezes_server_owned := OLD.streak_freezes_server_owned;
    NEW.streak_freezes_last_gap_reset := OLD.streak_freezes_last_gap_reset;
    IF OLD.streak_freezes_server_owned
       AND EXISTS (SELECT 1 FROM public.streak_settle_config s WHERE s.id AND s.enabled) THEN
      NEW.streak_freezes_available := OLD.streak_freezes_available;
      NEW.streak_freezes_used_dates := OLD.streak_freezes_used_dates;
      NEW.streak_freezes_last_refill := OLD.streak_freezes_last_refill;
      NEW.streak_freezes_first_pro_grant_done := OLD.streak_freezes_first_pro_grant_done;
    END IF;
  END IF;
  RETURN NEW;
END;
$fn$;

REVOKE ALL ON FUNCTION public._user_progress_guard_freezes() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS user_progress_guard_freezes ON public.user_progress;
CREATE TRIGGER user_progress_guard_freezes
  BEFORE INSERT OR UPDATE OR DELETE ON public.user_progress
  FOR EACH ROW
  WHEN (current_user IN ('authenticated', 'anon'))
  EXECUTE FUNCTION public._user_progress_guard_freezes();

COMMIT;
