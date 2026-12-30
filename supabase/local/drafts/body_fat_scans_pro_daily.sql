-- Intent: PRO gets up to 3 AI body-fat photo estimates a day (IST) instead of one per 30 days (founder, 2026-12-30).
--   A free user keeps one ever. Replaces the two functions of 237 with the same signatures and adds two columns.
-- Destructive?: no   -- two new columns with defaults and two function bodies replaced; no existing row is touched
-- Rollback strategy: inline   -- apply the two functions of 237 again; the two columns can stay
-- Linked diagnose-doc: n/a   -- a rule change before the function that calls these is deployed
--
-- p_legacy_last is no longer read (a daily limit needs no older stamp); it stays so the signature does not change.
-- Rehearsed by test/sql/body_fat_scans_local.sh. A second run changes nothing.

SET lock_timeout = '5s';

ALTER TABLE public.body_fat_scans
  ADD COLUMN IF NOT EXISTS pro_day date,
  ADD COLUMN IF NOT EXISTS pro_results integer NOT NULL DEFAULT 0;

-- outcome: ok | free_used | rate_limited | in_progress | too_many. Order: a live reservation first, then the allowance
-- (PRO: 3 estimates a day; free: one ever), then the cap on tries; only `ok` counts a try.
CREATE OR REPLACE FUNCTION public.body_fat_scan_reserve(p_uid uuid, p_pro boolean, p_legacy_last timestamptz)
RETURNS TABLE (outcome text, token uuid, result jsonb, counted_at timestamptz)
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $fn$
DECLARE
  c_pro_daily CONSTANT integer := 3;
  s public.body_fat_scans%ROWTYPE;
  today date := (now() AT TIME ZONE 'Asia/Kolkata')::date;
  t uuid;
BEGIN
  INSERT INTO public.body_fat_scans (user_id) VALUES (p_uid) ON CONFLICT (user_id) DO NOTHING;
  SELECT * INTO s FROM public.body_fat_scans b WHERE b.user_id = p_uid FOR UPDATE;

  IF s.reserved_at IS NOT NULL AND s.reserved_at > now() - interval '5 minutes' THEN
    RETURN QUERY SELECT 'in_progress'::text, NULL::uuid, NULL::jsonb, NULL::timestamptz;
    RETURN;
  END IF;
  IF p_pro THEN
    IF s.pro_day = today AND s.pro_results >= c_pro_daily THEN
      RETURN QUERY SELECT 'rate_limited'::text, NULL::uuid, s.last_result, s.last_scan_at;
      RETURN;
    END IF;
  ELSIF s.free_used_at IS NOT NULL THEN
    RETURN QUERY SELECT 'free_used'::text, NULL::uuid, s.last_result, s.free_used_at;
    RETURN;
  END IF;
  -- Five tries a day for anyone, failed ones included; and a free account, whose failed tries use nothing up,
  -- fifteen in all.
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
DECLARE
  today date := (now() AT TIME ZONE 'Asia/Kolkata')::date;
BEGIN
  UPDATE public.body_fat_scans b SET
    reserved_token = NULL,
    reserved_at = NULL,
    last_result = coalesce(p_result, b.last_result),
    last_scan_at = CASE WHEN p_result IS NULL THEN b.last_scan_at ELSE now() END,
    free_used_at = CASE WHEN p_result IS NULL OR p_pro THEN b.free_used_at ELSE now() END,
    pro_day = CASE WHEN p_result IS NULL OR NOT p_pro THEN b.pro_day ELSE today END,
    pro_results = CASE
      WHEN p_result IS NULL OR NOT p_pro THEN b.pro_results
      WHEN b.pro_day = today THEN b.pro_results + 1
      ELSE 1
    END
  WHERE b.user_id = p_uid AND b.reserved_token = p_token;
  RETURN FOUND;
END
$fn$;

RESET lock_timeout;

-- Rollback (commented): run the two CREATE OR REPLACE FUNCTION statements of 237_body_fat_scans.sql again.
