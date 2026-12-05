-- test/sql/progress_photos_free_weekly_cap_rollback_verify.sql
--
-- Live-Postgres proof that the progress-photos free weekly cap's inline ROLLBACK runs and restores migration
-- 154's state (OI-348 Landing 3c; Hermes seat B, finding 1: the rollback had never run against an EXISTING
-- trigger on storage.objects, a table owned by supabase_storage_admin, so the emergency lever was unproven).
--
-- SHAPE. ONE DO block that ALWAYS aborts with RAISE EXCEPTION 'ROLLBACK_VERIFY_RESULTS ...'. It is run, with
-- the founder's go, as the SECOND rehearsal, inside one statement after the forward block and the rollback:
--   DO $rh2$ BEGIN
--     EXECUTE <migration 193's forward DO statement>;
--     EXECUTE <migration 193's commented rollback DO statement, with the leading "-- " removed>;
--     EXECUTE <this DO statement>;
--   END $rh2$;
-- Each EXECUTE takes its DO statement as a dollar-quoted string whose tag none of the three uses ($x1$, $x2$,
-- $x3$; the inner tags are $mig$, $fn$, $rb$, $rv$). All three roll back with this block's abort and nothing
-- persists. Every line must read `ok`.
-- (A plain run reads all `ok` only against 154's state, which was live until the 2026-11-29 apply. Against
-- migration 193's objects it does not.)

DO $rv$
DECLARE
  v_r   text := '';
  v_cnt int;
  v_txt text;
  v_def boolean;
  v_acl text[];
BEGIN
  -- R1: neither new trigger exists.
  SELECT count(*) INTO v_cnt FROM pg_trigger
   WHERE (tgname = 'trg_progress_photo_object_cap' AND tgrelid = 'storage.objects'::regclass)
      OR (tgname = 'trg_progress_photo_created_at_keep' AND tgrelid = 'public.progress_photos'::regclass);
  v_r := v_r || CASE WHEN v_cnt = 0 THEN E'R1=ok\n' ELSE 'R1=fail (' || v_cnt || E' trigger(s) left)\n' END;

  -- R2: none of the three new functions exists.
  SELECT count(*) INTO v_cnt FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public'
     AND p.proname IN ('progress_photo_week_start', 'enforce_progress_photo_object_cap', 'keep_progress_photo_created_at');
  v_r := v_r || CASE WHEN v_cnt = 0 THEN E'R2=ok\n' ELSE 'R2=fail (' || v_cnt || E' function(s) left)\n' END;

  -- R3: 154's row trigger is still attached to its function.
  SELECT count(*) INTO v_cnt FROM pg_trigger
   WHERE tgname = 'trg_progress_photo_pro' AND tgrelid = 'public.progress_photos'::regclass;
  v_r := v_r || CASE WHEN v_cnt = 1 THEN E'R3=ok\n' ELSE 'R3=fail (' || v_cnt || E')\n' END;

  -- R4: the row function is SECURITY INVOKER again, with 154's body (subscriptions read, no week logic, no
  -- caller guard) and 154's pinned search_path (a CREATE OR REPLACE without SET would reset proconfig).
  SELECT p.prosecdef, p.prosrc INTO v_def, v_txt FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'enforce_progress_photo_pro'
     AND p.proconfig = ARRAY['search_path=public, pg_temp'];
  v_r := v_r || CASE WHEN v_def = false AND v_txt LIKE '%public.subscriptions%'
                           AND v_txt NOT LIKE '%progress_photo_week_start%' AND v_txt NOT LIKE '%advisory%'
                           AND v_txt NOT LIKE '%auth.role%'
                     THEN E'R4=ok\n' ELSE 'R4=fail (definer ' || coalesce(v_def::text, 'absent or search_path changed') || E')\n' END;

  -- R5: its ACL is EXACTLY the live one before the migration (read 2026-11-26), compared as a sorted set
  -- so the order GRANT leaves the entries in does not matter.
  SELECT (SELECT array_agg(a::text ORDER BY a::text COLLATE "C") FROM unnest(p.proacl) a) INTO v_acl
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
   WHERE n.nspname = 'public' AND p.proname = 'enforce_progress_photo_pro';
  v_r := v_r || CASE WHEN v_acl = ARRAY['=X/postgres', 'anon=X/postgres', 'authenticated=X/postgres',
                                        'postgres=X/postgres', 'service_role=X/postgres']
                     THEN E'R5=ok\n' ELSE 'R5=fail (' || coalesce(v_acl::text, 'absent') || E')\n' END;

  -- R6: the Storage INSERT policy carries 154's subscription conjunct and the own-folder test again.
  SELECT with_check INTO v_txt FROM pg_policies
   WHERE schemaname = 'storage' AND tablename = 'objects' AND policyname = 'progress_photos_insert_own';
  v_r := v_r || CASE WHEN v_txt LIKE '%subscriptions%' AND v_txt LIKE '%foldername%' AND v_txt LIKE '%end_date%'
                     THEN E'R6=ok\n' ELSE 'R6=fail (' || coalesce(v_txt, 'absent') || E')\n' END;

  RAISE EXCEPTION 'ROLLBACK_VERIFY_RESULTS%', E'\n' || v_r;
END
$rv$;
