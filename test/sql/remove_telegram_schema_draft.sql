-- Intent: OI-683 - drop the cloud schema of the Telegram coach channel (dropped by the founder 2026-11-04, removed completely 2026-12-13): table telegram_connections and columns users.telegram_chat_id / users.telegram_connected. The founder-operations Telegram bot reads none of them.
-- Destructive?: yes   -- one table and two columns; the guard below refuses to run while any of them holds data
-- Rollback strategy: inline   -- the reverse DDL is at the end of this file (schema only; there is no data to restore)
-- Linked diagnose-doc: n/a   -- removal of a dropped feature; plan docs/plans/2026-12-13-remove-telegram-coach.md

-- DRAFT. Not applied. It moves to supabase/migrations/ (number from scripts/mint_migration.sh) only
-- in the commit that applies it, after the founder's go. Rehearsal: test/sql/remove_telegram_schema_local.sh.

BEGIN;
SET LOCAL lock_timeout = '5s';

DO $$
BEGIN
  IF to_regclass('public.telegram_connections') IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM public.telegram_connections) THEN
      RAISE EXCEPTION 'telegram_connections holds rows: review them before dropping';
    END IF;
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema = 'public' AND table_name = 'users' AND column_name = 'telegram_connected') THEN
    IF EXISTS (SELECT 1 FROM public.users WHERE telegram_connected OR telegram_chat_id IS NOT NULL) THEN
      RAISE EXCEPTION 'users hold Telegram links: review them before dropping';
    END IF;
  END IF;
END
$$;

-- No CASCADE: an unexpected dependent object stops the apply. Policies and the index go with the table.
DROP TABLE IF EXISTS public.telegram_connections;

ALTER TABLE public.users
  DROP COLUMN IF EXISTS telegram_chat_id,
  DROP COLUMN IF EXISTS telegram_connected;

COMMIT;

-- Reverse (migrations 001, 006, 008, 055, 100):
--   ALTER TABLE public.users ADD COLUMN telegram_chat_id text, ADD COLUMN telegram_connected bool DEFAULT false;
--   CREATE TABLE public.telegram_connections (
--     id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
--     user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
--     phone text, chat_id text, connected_at timestamptz DEFAULT now(), is_active bool DEFAULT true,
--     CONSTRAINT telegram_connections_user_id_unique UNIQUE (user_id));
--   CREATE INDEX idx_telegram_connections_user_id ON public.telegram_connections(user_id);
--   ALTER TABLE public.telegram_connections ENABLE ROW LEVEL SECURITY;
--   CREATE POLICY telegram_connections_select_own ON public.telegram_connections FOR SELECT USING ((select auth.uid()) = user_id);
--   CREATE POLICY telegram_connections_insert_own ON public.telegram_connections FOR INSERT WITH CHECK ((select auth.uid()) = user_id);
--   CREATE POLICY telegram_connections_update_own ON public.telegram_connections FOR UPDATE USING ((select auth.uid()) = user_id) WITH CHECK ((select auth.uid()) = user_id);
--   CREATE POLICY telegram_connections_delete_own ON public.telegram_connections FOR DELETE USING ((select auth.uid()) = user_id);
--   CREATE POLICY users_own_telegram ON public.telegram_connections FOR ALL USING (auth.uid() = user_id);
