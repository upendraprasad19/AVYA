-- Intent: public.user_day_cards, one row per user with what Home shows for the coming workout days (name, minutes, first exercise), and public.record_day_cards(), which replaces the caller's row
-- Destructive?: no   -- a new table, its policies and a new function; no existing table, row, column or grant is altered
-- Rollback strategy: inline   -- reverse DDL commented at the end; the client treats a missing function as "not there yet" and stays silent
-- Linked diagnose-doc: n/a   -- first month piece 2a-1, docs/plans/2026-12-29-first-month-2a1-day-cards.md

-- The app computes these numbers; the server only repeats them in the early workout message (CLAUDE.md rule 25).
-- Safe to run twice.

DO $mig$
DECLARE
  p text;
BEGIN
  -- The foreign key locks public.users while it is added: give up after 5 s instead of queueing app queries behind it.
  SET LOCAL lock_timeout = '5s';

  -- days: {"2026-12-30": {"w": "Push", "m": 48, "x": "Bench Press"}}. The size is of the text, not of the stored
  -- (compressed) value.
  CREATE TABLE IF NOT EXISTS public.user_day_cards (
    user_id    uuid        PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
    days       jsonb       NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT user_day_cards_days_check CHECK (jsonb_typeof(days) = 'object' AND octet_length(days::text) <= 8192)
  );

  -- A new table gets every privilege for anon and authenticated by default: take all back first.
  ALTER TABLE public.user_day_cards ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.user_day_cards FROM PUBLIC, anon, authenticated;
  GRANT SELECT ON TABLE public.user_day_cards TO authenticated;
  GRANT INSERT (user_id, days, updated_at), UPDATE (days, updated_at) ON TABLE public.user_day_cards TO authenticated;

  DROP POLICY IF EXISTS user_day_cards_select_own ON public.user_day_cards;
  CREATE POLICY user_day_cards_select_own ON public.user_day_cards
    FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);
  DROP POLICY IF EXISTS user_day_cards_insert_own ON public.user_day_cards;
  CREATE POLICY user_day_cards_insert_own ON public.user_day_cards
    FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id);
  DROP POLICY IF EXISTS user_day_cards_update_own ON public.user_day_cards;
  CREATE POLICY user_day_cards_update_own ON public.user_day_cards
    FOR UPDATE TO authenticated USING ((SELECT auth.uid()) = user_id) WITH CHECK ((SELECT auth.uid()) = user_id);

  -- Runs with the caller's rights: it can do nothing the caller could not. The account is auth.uid(), never a parameter.
  CREATE OR REPLACE FUNCTION public.record_day_cards(p_days jsonb)
  RETURNS boolean
  LANGUAGE plpgsql
  SECURITY INVOKER
  SET search_path = ''
  AS $fn$
  DECLARE
    v_uid uuid := auth.uid();
  BEGIN
    IF v_uid IS NULL THEN
      RAISE EXCEPTION USING errcode = '28000', message = 'no authenticated user';
    END IF;
    INSERT INTO public.user_day_cards AS c (user_id, days, updated_at)
    VALUES (v_uid, p_days, now())
    ON CONFLICT (user_id) DO UPDATE SET days = excluded.days, updated_at = excluded.updated_at;
    RETURN true;
  END
  $fn$;

  REVOKE ALL ON FUNCTION public.record_day_cards(jsonb) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.record_day_cards(jsonb) TO authenticated;

  -- What depends on the project and not on this file: assert it.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    IF has_table_privilege('anon', 'public.user_day_cards', p) THEN
      RAISE EXCEPTION 'user_day_cards: anon holds %', p;
    END IF;
    -- INSERT and UPDATE are granted by column, which has_table_privilege does not count.
    IF has_table_privilege('authenticated', 'public.user_day_cards', p) <> (p = 'SELECT') THEN
      RAISE EXCEPTION 'user_day_cards: authenticated privilege % is wrong', p;
    END IF;
  END LOOP;
  IF NOT has_table_privilege('service_role', 'public.user_day_cards', 'SELECT') THEN
    RAISE EXCEPTION 'user_day_cards: service_role may not read';
  END IF;
  IF has_function_privilege('anon', 'public.record_day_cards(jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'record_day_cards: anon may execute';
  END IF;
END
$mig$;

-- Rollback (commented):
-- DROP FUNCTION public.record_day_cards(jsonb);
-- DROP TABLE public.user_day_cards;
