-- test/sql/schedule_day_rows_v2_local_cases.sql — the cases migration 196 adds (OI-538 Landing 4a hermes folds H-2a,
-- H-3). Run by test/sql/schedule_day_rows_v2_local.sh AFTER test/sql/schedule_day_rows_local_cases.sql (194's cases, all
-- still required), on a LOCAL replica only. Each case RAISEs on failure; the last line on success is "ALL CASES PASSED".
\set ON_ERROR_STOP 1

-- u8: a template day; u9: one listed week row over the size bound and one small; u10: 3000 junk keys around one day key;
-- u11: a weeks manifest over the 65536-byte bound (it lists its real week among ~1.3 MB of random entries);
-- u12: asked alone, lists the Monday u13 has a week row for, and has no week row of its own (seat B F2).
INSERT INTO public.users (id) VALUES
  ('00000000-0000-0000-0000-000000000008'), ('00000000-0000-0000-0000-000000000009'),
  ('00000000-0000-0000-0000-000000000010'), ('00000000-0000-0000-0000-000000000011'),
  ('00000000-0000-0000-0000-000000000012'), ('00000000-0000-0000-0000-000000000013');
INSERT INTO public.user_workout_plan (user_id, weeks) VALUES
  ('00000000-0000-0000-0000-000000000012', '["2026-12-07"]'),
  ('00000000-0000-0000-0000-000000000013', '["2026-12-07"]');
INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES
  ('00000000-0000-0000-0000-000000000013', '2026-12-07',
   '{"schedule_2026-12-08": {"type": "workout", "status": "planned", "workout_name": "Not yours"}}');

INSERT INTO public.user_workout_plan (user_id, weeks) VALUES
  ('00000000-0000-0000-0000-000000000008', '["2026-12-07"]'),
  ('00000000-0000-0000-0000-000000000009', '["2026-12-07","2026-12-14"]'),
  ('00000000-0000-0000-0000-000000000010', '["2026-12-07"]');

INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES
  ('00000000-0000-0000-0000-000000000008', '2026-12-07', '{
     "schedule_2026-12-08": {"type": "custom_template", "status": "planned", "workout_name": "My Push",
                             "template_id": "tmpl_0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b"},
     "schedule_2026-12-09": {"type": "workout", "status": "planned", "workout_name": "Legs"}
   }'),
  ('00000000-0000-0000-0000-000000000009', '2026-12-14', '{
     "schedule_2026-12-15": {"type": "workout", "status": "planned", "workout_name": "Small week"}
   }');

-- u9's oversized week: one day key plus about 1.3 MB of random hex (compresses far less than 5x).
INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
SELECT '00000000-0000-0000-0000-000000000009', '2026-12-07',
       jsonb_build_object(
         'schedule_2026-12-08', jsonb_build_object('type', 'workout', 'status', 'planned', 'workout_name', 'Huge week'),
         'pad', (SELECT string_agg(md5(random()::text || g::text), '') FROM generate_series(1, 40000) g));

-- u11: the real week is listed, but the manifest is padded with random entries far past the bound.
INSERT INTO public.user_workout_plan (user_id, weeks)
SELECT '00000000-0000-0000-0000-000000000011',
       jsonb_build_array('2026-12-07') || (SELECT jsonb_agg(md5(random()::text || g::text)) FROM generate_series(1, 40000) g);
INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES
  ('00000000-0000-0000-0000-000000000011', '2026-12-07',
   '{"schedule_2026-12-08": {"type": "workout", "status": "planned", "workout_name": "Big manifest"}}');

-- u10: 3000 keys that are not day keys, then the one day key.
INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
SELECT '00000000-0000-0000-0000-000000000010', '2026-12-07',
       (SELECT jsonb_object_agg('junk_' || g, jsonb_build_object('x', g)) FROM generate_series(1, 3000) g)
       || '{"schedule_2026-12-10": {"type": "workout", "status": "planned", "workout_name": "Among junk"}}'::jsonb;

DO $v$
DECLARE
  u1 uuid := '00000000-0000-0000-0000-000000000001';
  u8 uuid := '00000000-0000-0000-0000-000000000008';
  u9 uuid := '00000000-0000-0000-0000-000000000009';
  u10 uuid := '00000000-0000-0000-0000-000000000010';
  u11 uuid := '00000000-0000-0000-0000-000000000011';
  u12 uuid := '00000000-0000-0000-0000-000000000012';
  n int;
  s text;
  sz int;
BEGIN
  -- V1 the row's template_id comes back; a day without one is NULL.
  SELECT template_id INTO s FROM public.schedule_day_rows(ARRAY[u8], '2026-12-08', '2026-12-08', 0, 10);
  IF s IS DISTINCT FROM 'tmpl_0f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b' THEN RAISE EXCEPTION 'FAIL V1: template_id %', s; END IF;
  SELECT template_id INTO s FROM public.schedule_day_rows(ARRAY[u8], '2026-12-09', '2026-12-09', 0, 10);
  IF s IS NOT NULL THEN RAISE EXCEPTION 'FAIL V1b: template_id % on a plain day', s; END IF;
  SELECT template_id INTO s FROM public.schedule_day_rows(ARRAY[u1], '2026-11-30', '2026-11-30', 0, 10);
  IF s IS NOT NULL THEN RAISE EXCEPTION 'FAIL V1c: u1 template_id %', s; END IF;

  -- V2 the fixture really is over the bound; its week reads absent, u9's small week and u8 in the same call do not.
  SELECT pg_column_size(days) INTO sz FROM public.user_schedule_weeks WHERE user_id = u9 AND week_start = '2026-12-07';
  IF sz <= 262144 THEN RAISE EXCEPTION 'FAIL V2 fixture: only % bytes stored', sz; END IF;
  SELECT count(*) INTO n FROM public.schedule_day_rows(ARRAY[u9], '2026-12-07', '2026-12-13', 0, 1000);
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL V2: % rows from the oversized week', n; END IF;
  SELECT string_agg(workout_name, ',' ORDER BY day) INTO s
  FROM public.schedule_day_rows(ARRAY[u9, u8], '2026-12-07', '2026-12-20', 0, 1000);
  IF s IS DISTINCT FROM 'My Push,Legs,Small week' THEN RAISE EXCEPTION 'FAIL V2b: %', s; END IF;

  -- V3 the day key among 3000 junk keys is found; no junk key comes back.
  SELECT string_agg(to_char(day, 'YYYY-MM-DD') || ':' || workout_name, ',') INTO s
  FROM public.schedule_day_rows(ARRAY[u10], '2026-12-07', '2026-12-13', 0, 1000);
  IF s IS DISTINCT FROM '2026-12-10:Among junk' THEN RAISE EXCEPTION 'FAIL V3: %', s; END IF;

  -- V6 a manifest over the bound lists nothing; the fixture really is over it; u8 in the same call still reads.
  SELECT pg_column_size(weeks) INTO sz FROM public.user_workout_plan WHERE user_id = u11;
  IF sz <= 65536 THEN RAISE EXCEPTION 'FAIL V6 fixture: only % bytes stored', sz; END IF;
  SELECT string_agg(workout_name, ',' ORDER BY day) INTO s
  FROM public.schedule_day_rows(ARRAY[u11, u8], '2026-12-07', '2026-12-13', 0, 1000);
  IF s IS DISTINCT FROM 'My Push,Legs' THEN RAISE EXCEPTION 'FAIL V6: %', s; END IF;

  -- V7 another user's week row is never returned: u12 lists the Monday of u13's row and owns none.
  SELECT count(*) INTO n FROM public.schedule_day_rows(ARRAY[u12], '2026-12-07', '2026-12-13', 0, 1000);
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL V7: % rows of another user', n; END IF;

  -- V4 the output has the eight columns, in order.
  SELECT array_to_string(proargnames[6:13], ',') INTO s FROM pg_proc
  WHERE oid = 'public.schedule_day_rows(uuid[], date, date, integer, integer)'::regprocedure;
  IF s IS DISTINCT FROM 'user_id,day,type,status,completed_at,reason,workout_name,template_id' THEN
    RAISE EXCEPTION 'FAIL V4: %', s;
  END IF;

  -- V5 the grants after the DROP + CREATE (a new function takes the schema's default grants).
  IF has_function_privilege('anon', 'public.schedule_day_rows(uuid[], date, date, integer, integer)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.schedule_day_rows(uuid[], date, date, integer, integer)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.schedule_day_rows(uuid[], date, date, integer, integer)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL V5: grants';
  END IF;
  IF (SELECT count(*) FROM pg_proc WHERE proname = 'schedule_day_rows') <> 1 THEN
    RAISE EXCEPTION 'FAIL V5b: more than one schedule_day_rows';
  END IF;
END
$v$;

SELECT 'ALL CASES PASSED';
