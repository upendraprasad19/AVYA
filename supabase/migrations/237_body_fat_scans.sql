-- Intent: public.body_fat_scans, the server's record of AI body-fat photo estimates (one for life for a free user, one
--   per 30 days for a PRO user), and the two functions assess-body-composition reserves and finishes a scan with.
-- Destructive?: no   -- one new table with one policy and two new functions; no existing object or row is touched
-- Rollback strategy: inline   -- reverse DDL commented at the end; redeploy the previous function first
-- Linked diagnose-doc: n/a   -- a new store, not a bug fix; plan docs/plans/body-fat-updates.md

-- Rehearsed by test/sql/body_fat_scans_local.sh. A second run changes nothing.

DO $mig$
DECLARE
  p text;
  r text;
BEGIN
  -- The foreign key takes a lock on public.users: give up after 5 s instead of queueing app queries behind it.
  SET LOCAL lock_timeout = '5s';

  -- One row per user. Not a synced table: no phone pulls it; the app reads its own row to learn whether the free
  -- estimate is spent.
  CREATE TABLE IF NOT EXISTS public.body_fat_scans (
    user_id        uuid        PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
    free_used_at   timestamptz,
    last_scan_at   timestamptz,
    last_result    jsonb,
    reserved_token uuid,
    reserved_at    timestamptz,
    attempt_day    date,
    attempts       integer     NOT NULL DEFAULT 0,
    free_attempts  integer     NOT NULL DEFAULT 0,
    CONSTRAINT body_fat_scans_result_check CHECK (
      last_result IS NULL OR (jsonb_typeof(last_result) = 'object' AND octet_length(last_result::text) <= 4000))
  );

  ALTER TABLE public.body_fat_scans ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.body_fat_scans FROM PUBLIC, anon, authenticated, service_role;
  GRANT SELECT ON TABLE public.body_fat_scans TO authenticated;
  GRANT SELECT, INSERT, UPDATE ON TABLE public.body_fat_scans TO service_role;

  DROP POLICY IF EXISTS body_fat_scans_select_own ON public.body_fat_scans;
  CREATE POLICY body_fat_scans_select_own ON public.body_fat_scans
    FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);

  -- What depends on the project and not on this file: the default privileges a new table receives.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    FOREACH r IN ARRAY ARRAY['anon', 'authenticated', 'service_role'] LOOP
      IF has_table_privilege(r, 'public.body_fat_scans', p) <>
         (p = 'SELECT' AND r <> 'anon' OR p IN ('INSERT', 'UPDATE') AND r = 'service_role') THEN
        RAISE EXCEPTION 'body_fat_scans: % privilege % is wrong', r, p;
      END IF;
    END LOOP;
  END LOOP;
END
$mig$;

-- Reserve one AI call. outcome: ok | free_used | rate_limited | in_progress | too_many. `result` is the stored estimate
-- for free_used and rate_limited, `counted_at` the scan the 30 days count from. Order matters: a live reservation first,
-- then the allowance, then the daily cap; only `ok` counts an attempt.
CREATE OR REPLACE FUNCTION public.body_fat_scan_reserve(p_uid uuid, p_pro boolean, p_legacy_last timestamptz)
RETURNS TABLE (outcome text, token uuid, result jsonb, counted_at timestamptz)
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $fn$
DECLARE
  s public.body_fat_scans%ROWTYPE;
  today date := (now() AT TIME ZONE 'Asia/Kolkata')::date;
  last_at timestamptz;
  t uuid;
BEGIN
  INSERT INTO public.body_fat_scans (user_id) VALUES (p_uid) ON CONFLICT (user_id) DO NOTHING;
  SELECT * INTO s FROM public.body_fat_scans b WHERE b.user_id = p_uid FOR UPDATE;

  IF s.reserved_at IS NOT NULL AND s.reserved_at > now() - interval '5 minutes' THEN
    RETURN QUERY SELECT 'in_progress'::text, NULL::uuid, NULL::jsonb, NULL::timestamptz;
    RETURN;
  END IF;
  IF p_pro THEN
    last_at := greatest(s.last_scan_at, p_legacy_last);
    IF last_at IS NOT NULL AND last_at > now() - interval '30 days' THEN
      RETURN QUERY SELECT 'rate_limited'::text, NULL::uuid, s.last_result, last_at;
      RETURN;
    END IF;
  ELSIF s.free_used_at IS NOT NULL THEN
    RETURN QUERY SELECT 'free_used'::text, NULL::uuid, s.last_result, s.free_used_at;
    RETURN;
  END IF;
  -- Five a day for anyone; and a free account, whose failed tries use nothing up, fifteen in all.
  IF (s.attempt_day = today AND s.attempts >= 5) OR (NOT p_pro AND s.free_attempts >= 15) THEN
    RETURN QUERY SELECT 'too_many'::text, NULL::uuid, NULL::jsonb, NULL::timestamptz;
    RETURN;
  END IF;

  t := gen_random_uuid();
  UPDATE public.body_fat_scans b SET
    reserved_token = t,
    reserved_at = now(),
    attempt_day = today,
    attempts = CASE WHEN b.attempt_day = today THEN b.attempts + 1 ELSE 1 END,
    free_attempts = b.free_attempts + CASE WHEN p_pro THEN 0 ELSE 1 END
  WHERE b.user_id = p_uid;
  RETURN QUERY SELECT 'ok'::text, t, NULL::jsonb, NULL::timestamptz;
END
$fn$;

-- End a reserved call. A NULL result releases it and uses up nothing. False: the reservation is no longer this token's.
CREATE OR REPLACE FUNCTION public.body_fat_scan_finish(p_uid uuid, p_token uuid, p_pro boolean, p_result jsonb)
RETURNS boolean
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $fn$
BEGIN
  UPDATE public.body_fat_scans b SET
    reserved_token = NULL,
    reserved_at = NULL,
    last_result = coalesce(p_result, b.last_result),
    last_scan_at = CASE WHEN p_result IS NULL THEN b.last_scan_at ELSE now() END,
    free_used_at = CASE WHEN p_result IS NULL OR p_pro THEN b.free_used_at ELSE now() END
  WHERE b.user_id = p_uid AND b.reserved_token = p_token;
  RETURN FOUND;
END
$fn$;

REVOKE ALL ON FUNCTION public.body_fat_scan_reserve(uuid, boolean, timestamptz) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.body_fat_scan_finish(uuid, uuid, boolean, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.body_fat_scan_reserve(uuid, boolean, timestamptz) TO service_role;
GRANT EXECUTE ON FUNCTION public.body_fat_scan_finish(uuid, uuid, boolean, jsonb) TO service_role;

-- Rollback (commented):
-- DROP FUNCTION public.body_fat_scan_finish(uuid, uuid, boolean, jsonb);
-- DROP FUNCTION public.body_fat_scan_reserve(uuid, boolean, timestamptz);
-- DROP TABLE public.body_fat_scans;
