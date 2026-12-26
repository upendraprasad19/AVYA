-- test/sql/schedule_day_rows_local_cases.sql — cases for public.schedule_day_rows (OI-538 Landing 4a).
-- Run by test/sql/schedule_day_rows_local.sh on a LOCAL replica only. Each case RAISEs on failure; the last line printed
-- on success is "ALL CASES PASSED".
\set ON_ERROR_STOP 1

-- Fixture: u1 lists the weeks of 2026-11-23 and 2026-11-30; u2 has a week row but no plan row; u3 lists 2026-11-30 only;
-- u4 has a non-object `days`; u5 a non-array `weeks`.
INSERT INTO public.users (id) VALUES
  ('00000000-0000-0000-0000-000000000001'), ('00000000-0000-0000-0000-000000000002'),
  ('00000000-0000-0000-0000-000000000003'), ('00000000-0000-0000-0000-000000000004'),
  ('00000000-0000-0000-0000-000000000005'), ('00000000-0000-0000-0000-000000000006'),
  ('00000000-0000-0000-0000-000000000007');

INSERT INTO public.user_workout_plan (user_id, weeks) VALUES
  ('00000000-0000-0000-0000-000000000001', '["2026-11-23","2026-11-30"]'),
  ('00000000-0000-0000-0000-000000000003', '["2026-11-30"]'),
  ('00000000-0000-0000-0000-000000000004', '["2026-11-30"]'),
  ('00000000-0000-0000-0000-000000000005', '{"2026-11-30": true}'),
  ('00000000-0000-0000-0000-000000000006', '["2000-02-28","2100-02-22"]'),
  ('00000000-0000-0000-0000-000000000007', '["2026-11-23","2026-11-25"]');

INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES
  ('00000000-0000-0000-0000-000000000001', '2026-11-23', '{
     "schedule_2026-11-23": {"type": "workout", "status": "completed", "completed_at": "2026-11-23T18:00:00", "workout_name": "Push A"},
     "schedule_2026-11-24": {"type": "rest", "status": "rest"},
     "schedule_2026-11-25": {"type": "workout", "status": "moved", "reason": "rescheduled"},
     "schedule_2026-11-29": {"type": "workout", "status": "planned"},
     "schedule_2026-12-01": {"type": "workout", "status": "planned", "workout_name": "Stray next-week key"},
     "schedule_2026-02-30": {"type": "workout", "status": "planned"},
     "schedule_2026-13-01": {"type": "workout", "status": "planned"},
     "schedule_0000-01-01": {"type": "workout", "status": "planned"},
     "schedule_x": {"type": "workout", "status": "planned"},
     "foo": {"type": "workout"},
     "schedule_2026-11-26": "not an object",
     "schedule_2026-11-27": {},
     "schedule_2026-11-00": {"type": "workout", "status": "planned"}
   }'),
  ('00000000-0000-0000-0000-000000000001', '2026-11-30', '{
     "schedule_2026-11-30": {"type": "workout", "status": "planned", "workout_name": "Legs"},
     "schedule_2026-12-01": {"type": "rest", "status": "rest"}
   }'),
  ('00000000-0000-0000-0000-000000000001', '2026-11-16', '{
     "schedule_2026-11-16": {"type": "workout", "status": "completed"}
   }'),
  ('00000000-0000-0000-0000-000000000002', '2026-11-30', '{"schedule_2026-11-30": {"type": "workout", "status": "planned"}}'),
  ('00000000-0000-0000-0000-000000000003', '2026-11-23', '{"schedule_2026-11-23": {"type": "workout", "status": "planned"}}'),
  ('00000000-0000-0000-0000-000000000003', '2026-11-30', '{"schedule_2024-02-29": {"type": "workout"}, "schedule_2026-12-02": {"type": "workout", "status": "dropped"}}'),
  ('00000000-0000-0000-0000-000000000004', '2026-11-30', '[]'),
  ('00000000-0000-0000-0000-000000000005', '2026-11-30', '{"schedule_2026-11-30": {"type": "workout", "status": "planned"}}'),
  ('00000000-0000-0000-0000-000000000006', '2000-02-28', '{"schedule_2000-02-29": {"type": "workout", "status": "planned"}}'),
  ('00000000-0000-0000-0000-000000000006', '2100-02-22', '{"schedule_2100-02-29": {"type": "workout", "status": "planned"}, "schedule_2100-02-28": {"type": "rest"}}'),
  ('00000000-0000-0000-0000-000000000007', '2026-11-23', '{"schedule_2026-11-26": {"type": "workout", "workout_name": "A"}}'),
  ('00000000-0000-0000-0000-000000000007', '2026-11-25', '{"schedule_2026-11-26": {"type": "workout", "workout_name": "B"}}');

DO $c$
DECLARE
  u1 uuid := '00000000-0000-0000-0000-000000000001';
  u2 uuid := '00000000-0000-0000-0000-000000000002';
  u3 uuid := '00000000-0000-0000-0000-000000000003';
  u4 uuid := '00000000-0000-0000-0000-000000000004';
  u5 uuid := '00000000-0000-0000-0000-000000000005';
  n int;
  s text;
  r record;
  big uuid[];
BEGIN
  -- C1 u1 over Mon 2026-11-23 .. Sun 2026-12-06: the two listed weeks, only valid own-week object keys, day order.
  SELECT string_agg(day::text || ':' || coalesce(status, '-'), ',' ORDER BY day) INTO s
  FROM public.schedule_day_rows(ARRAY[u1], '2026-11-23', '2026-12-06', 0, 1000);
  IF s IS DISTINCT FROM '2026-11-23:completed,2026-11-24:rest,2026-11-25:moved,2026-11-27:-,2026-11-29:planned,2026-11-30:planned,2026-12-01:rest' THEN
    RAISE EXCEPTION 'FAIL C1: %', s;
  END IF;

  -- C2 the week of 2026-11-16 exists but is not listed: nothing from it.
  SELECT count(*) INTO n FROM public.schedule_day_rows(ARRAY[u1], '2026-11-16', '2026-11-22', 0, 1000);
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL C2: unlisted week returned % rows', n; END IF;

  -- C3 a week row with no plan row lists nothing.
  SELECT count(*) INTO n FROM public.schedule_day_rows(ARRAY[u2], '2026-11-30', '2026-12-06', 0, 1000);
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL C3: no plan row returned % rows', n; END IF;

  -- C4 a non-object days value and a non-array weeks value: nothing, no error.
  SELECT count(*) INTO n FROM public.schedule_day_rows(ARRAY[u4, u5], '2026-11-30', '2026-12-06', 0, 1000);
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL C4: % rows', n; END IF;

  -- C5 a mid-week p_from keeps its own week (Wed 2026-11-25 .. Thu 2026-11-26).
  SELECT string_agg(day::text, ',' ORDER BY day) INTO s
  FROM public.schedule_day_rows(ARRAY[u1], '2026-11-25', '2026-11-26', 0, 1000);
  IF s IS DISTINCT FROM '2026-11-25' THEN RAISE EXCEPTION 'FAIL C5: %', s; END IF;

  -- C6 the stray next-week key in the 2026-11-23 row is not returned (2026-12-01 comes from its own row: rest).
  SELECT string_agg(coalesce(type, '-') || '/' || coalesce(workout_name, '-'), ',') INTO s
  FROM public.schedule_day_rows(ARRAY[u1], '2026-12-01', '2026-12-01', 0, 1000);
  IF s IS DISTINCT FROM 'rest/-' THEN RAISE EXCEPTION 'FAIL C6: %', s; END IF;

  -- C7 columns: own values, absent keys NULL.
  SELECT * INTO r FROM public.schedule_day_rows(ARRAY[u1], '2026-11-23', '2026-11-23', 0, 1000);
  IF r.type <> 'workout' OR r.status <> 'completed' OR r.completed_at <> '2026-11-23T18:00:00'
     OR r.workout_name <> 'Push A' OR r.reason IS NOT NULL OR r.user_id <> u1 THEN
    RAISE EXCEPTION 'FAIL C7: %', r;
  END IF;
  SELECT reason INTO s FROM public.schedule_day_rows(ARRAY[u1], '2026-11-25', '2026-11-25', 0, 1000);
  IF s IS DISTINCT FROM 'rescheduled' THEN RAISE EXCEPTION 'FAIL C7b: reason %', s; END IF;

  -- C8 a real leap day stored in a listed week row but outside its own week is dropped; an own-week dropped row is returned.
  SELECT string_agg(day::text || ':' || coalesce(status, '-'), ',' ORDER BY day) INTO s
  FROM public.schedule_day_rows(ARRAY[u3], '2026-11-23', '2026-12-06', 0, 1000);
  IF s IS DISTINCT FROM '2026-12-02:dropped' THEN RAISE EXCEPTION 'FAIL C8: %', s; END IF;  -- u3's 2026-11-23 week is unlisted

  -- C9 two users, user then day order; paging by 3 rebuilds the same sequence with no gap or repeat.
  SELECT string_agg(user_id::text || day::text, ',' ORDER BY user_id, day) INTO s
  FROM public.schedule_day_rows(ARRAY[u3, u1], '2026-11-23', '2026-12-06', 0, 1000);
  IF s IS DISTINCT FROM (
    SELECT string_agg(x, ',' ORDER BY i) FROM (
      SELECT user_id::text || day::text AS x, row_number() OVER () AS i FROM (
        SELECT * FROM public.schedule_day_rows(ARRAY[u3, u1], '2026-11-23', '2026-12-06', 0, 3)
        UNION ALL SELECT * FROM public.schedule_day_rows(ARRAY[u3, u1], '2026-11-23', '2026-12-06', 3, 3)
        UNION ALL SELECT * FROM public.schedule_day_rows(ARRAY[u3, u1], '2026-11-23', '2026-12-06', 6, 3)
        UNION ALL SELECT * FROM public.schedule_day_rows(ARRAY[u3, u1], '2026-11-23', '2026-12-06', 9, 3)
      ) q
    ) z
  ) THEN
    RAISE EXCEPTION 'FAIL C9: paged sequence differs';
  END IF;
  SELECT count(*) INTO n FROM public.schedule_day_rows(ARRAY[u3, u1], '2026-11-23', '2026-12-06', 0, 1000);
  IF n <> 8 THEN RAISE EXCEPTION 'FAIL C9b: % rows', n; END IF;

  -- C10 argument guards raise.
  BEGIN
    PERFORM * FROM public.schedule_day_rows(ARRAY[u1], '2026-11-01', '2026-01-10', 0, 10);
    RAISE EXCEPTION 'FAIL C10a: reversed span accepted';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  BEGIN
    PERFORM * FROM public.schedule_day_rows(ARRAY[u1], '2026-01-01', '2026-03-12', 0, 10);  -- 70 days apart = 71 dates
    RAISE EXCEPTION 'FAIL C10b: 71-day span accepted';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  PERFORM * FROM public.schedule_day_rows(ARRAY[u1], '2026-01-01', '2026-03-11', 0, 10);   -- 69 days apart = 70 dates: accepted
  SELECT array_agg(gen_random_uuid()) INTO big FROM generate_series(1, 101);
  BEGIN
    PERFORM * FROM public.schedule_day_rows(big, '2026-11-30', '2026-11-30', 0, 10);
    RAISE EXCEPTION 'FAIL C10c: 101 users accepted';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  BEGIN
    PERFORM * FROM public.schedule_day_rows(NULL, '2026-11-30', '2026-11-30', 0, 10);
    RAISE EXCEPTION 'FAIL C10d: null users accepted';
  EXCEPTION WHEN null_value_not_allowed THEN NULL; END;
  BEGIN
    PERFORM * FROM public.schedule_day_rows(ARRAY[u1], '2026-11-30', '2026-11-30', -1, 10);
    RAISE EXCEPTION 'FAIL C10e: negative offset accepted';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  BEGIN
    PERFORM * FROM public.schedule_day_rows(ARRAY[u1], '2026-11-30', '2026-11-30', 0, 0);
    RAISE EXCEPTION 'FAIL C10f: zero limit accepted';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;

  -- C10g leap years by the 400 rule: 2000-02-29 is a day, 2100-02-29 is not.
  SELECT string_agg(day::text, ',' ORDER BY day) INTO s
  FROM public.schedule_day_rows(ARRAY['00000000-0000-0000-0000-000000000006'::uuid], '2000-02-28', '2000-03-05', 0, 10);
  IF s IS DISTINCT FROM '2000-02-29' THEN RAISE EXCEPTION 'FAIL C10g: %', s; END IF;
  SELECT string_agg(day::text, ',' ORDER BY day) INTO s
  FROM public.schedule_day_rows(ARRAY['00000000-0000-0000-0000-000000000006'::uuid], '2100-02-22', '2100-02-28', 0, 10);
  IF s IS DISTINCT FROM '2100-02-28' THEN RAISE EXCEPTION 'FAIL C10h: %', s; END IF;

  -- C13 a one-day read ending on a listed Monday returns that Monday (the 9 pm push reads only today).
  SELECT string_agg(day::text || ':' || coalesce(status, '-'), ',') INTO s
  FROM public.schedule_day_rows(ARRAY[u1], '2026-11-30', '2026-11-30', 0, 10);
  IF s IS DISTINCT FROM '2026-11-30:planned' THEN RAISE EXCEPTION 'FAIL C13: %', s; END IF;

  -- C14 a null offset raises like the other null arguments.
  BEGIN
    PERFORM * FROM public.schedule_day_rows(ARRAY[u1], '2026-11-30', '2026-11-30', NULL, 10);
    RAISE EXCEPTION 'FAIL C14: null offset accepted';
  EXCEPTION WHEN null_value_not_allowed THEN NULL; END;

  -- C15 two listed weeks that are not both Mondays overlap on 2026-11-26: both rows, the later week last.
  SELECT string_agg(workout_name, ',') INTO s
  FROM public.schedule_day_rows(ARRAY['00000000-0000-0000-0000-000000000007'::uuid], '2026-11-26', '2026-11-26', 0, 10);
  IF s IS DISTINCT FROM 'A,B' THEN RAISE EXCEPTION 'FAIL C15: %', s; END IF;

  -- C11 privileges.
  IF has_function_privilege('anon', 'public.schedule_day_rows(uuid[], date, date, integer, integer)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.schedule_day_rows(uuid[], date, date, integer, integer)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.schedule_day_rows(uuid[], date, date, integer, integer)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL C11: privileges';
  END IF;
END
$c$;

-- C12 the page cap: 15 users x 70 listed days = 1050 rows; a limit of 5000 returns 1000.
DO $c12$
DECLARE
  ids uuid[];
  n int;
  i int;
  wk date;
BEGIN
  SELECT array_agg(gen_random_uuid()) INTO ids FROM generate_series(1, 15);
  INSERT INTO public.users (id) SELECT unnest(ids);
  INSERT INTO public.user_workout_plan (user_id, weeks)
    SELECT u, (SELECT jsonb_agg(to_char(d, 'YYYY-MM-DD')) FROM generate_series('2027-01-04'::date, '2027-03-08'::date, interval '7 days') d)
    FROM unnest(ids) u;
  FOR i IN 0..9 LOOP
    wk := '2027-01-04'::date + i * 7;
    INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
      SELECT u, wk, (SELECT jsonb_object_agg('schedule_' || to_char(wk + k, 'YYYY-MM-DD'), jsonb_build_object('type', 'workout', 'status', 'planned')) FROM generate_series(0, 6) k)
      FROM unnest(ids) u;
  END LOOP;
  SELECT count(*) INTO n FROM public.schedule_day_rows(ids, '2027-01-04', '2027-03-14', 0, 5000);
  IF n <> 1000 THEN RAISE EXCEPTION 'FAIL C12: % rows (want the 1000 cap)', n; END IF;
  SELECT count(*) INTO n FROM public.schedule_day_rows(ids, '2027-01-04', '2027-03-14', 1000, 1000);
  IF n <> 50 THEN RAISE EXCEPTION 'FAIL C12b: second page % rows', n; END IF;
END
$c12$;

SELECT 'ALL CASES PASSED';
