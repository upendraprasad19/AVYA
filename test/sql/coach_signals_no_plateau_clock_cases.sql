-- test/sql/coach_signals_no_plateau_clock_cases.sql
-- Clock cases for test/sql/coach_signals_no_plateau_local.sh (OI-538 Landing 4d-i, diagnose 65d0a1). LOCAL ONLY.
-- The replica holds a CLOCKED copy of the file under test: every now() replaced by public.test_now(), which reads the
-- setting test.now. The script runs this file at two instants (psql variable inst): 02:00 IST, inside the 00:00-05:30
-- gap where the UTC date is the day before the IST date, and 12:00 IST. The IST answers below are the same at both; a
-- function that takes its day from UTC gives other answers at 02:00 (B-pass seat A F2: the main cases alone held only
-- when the container clock happened to be in the gap).
-- Every user has no messages (silent term 0.3), no workouts unless stated, no sleep unless stated (term 0).
\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('test.now', :'inst', true);

CREATE TEMP TABLE t_today AS SELECT (public.test_now() AT TIME ZONE 'Asia/Kolkata')::date AS d;

INSERT INTO public.users (id, created_at) VALUES
  ('00000000-0000-0000-0000-0000000000d1', public.test_now() - interval '100 days'),  -- K1 one workout on IST today-8
  ('00000000-0000-0000-0000-0000000000d2', public.test_now() - interval '100 days'),  -- K2 weigh-in IST today-1
  ('00000000-0000-0000-0000-0000000000d3', public.test_now() - interval '100 days'),  -- K3 sleep 4 h on IST today-7
  ('00000000-0000-0000-0000-0000000000d4', public.test_now() - interval '100 days'),  -- K4 sleep 2 h on IST today-8
  ('00000000-0000-0000-0000-0000000000d5', public.test_now() - interval '100 days'),  -- K5 weigh-in IST today+3 only
  ('00000000-0000-0000-0000-0000000000d6', public.test_now() - interval '100 days'),  -- K6 one workout on IST today-7
  ('00000000-0000-0000-0000-0000000000d7', public.test_now() - interval '100 days'),  -- K7 weigh-in IST today
  ('00000000-0000-0000-0000-0000000000d8', public.test_now() - interval '100 days'),  -- K8 weigh-in IST today+1 only
  ('00000000-0000-0000-0000-0000000000d9', public.test_now() - interval '100 days'),  -- K9 weigh-ins today-2 and today+3
  ('00000000-0000-0000-0000-0000000000da', public.test_now() - interval '100 days');  -- K10 a message dated 30 days ahead
INSERT INTO public.workout_logs (user_id, date) VALUES
  ('00000000-0000-0000-0000-0000000000d1', (SELECT d FROM t_today) - 8),
  ('00000000-0000-0000-0000-0000000000d6', (SELECT d FROM t_today) - 7);
INSERT INTO public.weight_logs (user_id, date, weight_kg) VALUES
  ('00000000-0000-0000-0000-0000000000d2', (SELECT d FROM t_today) - 1, 80),
  ('00000000-0000-0000-0000-0000000000d5', (SELECT d FROM t_today) + 3, 80),
  ('00000000-0000-0000-0000-0000000000d7', (SELECT d FROM t_today), 80),
  ('00000000-0000-0000-0000-0000000000d8', (SELECT d FROM t_today) + 1, 80),
  ('00000000-0000-0000-0000-0000000000d9', (SELECT d FROM t_today) - 2, 80),
  ('00000000-0000-0000-0000-0000000000d9', (SELECT d FROM t_today) + 3, 80);
INSERT INTO public.ai_coach_interactions (user_id, created_at) VALUES
  ('00000000-0000-0000-0000-0000000000da', public.test_now() + interval '30 days');
INSERT INTO public.sleep_logs (user_id, date, duration_hrs) VALUES
  ('00000000-0000-0000-0000-0000000000d3', (SELECT d FROM t_today) - 7, 4),
  ('00000000-0000-0000-0000-0000000000d4', (SELECT d FROM t_today) - 8, 2);

DO $k$
DECLARE v record; r record;
BEGIN
  -- K1: today-8 is history only (w_avg 0.25, w_now 0 -> 0.4): 0.3 + 0.2 + 0.4 = 0.9 (a UTC day at 02:00 IST puts it in
  --     the 7-day window: 0.5).
  -- K2: 1 day since the weigh-in: 0.3 + 0.2/14 = 0.3142857 (UTC at 02:00 IST: 0 days, 0.3).
  -- K3: sleep 4 h on today-7 is in the window: 0.3 + 0.2 + 0.1 * 2/6 = 0.5333333.
  -- K4: sleep 2 h on today-8 is outside the window: 0.5 (counted: 0.5666667).
  -- K5: a weigh-in after today is left out, so there is none: 0.3 + 0.2 = 0.5 (counted raw: 0.2571429).
  -- K8: the same for tomorrow (hermes HA F4: the common skew): 0.5.
  -- K9: the real weigh-in 2 days ago counts, the future one is left out: 0.3 + 0.2 * 2/14 = 0.3285714 (a future row
  --     counted as today: 0.3).
  -- K6: today-7 is in the 7-day window (w_now 1, no history -> term 0): 0.5 (a window of 6 days: history, 0.9).
  -- K7: a weigh-in today: 0.3.
  -- K10: silence -30/7 days: 0.3 * -4.29 + 0.2 = -1.09, floored at 0 (hermes HD F5).
  FOR v IN SELECT * FROM (VALUES
      ('00000000-0000-0000-0000-0000000000d1'::uuid, 0.9),
      ('00000000-0000-0000-0000-0000000000d2'::uuid, 0.3142857),
      ('00000000-0000-0000-0000-0000000000d3'::uuid, 0.5333333),
      ('00000000-0000-0000-0000-0000000000d4'::uuid, 0.5),
      ('00000000-0000-0000-0000-0000000000d5'::uuid, 0.5),
      ('00000000-0000-0000-0000-0000000000d6'::uuid, 0.5),
      ('00000000-0000-0000-0000-0000000000d7'::uuid, 0.3),
      ('00000000-0000-0000-0000-0000000000d8'::uuid, 0.5),
      ('00000000-0000-0000-0000-0000000000d9'::uuid, 0.3285714),
      ('00000000-0000-0000-0000-0000000000da'::uuid, 0.0)) t(id, want) LOOP
    SELECT * INTO r FROM public.compute_coach_signals_for_user(v.id);
    IF NOT FOUND OR r.dropout_risk_score IS NULL OR abs(r.dropout_risk_score - v.want) > 0.0001 THEN
      RAISE EXCEPTION 'FAIL K: % at % dropout % (want %)', v.id, current_setting('test.now'), r.dropout_risk_score, v.want;
    END IF;
  END LOOP;
END
$k$;

ROLLBACK;
SELECT 'ALL CLOCK CASES PASSED';
