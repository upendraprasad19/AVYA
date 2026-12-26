-- Intent: AS6c (OI-300): public.progress_reviews, the stored Progress Reviews: one for life for a free user, one per IST
--   month for a PRO user. Written once by the Edge Function `progress-review`, read by its owner.
-- Destructive?: no   -- one new table with one policy; no existing table, row, column, function or grant is touched
-- Rollback strategy: inline   -- reverse DDL commented at the end of this file; nothing is written while the function is switched off
-- Linked diagnose-doc: n/a   -- a new store, not a bug fix; plan docs/plans/athlete-state-as6c-progress-review-server.md section 7

-- Rehearsed by test/sql/progress_reviews_local.sh. A second run changes nothing.

DO $mig$
DECLARE
  p text;
  r text;
BEGIN
  -- The foreign key takes a lock on public.users: give up after 5 s instead of queueing app queries behind it.
  SET LOCAL lock_timeout = '5s';

  -- A row is never changed: no updated_at or deleted_at, and no phone pulls this table (the app reads it when the user
  -- opens the screen). UNIQUE (user_id, period_key) is the quota, and the index of that read.
  CREATE TABLE IF NOT EXISTS public.progress_reviews (
    id         uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id    uuid        NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    period_key text        NOT NULL,
    review     jsonb       NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT progress_reviews_user_period_key UNIQUE (user_id, period_key),
    CONSTRAINT progress_reviews_period_check CHECK (period_key ~ '^(free_lifetime|pro_[0-9]{4}-(0[1-9]|1[0-2]))$'),
    CONSTRAINT progress_reviews_review_check CHECK (
      jsonb_typeof(review) = 'object' AND jsonb_typeof(review -> 'headline') IS NOT DISTINCT FROM 'object'
      AND octet_length(review::text) <= 20000)
  );

  -- The owner reads; only the Edge Function writes, and it can neither change nor delete. A deleted account takes its
  -- rows along (the foreign key).
  ALTER TABLE public.progress_reviews ENABLE ROW LEVEL SECURITY;
  REVOKE ALL ON TABLE public.progress_reviews FROM PUBLIC, anon, authenticated, service_role;
  GRANT SELECT ON TABLE public.progress_reviews TO authenticated;
  GRANT SELECT, INSERT ON TABLE public.progress_reviews TO service_role;

  DROP POLICY IF EXISTS progress_reviews_select_own ON public.progress_reviews;
  CREATE POLICY progress_reviews_select_own ON public.progress_reviews
    FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);

  -- What depends on the project and not on this file: the default privileges a new table receives.
  FOREACH p IN ARRAY ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER', 'MAINTAIN'] LOOP
    FOREACH r IN ARRAY ARRAY['anon', 'authenticated', 'service_role'] LOOP
      IF has_table_privilege(r, 'public.progress_reviews', p) <>
         (p = 'SELECT' AND r <> 'anon' OR p = 'INSERT' AND r = 'service_role') THEN
        RAISE EXCEPTION 'progress_reviews: % privilege % is wrong', r, p;
      END IF;
    END LOOP;
  END LOOP;
END
$mig$;

-- Rollback (commented):
-- DROP TABLE public.progress_reviews;
