-- Intent: public.user_weekly_aims, one row per account that took a weekly aim in the Sunday recap: its aims by the Monday they start, and public.record_weekly_aims(), which adds the caller's aims and returns the stored ones
-- Destructive?: no   -- a new table, its policies and a new function; no existing table, row, column or grant is altered
-- Rollback strategy: inline   -- reverse DDL commented at the end; the client treats a missing function as "not there yet" and stays silent
-- Linked diagnose-doc: n/a   -- first month piece 5, docs/plans/2026-12-29-first-month-5-sunday-recap.md

-- Safe to run twice.

DO $mig$
DECLARE
  p text;
BEGIN
  -- The foreign key locks public.users while it is added: give up after 5 s instead of queueing app queries behind it.
  SET LOCAL lock_timeout = '5s';

  -- aims: {"2027-01-04": {"k": "protein", "g": 4}, "2027-01-11": {"k": "workout", "g": 1, "d": "2027-01-11", "n": "Push"}}.
  -- An aim that was taken is not changed; the eight newest weeks are kept.
  CREATE TABLE IF NOT EXISTS public.user_weekly_aims (
    user_id    uuid        PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
    aims       jsonb       NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT user_weekly_aims_aims_check CHECK (jsonb_typeof(aims) = 'object' AND octet_length(aims::text) <= 4096)
  );

  -- A new table gets every privilege for anon and authenticated by default: take all back first.
  ALTER TABLE public.user_weekly_aims ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.user_weekly_aims FROM PUBLIC, anon, authenticated;
  GRANT SELECT ON TABLE public.user_weekly_aims TO authenticated;
  GRANT INSERT (user_id, aims, updated_at), UPDATE (aims, updated_at) ON TABLE public.user_weekly_aims TO authenticated;

  DROP POLICY IF EXISTS user_weekly_aims_select_own ON public.user_weekly_aims;
  CREATE POLICY user_weekly_aims_select_own ON public.user_weekly_aims
    FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);
  DROP POLICY IF EXISTS user_weekly_aims_insert_own ON public.user_weekly_aims;
  CREATE POLICY user_weekly_aims_insert_own ON public.user_weekly_aims
    FOR INSERT TO authenticated WITH CHECK ((SELECT auth.uid()) = user_id);
  DROP POLICY IF EXISTS user_weekly_aims_update_own ON public.user_weekly_aims;
  CREATE POLICY user_weekly_aims_update_own ON public.user_weekly_aims
    FOR UPDATE TO authenticated USING ((SELECT auth.uid()) = user_id) WITH CHECK ((SELECT auth.uid()) = user_id);

  -- Runs with the caller's rights: it can do nothing the caller could not. The account is auth.uid(), never a parameter.
  CREATE OR REPLACE FUNCTION public.record_weekly_aims(p_aims jsonb)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY INVOKER
  SET search_path = ''
  AS $fn$
  DECLARE
    v_uid  uuid := auth.uid();
    v_new  jsonb;
    v_aims jsonb;
  BEGIN
    IF v_uid IS NULL THEN
      RAISE EXCEPTION USING errcode = '28000', message = 'no authenticated user';
    END IF;
    -- What is no aim is left out, so one bad value keeps nothing else from being stored.
    SELECT jsonb_object_agg(w.week, w.aim) INTO v_new
      FROM (SELECT e.key AS week,
                   jsonb_strip_nulls(jsonb_build_object('k', e.value -> 'k', 'g', e.value -> 'g', 'd', e.value -> 'd', 'n', e.value -> 'n')) AS aim
              FROM jsonb_each(CASE WHEN jsonb_typeof(p_aims) = 'object' THEN p_aims ELSE '{}'::jsonb END) e
             WHERE e.key ~ '^20[0-9]{2}-[0-9]{2}-[0-9]{2}$'
               -- The week that comes, and one more for a phone clock that runs fast. The dates sort as text.
               AND e.key <= ((now() AT TIME ZONE 'Asia/Kolkata')::date + 8)::text
               AND e.value ->> 'k' IN ('protein', 'workout', 'restart')
               AND e.value -> 'g' <@ '[1, 2, 3, 4, 5, 6, 7]'::jsonb AND jsonb_typeof(e.value -> 'g') = 'number'
               AND octet_length(e.value::text) <= 400
             ORDER BY e.key DESC LIMIT 8) w;
    IF v_new IS NOT NULL THEN
      INSERT INTO public.user_weekly_aims AS a (user_id, aims, updated_at)
      VALUES (v_uid, v_new, now())
      ON CONFLICT (user_id) DO UPDATE
        SET aims = (SELECT jsonb_object_agg(n.key, n.value)
                      FROM (SELECT m.key, m.value FROM jsonb_each(excluded.aims || a.aims) m ORDER BY m.key DESC LIMIT 8) n),
            updated_at = excluded.updated_at
       WHERE EXISTS (SELECT 1 FROM jsonb_object_keys(excluded.aims) k WHERE NOT a.aims ? k);
    END IF;
    SELECT a.aims INTO v_aims FROM public.user_weekly_aims a WHERE a.user_id = v_uid;
    RETURN coalesce(v_aims, '{}'::jsonb);
  END
  $fn$;

  REVOKE ALL ON FUNCTION public.record_weekly_aims(jsonb) FROM PUBLIC, anon;
  GRANT EXECUTE ON FUNCTION public.record_weekly_aims(jsonb) TO authenticated;

  -- What depends on the project and not on this file: assert it.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    IF has_table_privilege('anon', 'public.user_weekly_aims', p) THEN
      RAISE EXCEPTION 'user_weekly_aims: anon holds %', p;
    END IF;
    -- INSERT and UPDATE are granted by column, which has_table_privilege does not count.
    IF has_table_privilege('authenticated', 'public.user_weekly_aims', p) <> (p = 'SELECT') THEN
      RAISE EXCEPTION 'user_weekly_aims: authenticated privilege % is wrong', p;
    END IF;
  END LOOP;
  IF NOT has_table_privilege('service_role', 'public.user_weekly_aims', 'SELECT') THEN
    RAISE EXCEPTION 'user_weekly_aims: service_role may not read';
  END IF;
  IF has_function_privilege('anon', 'public.record_weekly_aims(jsonb)', 'EXECUTE') THEN
    RAISE EXCEPTION 'record_weekly_aims: anon may execute';
  END IF;
END
$mig$;

-- Rollback (commented):
-- DROP FUNCTION public.record_weekly_aims(jsonb);
-- DROP TABLE public.user_weekly_aims;
