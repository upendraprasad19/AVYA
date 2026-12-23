-- Cases for test/sql/workout_reminder_sends_local.sh (AS7, OI-708). LOCAL ONLY. Any broken case raises.
-- The rule cases run as postgres, the claim cases as service_role.
SET timezone = 'UTC';

CREATE OR REPLACE FUNCTION pg_temp.at(m int) RETURNS timestamptz LANGUAGE sql AS
  $$ SELECT ('2026-12-24 00:00:00+05:30'::timestamptz + make_interval(mins => m)) $$;
CREATE OR REPLACE FUNCTION pg_temp.clock(m int) RETURNS text LANGUAGE sql AS
  $$ SELECT lpad((m / 60)::text, 2, '0') || ':' || lpad((m % 60)::text, 2, '0') $$;

-- 1. The founder's promise and the shape of the rule. Usual times in steps of 29 minutes (every minute of the quarter
--    occurs) x wake-up minutes (every quarter, the minute on
--    either side of it, and none) x message on / off / empty; asked at every quarter tick of the day.
DO $$
DECLARE bad int; cells int;
BEGIN
  CREATE TEMP TABLE r AS
  SELECT u, w.t AS wt, mo.on_, t.m,
         public.workout_reminder_open(pg_temp.clock(u), w.t, mo.on_, 'early', pg_temp.at(t.m))   AS early,
         public.workout_reminder_open(pg_temp.clock(u), w.t, mo.on_, 'evening', pg_temp.at(t.m)) AS evening,
         coalesce((extract(hour FROM w.t) * 60 + extract(minute FROM w.t))::int, 420) AS wm
  FROM generate_series(0, 1439, 29) u
  CROSS JOIN (SELECT NULL::time AS t UNION ALL
              SELECT make_time(x / 60, x % 60, 0) FROM generate_series(0, 1439, 15) q
              CROSS JOIN LATERAL (VALUES (q), (q + 1), (q + 14)) v(x) WHERE q % 45 = 0 OR q BETWEEN 300 AND 510) w
  CROSS JOIN (VALUES (true), (false), (NULL::boolean)) mo(on_)
  CROSS JOIN (SELECT generate_series(0, 1425, 15) AS m) t;
  SELECT count(*) INTO cells FROM r;
  IF cells < 1000000 THEN RAISE EXCEPTION 'rule: only % cells', cells; END IF;

  SELECT count(*) INTO bad FROM r WHERE early AND m < wm;
  IF bad > 0 THEN RAISE EXCEPTION 'promise: % reminders before the wake-up time', bad; END IF;
  SELECT count(*) INTO bad FROM r WHERE early AND on_ IS DISTINCT FROM false AND m < (wm / 15) * 15 + 15;
  IF bad > 0 THEN RAISE EXCEPTION 'promise: % reminders in the quarter of the morning message', bad; END IF;
  SELECT count(*) INTO bad FROM r WHERE early AND evening;
  IF bad > 0 THEN RAISE EXCEPTION 'rule: % cells open for both', bad; END IF;
  SELECT count(*) INTO bad FROM r WHERE early AND (m >= u OR m < u - 30);
  IF bad > 0 THEN RAISE EXCEPTION 'rule: % early cells outside the half hour', bad; END IF;
  -- An early reminder is two ticks or none; and whoever has none is open for the evening all day.
  SELECT count(*) INTO bad FROM (SELECT count(*) FILTER (WHERE early) n, count(*) FILTER (WHERE evening) e
    FROM r GROUP BY u, wt, on_) g WHERE n NOT IN (0, 2) OR (n = 0 AND e <> 96);
  IF bad > 0 THEN RAISE EXCEPTION 'rule: % users without exactly two ticks or a whole evening', bad; END IF;
  SELECT count(*) INTO bad FROM r WHERE m = 1260 AND NOT evening AND u <= 1260;
  IF bad > 0 THEN RAISE EXCEPTION 'rule: % users left out at 21:00', bad; END IF;
  -- Message on (and empty = on) never opens what message off does not.
  SELECT count(*) INTO bad FROM r a JOIN r b ON (a.u, a.wm, a.m) = (b.u, b.wm, b.m) WHERE a.early AND NOT b.early AND b.on_ = false;
  IF bad > 0 THEN RAISE EXCEPTION 'rule: % cells wider with the message on', bad; END IF;
  SELECT count(*) INTO bad FROM r a JOIN r b ON (a.u, a.wm, a.m) = (b.u, b.wm, b.m) WHERE a.on_ AND b.on_ IS NULL AND a.early <> b.early;
  IF bad > 0 THEN RAISE EXCEPTION 'rule: empty is not on in % cells', bad; END IF;
END $$;

-- 2. Named pairs: usual, wake, message on -> the first early minute asked at every minute of the day ('' = none).
DO $$
DECLARE c record; got text; last_m int;
BEGIN
  FOR c IN SELECT * FROM (VALUES
    ('19:00', '10:59'::time, true,  '18:30'), ('19:00:00', '10:59', true, '18:30'), (' 19:00 ', '10:59', true, '18:30'),
    ('18:15', NULL,          true,  '17:45'), ('20:01', '06:30', true, '19:31'),     ('23:00', '06:30', true, '22:30'),
    ('07:00', '06:00',       true,  '06:30'), ('07:00', '06:30', true, ''),          ('07:00', '06:30', false, '06:30'),
    ('06:00', '05:30',       true,  ''),      ('07:29', '07:00', true, ''),          ('07:29', '07:00', false, '06:59'),
    ('07:00', '07:00',       true,  ''),      ('07:00', '07:00', false, ''),         ('04:00', '01:30', true, '03:30'),
    ('07:10', '06:50',       false, ''),      ('07:20', '06:50', false, '06:50'),    ('07:00', NULL,   true, ''),
    ('07:00', NULL,          false, ''),      ('08:00', NULL,    true, '07:30'),     ('00:45', '06:30', true, ''),
    ('00:29', '00:00',       false, ''),      ('00:30', '00:00', false, '00:00'),    ('23:59', '06:30', true, '23:29'),
    ('7:00', '01:00',        true,  ''),      ('24:00', '01:00', true, ''),          ('19:60', '01:00', true, ''),
    ('19:00:60', '01:00',    true,  ''),      ('morning', '01:00', true, ''),        ('', '01:00', true, ''),
    (NULL, '01:00',          true,  ''),      ('19:00 PM', '01:00', true, '')
  ) v(usual, wake, on_, want) LOOP
    SELECT coalesce(pg_temp.clock(min(m)), ''), max(m) INTO got, last_m FROM generate_series(0, 1439) m
      WHERE public.workout_reminder_open(c.usual, c.wake, c.on_, 'early', pg_temp.at(m));
    IF got <> c.want THEN
      RAISE EXCEPTION 'pair % wake % on %: first early minute [%], expected [%]', c.usual, c.wake, c.on_, got, c.want;
    END IF;
    IF got <> '' AND last_m <> substr(btrim(c.usual), 1, 2)::int * 60 + substr(btrim(c.usual), 4, 2)::int - 1 THEN
      RAISE EXCEPTION 'pair %: early until minute %', c.usual, last_m;
    END IF;
  END LOOP;
  IF public.workout_reminder_open('21:00', '06:30', true, 'evening', pg_temp.at(1260)) IS NOT TRUE THEN RAISE EXCEPTION '21:00 at 21:00'; END IF;
  IF public.workout_reminder_open('21:01', '06:30', true, 'evening', pg_temp.at(1260)) IS NOT FALSE THEN RAISE EXCEPTION '21:01 at 21:00'; END IF;
  IF public.workout_reminder_open('22:30', '22:00', true, 'evening', pg_temp.at(1260)) IS NOT TRUE THEN RAISE EXCEPTION 'late waker at 21:00'; END IF;
  BEGIN
    PERFORM public.workout_reminder_open('19:00', '06:30', true, 'late', pg_temp.at(0));
    RAISE EXCEPTION 'unknown kind accepted' USING ERRCODE = 'P0002';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
  BEGIN
    PERFORM public.workout_reminder_open('19:00', '06:30', true, 'early', NULL);
    RAISE EXCEPTION 'empty time accepted' USING ERRCODE = 'P0002';
  EXCEPTION WHEN null_value_not_allowed THEN NULL; END;
END $$;

-- 3. The pick, the claim and the release, as the Edge Function's role.
INSERT INTO public.users (id) SELECT ('00000000-0000-4000-8000-00000000000' || n)::uuid FROM generate_series(1, 8) n;
-- User 2 is stored before user 1, so a pick without its own order gives the wrong second page.
INSERT INTO public.user_profile (user_id, preferred_workout_time, wake_up_time) VALUES
  ('00000000-0000-4000-8000-000000000002', ' 19:00:00 ', NULL),
  ('00000000-0000-4000-8000-000000000001', '19:00', '06:30'),
  ('00000000-0000-4000-8000-000000000003', '07:00', '06:30'),
  ('00000000-0000-4000-8000-000000000004', NULL, '06:30'),
  ('00000000-0000-4000-8000-000000000005', 'evening', '06:30'),
  ('00000000-0000-4000-8000-000000000006', '23:00', '06:30'),
  ('00000000-0000-4000-8000-000000000007', '19:15', '06:30');
SET ROLE service_role;
DO $$
DECLARE
  a uuid := '00000000-0000-4000-8000-000000000001'; morning uuid := '00000000-0000-4000-8000-000000000003';
  late uuid := '00000000-0000-4000-8000-000000000006'; noprofile uuid := '00000000-0000-4000-8000-000000000008';
  notime uuid := '00000000-0000-4000-8000-000000000004';
  d date := '2026-12-24'; e text; got text;
  t1830 timestamptz := '2026-12-24 18:30:03+05:30'; t2100 timestamptz := '2026-12-24 21:00:04+05:30';
BEGIN
  SELECT string_agg(right(user_id::text, 1) || '=' || usual_minute, ',' ORDER BY user_id) INTO got FROM public.workout_reminder_due(0, 100, t1830);
  IF got IS DISTINCT FROM '1=1140,2=1140' THEN RAISE EXCEPTION 'due 18:30: %', got; END IF;
  SELECT string_agg(right(user_id::text, 1), ',') INTO got FROM public.workout_reminder_due(1, 1, t1830);
  IF got IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'due page 2: %', got; END IF;
  SELECT string_agg(right(user_id::text, 1), ',' ORDER BY user_id) INTO got FROM public.workout_reminder_due(0, 100, '2026-12-24 18:45:00+05:30');
  IF got IS DISTINCT FROM '1,2,7' THEN RAISE EXCEPTION 'due 18:45: %', got; END IF;
  -- The pick asks with the message off; the claim refuses with it on.
  SELECT string_agg(right(user_id::text, 1), ',') INTO got FROM public.workout_reminder_due(0, 100, '2026-12-24 06:30:02+05:30');
  IF got IS DISTINCT FROM '3' THEN RAISE EXCEPTION 'due 06:30: %', got; END IF;
  IF public.workout_reminder_claim(morning, d, 'early', true, false, '2026-12-24 06:30:02+05:30') <> 'not_open' THEN RAISE EXCEPTION 'morning, on'; END IF;
  IF public.workout_reminder_claim(morning, d, 'early', true, false, '2026-12-24 06:45:02+05:30') <> 'not_open' THEN RAISE EXCEPTION 'morning, on, second tick'; END IF;
  IF public.workout_reminder_claim(morning, d, 'evening', true, false, t2100) <> 'ok' THEN RAISE EXCEPTION 'morning user keeps 21:00'; END IF;

  IF public.workout_reminder_claim(a, d, 'early', true, true, t1830) <> 'ok' THEN RAISE EXCEPTION 'dry'; END IF;
  IF EXISTS (SELECT 1 FROM public.workout_reminder_sends WHERE user_id = a) THEN RAISE EXCEPTION 'dry wrote'; END IF;
  IF public.workout_reminder_claim(a, d + 1, 'early', true, false, t1830) <> 'not_open' THEN RAISE EXCEPTION 'tomorrow'; END IF;
  IF public.workout_reminder_claim(a, d - 1, 'early', true, false, t1830) <> 'not_open' THEN RAISE EXCEPTION 'yesterday'; END IF;
  IF public.workout_reminder_claim(a, d, 'early', true, false, t1830) <> 'ok' THEN RAISE EXCEPTION 'first claim'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.workout_reminder_sends WHERE user_id = a AND sent_day = d AND kind = 'early' AND claimed_at = t1830) THEN
    RAISE EXCEPTION 'the record'; END IF;
  IF public.workout_reminder_claim(a, d, 'early', true, false, t1830 + interval '15 min') <> 'taken' THEN RAISE EXCEPTION 'second tick'; END IF;
  IF public.workout_reminder_claim(a, d, 'evening', true, false, t2100) <> 'taken' THEN RAISE EXCEPTION '21:00 after an early one'; END IF;
  IF public.workout_reminder_claim(a, d, 'evening', true, true, t2100) <> 'taken' THEN RAISE EXCEPTION 'dry sees taken'; END IF;
  SELECT string_agg(right(user_id::text, 1), ',' ORDER BY user_id) INTO got FROM public.workout_reminder_due(0, 100, '2026-12-24 18:45:00+05:30');
  IF got IS DISTINCT FROM '2,7' THEN RAISE EXCEPTION 'due after a claim: %', got; END IF;
  SELECT string_agg(right(user_id::text, 1), ',' ORDER BY user_id) INTO got FROM public.workout_reminder_due(0, 100, '2026-12-25 18:30:00+05:30');
  IF got IS DISTINCT FROM '1,2' THEN RAISE EXCEPTION 'due next day: %', got; END IF;

  IF public.workout_reminder_release(a, d, 'evening') THEN RAISE EXCEPTION 'released the other kind'; END IF;
  IF public.workout_reminder_release(a, d - 1, 'early') THEN RAISE EXCEPTION 'released another day'; END IF;
  IF NOT public.workout_reminder_release(a, d, 'early') THEN RAISE EXCEPTION 'release'; END IF;
  IF public.workout_reminder_release(a, d, 'early') THEN RAISE EXCEPTION 'released twice'; END IF;
  IF public.workout_reminder_claim(a, d, 'evening', true, false, t2100) <> 'ok' THEN RAISE EXCEPTION '21:00 after a refusal'; END IF;
  -- A kind left at the released 'early' could not be given back after a refusal at 21:00.
  IF NOT EXISTS (SELECT 1 FROM public.workout_reminder_sends WHERE user_id = a AND sent_day = d AND kind = 'evening' AND claimed_at = t2100) THEN
    RAISE EXCEPTION '21:00 row';
  END IF;
  IF public.workout_reminder_claim(a, d + 1, 'early', true, false, t1830 + interval '1 day') <> 'ok' THEN RAISE EXCEPTION 'next day'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.workout_reminder_sends
                 WHERE user_id = a AND sent_day = d + 1 AND kind = 'early' AND claimed_at = t1830 + interval '1 day') THEN
    RAISE EXCEPTION 'next day row';
  END IF;

  IF public.workout_reminder_claim(late, d, 'evening', true, false, t2100) <> 'not_open' THEN RAISE EXCEPTION '23:00 at 21:00'; END IF;
  IF public.workout_reminder_claim(late, d, 'early', true, false, '2026-12-24 22:30:00+05:30') <> 'ok' THEN RAISE EXCEPTION '23:00 at 22:30'; END IF;
  IF public.workout_reminder_claim(notime, d, 'early', true, false, t1830) <> 'not_open' THEN RAISE EXCEPTION 'no time, early'; END IF;
  IF public.workout_reminder_claim(notime, d, 'evening', true, false, t2100) <> 'ok' THEN RAISE EXCEPTION 'no time, evening'; END IF;
  IF public.workout_reminder_claim(noprofile, d, 'evening', NULL, false, t2100) <> 'ok' THEN RAISE EXCEPTION 'no profile, evening'; END IF;
  BEGIN
    PERFORM public.workout_reminder_claim('99999999-9999-4999-8999-999999999999', d, 'evening', true, false, t2100);
    RAISE EXCEPTION 'unknown user claimed' USING ERRCODE = 'P0002';
  EXCEPTION WHEN foreign_key_violation THEN NULL; END;
END $$;
RESET ROLE;
DELETE FROM public.users WHERE id = '00000000-0000-4000-8000-000000000001';
DO $$ BEGIN
  IF EXISTS (SELECT 1 FROM public.workout_reminder_sends WHERE user_id = '00000000-0000-4000-8000-000000000001') THEN RAISE EXCEPTION 'cascade'; END IF;
END $$;
SELECT 'cases ok';
