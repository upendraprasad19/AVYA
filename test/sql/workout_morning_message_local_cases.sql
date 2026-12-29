-- Cases for test/sql/workout_morning_message_local.sh (first month 2a-2). LOCAL ONLY. Any broken case raises.
SET timezone = 'UTC';

CREATE OR REPLACE FUNCTION pg_temp.at(m int) RETURNS timestamptz LANGUAGE sql AS
  $$ SELECT ('2026-12-24 00:00:00+05:30'::timestamptz + make_interval(mins => m)) $$;
CREATE OR REPLACE FUNCTION pg_temp.clock(m int) RETURNS text LANGUAGE sql AS
  $$ SELECT lpad((m / 60)::text, 2, '0') || ':' || lpad((m % 60)::text, 2, '0') $$;

-- 1. The grid of 220 (wake-up times on and beside every quarter, and none; message on / off / empty), with the quarter
--    hours the app offers among the usual times.
DO $$
DECLARE bad int; cells int;
BEGIN
  CREATE TEMP TABLE r AS
  SELECT u, w.t AS wt, mo.on_, t.m,
         public.workout_reminder_open(pg_temp.clock(u), w.t, mo.on_, 'early', pg_temp.at(t.m))   AS early,
         public.workout_reminder_open(pg_temp.clock(u), w.t, mo.on_, 'morning', pg_temp.at(t.m)) AS morning,
         public.workout_reminder_open(pg_temp.clock(u), w.t, mo.on_, 'evening', pg_temp.at(t.m)) AS evening,
         public.open_220(pg_temp.clock(u), w.t, mo.on_, 'early', pg_temp.at(t.m))   AS early_220,
         public.open_220(pg_temp.clock(u), w.t, mo.on_, 'evening', pg_temp.at(t.m)) AS evening_220,
         coalesce((extract(hour FROM w.t) * 60 + extract(minute FROM w.t))::int, 420) AS wm,
         ((u - 30 + 14) / 15) * 15 AS f
  FROM (SELECT generate_series(0, 1439, 29) u UNION SELECT generate_series(210, 810, 15)) us
  CROSS JOIN (SELECT NULL::time AS t UNION ALL
              SELECT make_time(x / 60, x % 60, 0) FROM generate_series(0, 1439, 15) q
              CROSS JOIN LATERAL (VALUES (q), (q + 1), (q + 14)) v(x) WHERE q % 45 = 0 OR q BETWEEN 300 AND 510) w
  CROSS JOIN (VALUES (true), (false), (NULL::boolean)) mo(on_)
  CROSS JOIN (SELECT generate_series(0, 1425, 15) AS m) t;
  SELECT count(*) INTO cells FROM r WHERE morning;
  IF cells < 10000 THEN RAISE EXCEPTION 'grid: only % open cells', cells; END IF;

  SELECT count(*) INTO bad FROM r WHERE early IS DISTINCT FROM early_220 OR evening IS DISTINCT FROM evening_220;
  IF bad > 0 THEN RAISE EXCEPTION 'grid: % cells answer other than 220', bad; END IF;
  SELECT count(*) INTO bad FROM r WHERE morning IS NULL;
  IF bad > 0 THEN RAISE EXCEPTION 'grid: % cells without an answer', bad; END IF;
  SELECT count(*) INTO bad FROM (SELECT 1 FROM r GROUP BY u, wt, on_ HAVING bool_or(early) AND bool_or(morning)) g;
  IF bad > 0 THEN RAISE EXCEPTION 'grid: % people with both kinds', bad; END IF;
  SELECT count(*) INTO bad FROM r WHERE morning AND on_ IS DISTINCT FROM false AND m > (wm / 15) * 15;
  IF bad > 0 THEN RAISE EXCEPTION 'grid: % cells after the morning message', bad; END IF;
  SELECT count(*) INTO bad FROM r WHERE morning AND (m < f OR m >= u OR f < 210 OR f > 705);
  IF bad > 0 THEN RAISE EXCEPTION 'grid: % cells outside the time', bad; END IF;
  -- Nobody is left out: a usual time in those hours without an early reminder is open at f itself.
  SELECT count(*) INTO bad FROM (SELECT 1 FROM r WHERE u >= 30 AND f BETWEEN 210 AND 705
    GROUP BY u, wt, on_ HAVING NOT bool_or(early) AND NOT coalesce(bool_or(morning) FILTER (WHERE m = f), false)) g;
  IF bad > 0 THEN RAISE EXCEPTION 'grid: % people get neither', bad; END IF;
  SELECT count(*) INTO bad FROM r a JOIN r b ON (a.u, a.wm, a.m) = (b.u, b.wm, b.m) WHERE a.on_ AND b.on_ IS NULL AND a.morning <> b.morning;
  IF bad > 0 THEN RAISE EXCEPTION 'grid: empty is not on in % cells', bad; END IF;
END $$;

-- 2. Named people: usual, wake, message on -> the first and last quarter it is open ('' = never).
DO $$
DECLARE c record; got text;
BEGIN
  FOR c IN SELECT * FROM (VALUES
    ('07:30', '07:00'::time, true, '07:00-07:00'), ('07:30', NULL, true, '07:00-07:00'), ('07:30', '07:00', false, ''),
    ('06:30', '07:00', true, '06:00-06:15'),       ('06:30', '07:00', false, '06:00-06:15'),
    ('05:15', '05:00', true, '04:45-05:00'),       ('07:20', '06:50', true, ''),         ('07:10', '06:50', true, '06:45-06:45'),
    ('07:15', '06:50', false, '06:45-07:00'),      ('04:00', '05:00', true, '03:30-03:45'), ('03:55', '05:00', true, '03:30-03:45'),
    ('03:45', '05:00', true, ''),                  ('12:15', '14:00', true, '11:45-12:00'), ('12:16', '14:00', true, ''),
    ('19:00', '07:00', true, ''),                  ('00:15', '07:00', true, ''),         ('soon', '07:00', true, ''),
    (NULL, '07:00', true, ''),                     (' 06:30:00 ', '07:00', true, '06:00-06:15')
  ) v(usual, wake, on_, want) LOOP
    SELECT coalesce(pg_temp.clock(min(m)) || '-' || pg_temp.clock(max(m)), '') INTO got FROM generate_series(0, 1425, 15) m
      WHERE public.workout_reminder_open(c.usual, c.wake, c.on_, 'morning', pg_temp.at(m));
    IF got <> c.want THEN RAISE EXCEPTION '% wake % on %: [%], expected [%]', c.usual, c.wake, c.on_, got, c.want; END IF;
  END LOOP;
  BEGIN
    PERFORM public.workout_reminder_open('19:00', '06:30', true, 'late', pg_temp.at(0));
    RAISE EXCEPTION 'unknown kind accepted' USING ERRCODE = 'P0002';
  EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;

-- 3. The pick and the claim, as the Edge Function's role. Card: 1 today, 2 today (stored first), 3 none, 4 other days.
INSERT INTO public.users (id) SELECT ('00000000-0000-4000-8000-00000000000' || n)::uuid FROM generate_series(1, 6) n;
INSERT INTO public.user_profile (user_id, preferred_workout_time, wake_up_time) VALUES
  ('00000000-0000-4000-8000-000000000002', '06:30', '07:00'),
  ('00000000-0000-4000-8000-000000000001', '07:30', '07:00'),
  ('00000000-0000-4000-8000-000000000003', '06:30', '07:00'),
  ('00000000-0000-4000-8000-000000000004', '06:30', '07:00'),
  ('00000000-0000-4000-8000-000000000005', '07:05', '06:36'),
  ('00000000-0000-4000-8000-000000000006', '19:00', '07:00');
INSERT INTO public.user_day_cards (user_id, days) VALUES
  ('00000000-0000-4000-8000-000000000002', '{"2026-12-24": {"w": "Push"}, "2026-12-25": {"w": "Pull"}}'),
  ('00000000-0000-4000-8000-000000000001', '{"2026-12-24": {"w": "Push"}}'),
  ('00000000-0000-4000-8000-000000000004', '{"2026-12-23": {"w": "Push"}, "2026-12-26": {"w": "Push"}}'),
  ('00000000-0000-4000-8000-000000000005', '{"2026-12-24": {"w": "Push"}}'),
  ('00000000-0000-4000-8000-000000000006', '{"2026-12-24": {"w": "Push"}}');
SET ROLE service_role;
DO $$
DECLARE
  a uuid := '00000000-0000-4000-8000-000000000001'; b uuid := '00000000-0000-4000-8000-000000000002';
  e uuid := '00000000-0000-4000-8000-000000000006';
  d date := '2026-12-24'; got text;
  t0600 timestamptz := '2026-12-24 06:00:02+05:30'; t0700 timestamptz := '2026-12-24 07:00:02+05:30';
  t2100 timestamptz := '2026-12-24 21:00:04+05:30';
BEGIN
  SELECT string_agg(right(user_id::text, 1) || '=' || usual_minute, ',' ORDER BY user_id) INTO got FROM public.workout_morning_due(0, 100, t0600);
  IF got IS DISTINCT FROM '2=390' THEN RAISE EXCEPTION 'due 06:00: %', got; END IF;
  SELECT string_agg(right(user_id::text, 1), ',' ORDER BY user_id) INTO got FROM public.workout_morning_due(0, 100, '2026-12-24 06:15:00+05:30');
  IF got IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'due 06:15: %', got; END IF;
  -- 5: wake 06:36, training 07:05. Open with the message off alone: with it on the early reminder is for them.
  SELECT string_agg(right(user_id::text, 1), ',' ORDER BY user_id) INTO got FROM public.workout_morning_due(0, 100, '2026-12-24 06:45:00+05:30');
  IF got IS NOT NULL THEN RAISE EXCEPTION 'due 06:45: %', got; END IF;
  SELECT string_agg(right(user_id::text, 1), ',' ORDER BY user_id) INTO got FROM public.workout_morning_due(0, 100, t0700);
  IF got IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'due 07:00: %', got; END IF;
  -- The day is the IST one: 18:35 UTC on the 24th is the 25th, long before anybody is due.
  SELECT string_agg(right(user_id::text, 1), ',' ORDER BY user_id) INTO got FROM public.workout_morning_due(0, 100, '2026-12-25 06:00:00+05:30');
  IF got IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'due next day: %', got; END IF;

  IF public.workout_reminder_claim(b, d, 'morning', true, true, t0600) <> 'ok' THEN RAISE EXCEPTION 'dry'; END IF;
  IF EXISTS (SELECT 1 FROM public.workout_reminder_sends WHERE user_id = b) THEN RAISE EXCEPTION 'dry wrote'; END IF;
  IF public.workout_reminder_claim(b, d, 'early', true, false, t0600) <> 'not_open' THEN RAISE EXCEPTION 'early for a morning person'; END IF;
  IF public.workout_reminder_claim(b, d, 'morning', true, false, t0600) <> 'ok' THEN RAISE EXCEPTION 'claim'; END IF;
  IF public.workout_reminder_claim(b, d, 'morning', true, false, t0600 + interval '15 min') <> 'taken' THEN RAISE EXCEPTION 'second tick'; END IF;
  IF public.workout_reminder_claim(b, d, 'morning', true, true, t0600) <> 'taken' THEN RAISE EXCEPTION 'dry sees taken'; END IF;
  SELECT string_agg(right(user_id::text, 1), ',') INTO got FROM public.workout_morning_due(0, 100, '2026-12-24 06:15:00+05:30');
  IF got IS NOT NULL THEN RAISE EXCEPTION 'due after a claim: %', got; END IF;
  IF public.workout_reminder_claim(b, d, 'morning', true, false, t0700 + interval '15 min') <> 'not_open' THEN RAISE EXCEPTION 'after the message'; END IF;

  -- The 21:00 nudge follows once.
  IF public.workout_reminder_claim(b, d, 'evening', true, true, t2100) <> 'ok' THEN RAISE EXCEPTION '21:00, dry'; END IF;
  IF public.workout_reminder_claim(b, d, 'evening', true, false, t2100) <> 'ok' THEN RAISE EXCEPTION '21:00'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.workout_reminder_sends WHERE user_id = b AND sent_day = d AND kind = 'evening' AND claimed_at = t2100) THEN
    RAISE EXCEPTION '21:00 row'; END IF;
  IF public.workout_reminder_claim(b, d, 'evening', true, false, t2100) <> 'taken' THEN RAISE EXCEPTION '21:00 twice'; END IF;
  IF public.workout_reminder_claim(b, d, 'evening', true, true, t2100) <> 'taken' THEN RAISE EXCEPTION '21:00 twice, dry'; END IF;

  -- An ordinary early reminder still ends the day.
  IF public.workout_reminder_claim(e, d, 'early', true, false, '2026-12-24 18:30:00+05:30') <> 'ok' THEN RAISE EXCEPTION 'early'; END IF;
  IF public.workout_reminder_claim(e, d, 'evening', true, false, t2100) <> 'taken' THEN RAISE EXCEPTION '21:00 after an early one'; END IF;
  IF public.workout_reminder_claim(e, d, 'evening', true, true, t2100) <> 'taken' THEN RAISE EXCEPTION '21:00 after an early one, dry'; END IF;

  -- A refused push gives the day back, and only its own kind.
  IF public.workout_reminder_claim(a, d, 'morning', true, false, t0700) <> 'ok' THEN RAISE EXCEPTION 'claim a'; END IF;
  IF public.workout_reminder_release(a, d, 'early') THEN RAISE EXCEPTION 'released the other kind'; END IF;
  IF NOT public.workout_reminder_release(a, d, 'morning') THEN RAISE EXCEPTION 'release'; END IF;
  SELECT string_agg(right(user_id::text, 1), ',') INTO got FROM public.workout_morning_due(0, 100, t0700);
  IF got IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'due after a release: %', got; END IF;
  IF public.workout_reminder_claim(a, d, 'morning', true, false, t0700) <> 'ok' THEN RAISE EXCEPTION 'claim a again'; END IF;
  -- A morning row of the day before does not hold the next day.
  IF public.workout_reminder_claim(a, d + 1, 'morning', true, false, t0700 + interval '1 day') <> 'ok' THEN RAISE EXCEPTION 'next day'; END IF;
END $$;
RESET ROLE;

-- 4. The pick holds everybody the claim says ok to, whatever the preference: 12 usual times x wake-up times x every quarter.
DO $$
DECLARE bad int; n int;
BEGIN
  TRUNCATE public.workout_reminder_sends;
  INSERT INTO public.users SELECT md5(u || '/' || coalesce(w::text, 'none'))::uuid
    FROM generate_series(225, 750, 35) u CROSS JOIN (SELECT NULL::int w UNION SELECT generate_series(290, 500, 14)) x;
  INSERT INTO public.user_profile SELECT md5(u || '/' || coalesce(w::text, 'none'))::uuid, pg_temp.clock(u), make_time(w / 60, w % 60, 0)
    FROM generate_series(225, 750, 35) u CROSS JOIN (SELECT NULL::int w UNION SELECT generate_series(290, 500, 14)) x;
  INSERT INTO public.user_day_cards (user_id, days) SELECT user_id, '{"2026-12-24": {}}' FROM public.user_profile
    ON CONFLICT (user_id) DO UPDATE SET days = excluded.days;
  WITH t AS (SELECT pg_temp.at(m) AS now_ FROM generate_series(180, 780, 15) m),
  ok AS (SELECT t.now_, p.user_id FROM t CROSS JOIN public.user_profile p CROSS JOIN (VALUES (true), (false)) o(on_)
         WHERE public.workout_reminder_claim(p.user_id, '2026-12-24', 'morning', o.on_, true, t.now_) = 'ok' GROUP BY 1, 2),
  due AS (SELECT t.now_, q.user_id FROM t CROSS JOIN LATERAL public.workout_morning_due(0, 1000, t.now_) q)
  SELECT count(*) FILTER (WHERE ok.user_id IS NULL OR due.user_id IS NULL), count(*) INTO bad, n
  FROM ok FULL JOIN due ON (ok.now_, ok.user_id) = (due.now_, due.user_id);
  IF n < 150 THEN RAISE EXCEPTION 'pick: only % cases', n; END IF;
  IF bad > 0 THEN RAISE EXCEPTION 'pick: % of % cases differ from the claim', bad, n; END IF;
  -- The second page goes on where the first ended.
  SELECT count(DISTINCT user_id) INTO n FROM (SELECT user_id FROM public.workout_morning_due(0, 1, pg_temp.at(420))
    UNION ALL SELECT user_id FROM public.workout_morning_due(1, 1, pg_temp.at(420))) p;
  IF n <> 2 THEN RAISE EXCEPTION 'pick: page 2 repeats page 1'; END IF;
END $$;
SELECT 'cases ok';
