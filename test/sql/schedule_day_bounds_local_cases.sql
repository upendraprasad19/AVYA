-- test/sql/schedule_day_bounds_local_cases.sql — cases for public.schedule_day_bounds (OI-538 Landing 4c).
-- Run by test/sql/schedule_day_bounds_local.sh on a LOCAL replica only. Each case RAISEs on failure; the last line printed
-- on success is "ALL CASES PASSED".
\set ON_ERROR_STOP 1

-- u1 lists the weeks of 2026-11-23 and 2026-11-30 (an unlisted 2026-11-16 week row exists); u2 has a week row but no
-- plan row; u3 lists 2026-11-30 only (one key outside that week, one dropped row in it); u4 a non-object `days`; u5 a
-- non-array `weeks`; u6 century leap years; u7 a listed week with no valid key at all; u8 one listed week row over the
-- 262144-byte bound and one small; u9 a manifest over the 65536-byte bound; u10 lists u11's Monday and owns no week row.
-- B-pass seat A folds: u8 also lists a week stored between 262144 and 524288 bytes (skipped_weeks 2); u12 lists 261
-- entries (over the 260-entry bound: manifest_skipped); u13 lists exactly 260 entries, most of them junk (an impossible
-- date, other spellings of its unlisted Monday, a number, an object, a duplicate), and its one real week holds day values
-- of every JSON type. u8 lists its mid-size week twice (counted once).
INSERT INTO public.users (id) VALUES
  ('00000000-0000-0000-0000-000000000001'), ('00000000-0000-0000-0000-000000000002'),
  ('00000000-0000-0000-0000-000000000003'), ('00000000-0000-0000-0000-000000000004'),
  ('00000000-0000-0000-0000-000000000005'), ('00000000-0000-0000-0000-000000000006'),
  ('00000000-0000-0000-0000-000000000007'), ('00000000-0000-0000-0000-000000000008'),
  ('00000000-0000-0000-0000-000000000009'), ('00000000-0000-0000-0000-000000000010'),
  ('00000000-0000-0000-0000-000000000011'), ('00000000-0000-0000-0000-000000000012'),
  ('00000000-0000-0000-0000-000000000013');

INSERT INTO public.user_workout_plan (user_id, weeks) VALUES
  ('00000000-0000-0000-0000-000000000001', '["2026-11-23","2026-11-30"]'),
  ('00000000-0000-0000-0000-000000000003', '["2026-11-30"]'),
  ('00000000-0000-0000-0000-000000000004', '["2026-11-30"]'),
  ('00000000-0000-0000-0000-000000000005', '{"2026-11-30": true}'),
  ('00000000-0000-0000-0000-000000000006', '["2000-02-28","2100-02-22"]'),
  ('00000000-0000-0000-0000-000000000007', '["2026-11-30"]'),
  ('00000000-0000-0000-0000-000000000008', '["2026-12-07","2026-12-14","2026-12-21","2026-12-21"]'),
  ('00000000-0000-0000-0000-000000000010', '["2026-12-21"]'),
  ('00000000-0000-0000-0000-000000000011', '["2026-12-21"]');

INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES
  ('00000000-0000-0000-0000-000000000001', '2026-11-23', '{
     "schedule_2026-11-23": {"type": "workout", "status": "completed", "reason": "pre_onboarding"},
     "schedule_2026-11-24": {"type": "rest", "status": "rest"},
     "schedule_2026-11-25": {"type": "workout", "status": "moved"},
     "schedule_2026-12-03": {"type": "workout", "status": "planned", "workout_name": "Stray next-week key"},
     "schedule_2026-02-30": {"type": "workout", "status": "planned"},
     "schedule_2026-13-01": {"type": "workout", "status": "planned"},
     "schedule_0000-01-01": {"type": "workout", "status": "planned"},
     "schedule_x": {"type": "workout", "status": "planned"},
     "foo": {"type": "workout"},
     "schedule_2026-11-27": {},
     "schedule_2026-11-00": {"type": "workout", "status": "planned"}
   }'),
  ('00000000-0000-0000-0000-000000000001', '2026-11-30', '{
     "schedule_2026-11-30": {"type": "workout", "status": "planned"},
     "schedule_2026-12-01": {"type": "rest", "status": "rest"},
     "schedule_2026-12-06": "not an object"
   }'),
  ('00000000-0000-0000-0000-000000000001', '2026-11-16', '{"schedule_2026-11-16": {"type": "workout", "status": "completed"}}'),
  ('00000000-0000-0000-0000-000000000002', '2026-11-30', '{"schedule_2026-11-30": {"type": "workout", "status": "planned"}}'),
  ('00000000-0000-0000-0000-000000000003', '2026-11-30', '{"schedule_2024-02-29": {"type": "workout"}, "schedule_2026-12-02": {"type": "workout", "status": "dropped"}}'),
  ('00000000-0000-0000-0000-000000000004', '2026-11-30', '[]'),
  ('00000000-0000-0000-0000-000000000005', '2026-11-30', '{"schedule_2026-11-30": {"type": "workout", "status": "planned"}}'),
  ('00000000-0000-0000-0000-000000000006', '2000-02-28', '{"schedule_2000-02-29": {"type": "workout", "status": "planned"}}'),
  ('00000000-0000-0000-0000-000000000006', '2100-02-22', '{"schedule_2100-02-29": {"type": "workout", "status": "planned"}, "schedule_2100-02-28": {"type": "rest"}}'),
  ('00000000-0000-0000-0000-000000000007', '2026-11-30', '{"schedule_2026-11-31": {"type": "workout"}, "x": {}}'),
  ('00000000-0000-0000-0000-000000000008', '2026-12-14', '{"schedule_2026-12-16": {"type": "workout", "status": "planned"}}'),
  ('00000000-0000-0000-0000-000000000011', '2026-12-21', '{"schedule_2026-12-22": {"type": "workout", "status": "planned"}}');

-- u8's oversized week: an early day key plus about 1.3 MB of random hex (compresses far less than 5x): skipped, counted.
INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
SELECT '00000000-0000-0000-0000-000000000008', '2026-12-07',
       jsonb_build_object(
         'schedule_2026-12-07', jsonb_build_object('type', 'workout', 'status', 'completed'),
         'pad', (SELECT string_agg(md5(random()::text || g::text), '') FROM generate_series(1, 40000) g));

-- u8's second oversized week, stored between the 262144-byte bound and twice it (asserted below): skipped, counted.
INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
SELECT '00000000-0000-0000-0000-000000000008', '2026-12-21',
       jsonb_build_object(
         'schedule_2026-12-27', jsonb_build_object('type', 'workout', 'status', 'planned'),
         'pad', (SELECT string_agg(md5(random()::text || g::text), '') FROM generate_series(1, 12000) g));

-- u12: 261 listed Mondays (one real week among them): over the entry bound, reported, nothing read.
INSERT INTO public.user_workout_plan (user_id, weeks)
SELECT '00000000-0000-0000-0000-000000000012',
       (SELECT jsonb_agg(to_char(date '2021-01-04' + 7 * g, 'YYYY-MM-DD')) FROM generate_series(0, 260) g);
INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES
  ('00000000-0000-0000-0000-000000000012', '2021-01-04', '{"schedule_2021-01-05": {"type": "workout", "status": "planned"}}');

-- u13: exactly 260 entries: the real week twice, junk, then filler strings; its unlisted week row must never count.
INSERT INTO public.user_workout_plan (user_id, weeks)
SELECT '00000000-0000-0000-0000-000000000013',
       jsonb_build_array('2026-11-30', '2026-11-30', '2026-02-30', '2026-11-23T00:00:00', ' 2026-11-23', '26-11-23',
                         20261130, jsonb_build_object('2026-11-23', true), jsonb_build_array('2026-11-23'), '0000-01-01')
       || (SELECT jsonb_agg('filler-' || g) FROM generate_series(1, 250) g);
INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES
  ('00000000-0000-0000-0000-000000000013', '2026-11-30', '{
     "schedule_2026-11-30": [],
     "schedule_2026-12-01": 5,
     "schedule_2026-12-02": true,
     "schedule_2026-12-03": null,
     "schedule_2026-12-04": "text",
     "schedule_2026-12-05": {"type": "rest", "status": "rest"}
   }'),
  ('00000000-0000-0000-0000-000000000013', '2026-11-23', '{"schedule_2026-11-23": {"type": "workout", "status": "completed"}}');

-- u9: the real week is listed, but the manifest is padded with random entries far past the bound.
INSERT INTO public.user_workout_plan (user_id, weeks)
SELECT '00000000-0000-0000-0000-000000000009',
       jsonb_build_array('2026-12-07') || (SELECT jsonb_agg(md5(random()::text || g::text)) FROM generate_series(1, 40000) g);
INSERT INTO public.user_schedule_weeks (user_id, week_start, days) VALUES
  ('00000000-0000-0000-0000-000000000009', '2026-12-07', '{"schedule_2026-12-08": {"type": "workout", "status": "planned"}}');

DO $c$
DECLARE
  u uuid[] := ARRAY['00000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000000002',
                    '00000000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-000000000004',
                    '00000000-0000-0000-0000-000000000005', '00000000-0000-0000-0000-000000000006',
                    '00000000-0000-0000-0000-000000000007', '00000000-0000-0000-0000-000000000008',
                    '00000000-0000-0000-0000-000000000009', '00000000-0000-0000-0000-000000000010',
                    '00000000-0000-0000-0000-000000000012', '00000000-0000-0000-0000-000000000013']::uuid[];
  got text;
  -- user first last skipped_weeks manifest_skipped ('-' = null). u2 (no plan row) and u11 (not asked) are absent.
  want text := '00000000-0000-0000-0000-000000000001 2026-11-23 2026-12-01 0 f|'
            || '00000000-0000-0000-0000-000000000003 2026-12-02 2026-12-02 0 f|'
            || '00000000-0000-0000-0000-000000000004 - - 0 f|'
            || '00000000-0000-0000-0000-000000000005 - - 0 f|'
            || '00000000-0000-0000-0000-000000000006 2000-02-29 2100-02-28 0 f|'
            || '00000000-0000-0000-0000-000000000007 - - 0 f|'
            || '00000000-0000-0000-0000-000000000008 2026-12-16 2026-12-16 2 f|'
            || '00000000-0000-0000-0000-000000000009 - - 0 t|'
            || '00000000-0000-0000-0000-000000000010 - - 0 f|'
            || '00000000-0000-0000-0000-000000000012 - - 0 t|'
            || '00000000-0000-0000-0000-000000000013 2026-12-05 2026-12-05 0 f';
  big uuid[];
  raised boolean;
BEGIN
  -- The mid-size row really sits in the band the bound must cut (else the case proves nothing).
  IF NOT (SELECT pg_column_size(w.days) BETWEEN 262145 AND 524288 FROM public.user_schedule_weeks w
          WHERE w.user_id = '00000000-0000-0000-0000-000000000008' AND w.week_start = '2026-12-21') THEN
    RAISE EXCEPTION 'SETUP u8 mid-size row is % bytes stored, not in (262144, 524288]',
      (SELECT pg_column_size(w.days) FROM public.user_schedule_weeks w
       WHERE w.user_id = '00000000-0000-0000-0000-000000000008' AND w.week_start = '2026-12-21');
  END IF;
  IF (SELECT jsonb_array_length(p.weeks) FROM public.user_workout_plan p
      WHERE p.user_id = '00000000-0000-0000-0000-000000000013') <> 260 THEN
    RAISE EXCEPTION 'SETUP u13 does not list exactly 260 entries';
  END IF;
  SELECT string_agg(b.user_id || ' ' || coalesce(b.first_day::text, '-') || ' ' || coalesce(b.last_day::text, '-')
                    || ' ' || b.skipped_weeks || ' ' || CASE WHEN b.manifest_skipped THEN 't' ELSE 'f' END,
                    '|' ORDER BY b.user_id)
    INTO got FROM public.schedule_day_bounds(u) b;
  IF got IS DISTINCT FROM want THEN RAISE EXCEPTION 'FAIL bounds: got %, want %', got, want; END IF;

  -- One user alone gives the same row (no cross-user mixing).
  SELECT string_agg(b.user_id || ' ' || b.first_day || ' ' || b.last_day, '|') INTO got
    FROM public.schedule_day_bounds(ARRAY['00000000-0000-0000-0000-000000000003']::uuid[]) b;
  IF got IS DISTINCT FROM '00000000-0000-0000-0000-000000000003 2026-12-02 2026-12-02' THEN
    RAISE EXCEPTION 'FAIL single user: %', got;
  END IF;

  -- Cross-user: u10 asked ALONE lists the Monday u11 has a week row for; it must not get u11's day.
  SELECT string_agg(b.user_id || ' ' || coalesce(b.first_day::text, '-'), '|') INTO got
    FROM public.schedule_day_bounds(ARRAY['00000000-0000-0000-0000-000000000010']::uuid[]) b;
  IF got IS DISTINCT FROM '00000000-0000-0000-0000-000000000010 -' THEN
    RAISE EXCEPTION 'FAIL cross-user: %', got;
  END IF;

  -- An empty list gives nothing.
  IF (SELECT count(*) FROM public.schedule_day_bounds(ARRAY[]::uuid[])) <> 0 THEN RAISE EXCEPTION 'FAIL empty list'; END IF;

  -- 100 users allowed, 101 refused.
  SELECT array_agg(gen_random_uuid()) INTO big FROM generate_series(1, 100);
  PERFORM * FROM public.schedule_day_bounds(big);
  big := big || gen_random_uuid();
  raised := false;
  BEGIN
    PERFORM * FROM public.schedule_day_bounds(big);
  EXCEPTION WHEN SQLSTATE '22023' THEN raised := true;
  END;
  IF NOT raised THEN RAISE EXCEPTION 'FAIL 101 users accepted'; END IF;

  raised := false;
  BEGIN
    PERFORM * FROM public.schedule_day_bounds(NULL);
  EXCEPTION WHEN SQLSTATE '22004' THEN raised := true;
  END;
  IF NOT raised THEN RAISE EXCEPTION 'FAIL null accepted'; END IF;
END
$c$;

-- Privilege: anon and authenticated are refused by the database itself.
DO $p$
DECLARE
  r text;
  raised boolean;
BEGIN
  FOREACH r IN ARRAY ARRAY['anon', 'authenticated'] LOOP
    raised := false;
    BEGIN
      EXECUTE format('SET LOCAL ROLE %I', r);
      PERFORM * FROM public.schedule_day_bounds(ARRAY['00000000-0000-0000-0000-000000000001']::uuid[]);
    EXCEPTION WHEN insufficient_privilege THEN raised := true;
    END;
    RESET ROLE;
    IF NOT raised THEN RAISE EXCEPTION 'FAIL % can execute', r; END IF;
  END LOOP;
END
$p$;

SELECT 'ALL CASES PASSED';
