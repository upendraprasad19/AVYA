-- test/sql/coach_signals_no_plateau_local_cases.sql
-- Cases for test/sql/coach_signals_no_plateau_local.sh (OI-538 Landing 4d-i, diagnose 65d0a1). LOCAL ONLY.
-- The replica holds the NEW public.compute_coach_signals_for_user (the file under test) and the OLD live body installed
-- as public.compute_coach_signals_old (test/sql/fixtures/compute_coach_signals_for_user_before_4d.sql, renamed).
-- Both are called inside one transaction, so now() is the same for both.
-- Seed dates sit away from the 7 / 35 / 7-day window edges, so the old UTC windows and the new IST windows agree on them
-- whatever the hour; the edge cases (E1-E5) are asserted on the new function only. These cases do NOT prove the IST day:
-- outside 00:00-05:30 IST the UTC date equals it. coach_signals_no_plateau_clock_cases.sql does, on a clocked copy at
-- 02:00 and 12:00 IST (B-pass seat A F2).
\set ON_ERROR_STOP on
BEGIN;

CREATE TEMP TABLE t_today AS SELECT (now() AT TIME ZONE 'Asia/Kolkata')::date AS d;

-- Users M1..M8: the comparison matrix.
INSERT INTO public.users (id, created_at) VALUES
  ('00000000-0000-0000-0000-0000000000a1', now() - interval '100 days'),  -- M1 no weigh-in, no data at all
  ('00000000-0000-0000-0000-0000000000a2', now() - interval '100 days'),  -- M2 weigh-in today IST
  ('00000000-0000-0000-0000-0000000000a3', now() - interval '100 days'),  -- M3 weigh-in 20 days ago, workouts drop
  ('00000000-0000-0000-0000-0000000000a4', now() - interval '100 days'),  -- M4 paid user, short sleep
  ('00000000-0000-0000-0000-0000000000a5', now() - interval '22 days'),   -- M5 every upgrade gate exactly at its edge
  ('00000000-0000-0000-0000-0000000000a6', now() - interval '10 days'),   -- M6 every upgrade gate met
  ('00000000-0000-0000-0000-0000000000a7', now() - interval '100 days'),  -- M7 weigh-in 5 days ago, messages recent
  ('00000000-0000-0000-0000-0000000000a8', now() - interval '100 days'),  -- M8 steady workouts, sleep 7.5
  -- B-pass seat A F3: rows for the predicates the first eight left unexercised.
  ('00000000-0000-0000-0000-0000000000a9', now() - interval '100 days'),  -- M9 0 < w_now < w_avg (the / 4.0 divisor)
  ('00000000-0000-0000-0000-0000000000aa', now() - interval '100 days'),  -- M10 streak 3, an active sub ended 2 h ago
  ('00000000-0000-0000-0000-0000000000ab', now() - interval '100 days'),  -- M11 streak 3, an inactive sub ending later
  ('00000000-0000-0000-0000-0000000000ac', now() - interval '100 days'),  -- M12 silent 10 days (the silence cap)
  ('00000000-0000-0000-0000-0000000000ad', now() - interval '100 days'),  -- M13 70 messages in 7 days + 1 just older
  ('00000000-0000-0000-0000-0000000000ae', now() - interval '22 days 12 hours'),  -- M14 7.5 trial days left
  ('00000000-0000-0000-0000-0000000000af', now() - interval '25 days'),   -- M15 5 trial days left
  ('00000000-0000-0000-0000-0000000000a0', now() - interval '100 days');  -- M16 71 messages in 7 days (10.14 a day)
-- E1..E4: IST window edges (new function only).
INSERT INTO public.users (id, created_at) VALUES
  ('00000000-0000-0000-0000-0000000000e1', now() - interval '100 days'),  -- one workout on today-7 (in the 7-day window)
  ('00000000-0000-0000-0000-0000000000e2', now() - interval '100 days'),  -- one workout on today-8 (in the history)
  ('00000000-0000-0000-0000-0000000000e3', now() - interval '100 days'),  -- one workout on today-35 (in the history)
  ('00000000-0000-0000-0000-0000000000e4', now() - interval '100 days'),  -- one workout on today-36 (nowhere)
  ('00000000-0000-0000-0000-0000000000e5', now() - interval '100 days');  -- today-7 plus four history days

INSERT INTO public.workout_logs (user_id, date)
SELECT '00000000-0000-0000-0000-0000000000a3'::uuid, (SELECT d FROM t_today) - o FROM unnest(ARRAY[10, 12, 20, 22, 30]) o
UNION ALL
SELECT '00000000-0000-0000-0000-0000000000a8'::uuid, (SELECT d FROM t_today) - o FROM unnest(ARRAY[2, 4, 10, 13, 17, 20, 24, 27, 31]) o
UNION ALL
SELECT '00000000-0000-0000-0000-0000000000a4'::uuid, (SELECT d FROM t_today) - o FROM unnest(ARRAY[3, 15]) o
UNION ALL SELECT '00000000-0000-0000-0000-0000000000e1'::uuid, (SELECT d FROM t_today) - 7
UNION ALL SELECT '00000000-0000-0000-0000-0000000000e2'::uuid, (SELECT d FROM t_today) - 8
UNION ALL SELECT '00000000-0000-0000-0000-0000000000e3'::uuid, (SELECT d FROM t_today) - 35
UNION ALL SELECT '00000000-0000-0000-0000-0000000000e4'::uuid, (SELECT d FROM t_today) - 36
UNION ALL
SELECT '00000000-0000-0000-0000-0000000000e5'::uuid, (SELECT d FROM t_today) - o FROM unnest(ARRAY[7, 10, 11, 12, 13]) o
UNION ALL
-- M9: six history workouts (w_avg 1.5) and one recent (w_now 1): the workout term is 0.4 * 0.5 / 1.5.
SELECT '00000000-0000-0000-0000-0000000000a9'::uuid, (SELECT d FROM t_today) - o FROM unnest(ARRAY[3, 10, 12, 15, 20, 25, 30]) o;

INSERT INTO public.subscriptions (user_id, status, end_date) VALUES
  ('00000000-0000-0000-0000-0000000000aa', 'active', now() - interval '2 hours'),
  ('00000000-0000-0000-0000-0000000000ab', 'inactive', now() + interval '20 days');

INSERT INTO public.weight_logs (user_id, date, weight_kg) VALUES
  ('00000000-0000-0000-0000-0000000000a2', (SELECT d FROM t_today), 80),
  ('00000000-0000-0000-0000-0000000000a3', (SELECT d FROM t_today) - 20, 81),
  ('00000000-0000-0000-0000-0000000000a7', (SELECT d FROM t_today) - 5, 70),
  ('00000000-0000-0000-0000-0000000000a7', (SELECT d FROM t_today) - 9, 70.1),
  ('00000000-0000-0000-0000-0000000000a8', (SELECT d FROM t_today) - 3, 90);

INSERT INTO public.sleep_logs (user_id, date, duration_hrs) VALUES
  ('00000000-0000-0000-0000-0000000000a4', (SELECT d FROM t_today) - 2, 4),
  ('00000000-0000-0000-0000-0000000000a4', (SELECT d FROM t_today) - 3, 5),
  ('00000000-0000-0000-0000-0000000000a8', (SELECT d FROM t_today) - 2, 7.5);

INSERT INTO public.subscriptions (user_id, status, end_date) VALUES
  ('00000000-0000-0000-0000-0000000000a4', 'active', now() + interval '20 days');

-- M5: 70 messages in the last 7 days = exactly 10 a day (the gate is > 10); streak 2 (the gate is > 2);
-- created exactly 22 days ago = exactly 8 trial days left (the gate is < 8).
INSERT INTO public.ai_coach_interactions (user_id, created_at)
SELECT '00000000-0000-0000-0000-0000000000a5'::uuid, now() - make_interval(hours => g) FROM generate_series(1, 70) g;
-- M6: 77 messages (11 a day), streak 3, 20 trial days... created 10 days ago -> 20 left, so the trial gate is not met:
-- 2 gates. M7: 3 recent messages.
INSERT INTO public.ai_coach_interactions (user_id, created_at)
SELECT '00000000-0000-0000-0000-0000000000a6'::uuid, now() - make_interval(hours => g) FROM generate_series(1, 77) g
UNION ALL
SELECT '00000000-0000-0000-0000-0000000000a7'::uuid, now() - make_interval(hours => g * 5) FROM generate_series(1, 3) g
UNION ALL
-- M12: the last message 10 days ago (silence 10/7, capped at 1).
SELECT '00000000-0000-0000-0000-0000000000ac'::uuid, now() - interval '10 days'
UNION ALL
-- M13: 70 messages inside 7 days (10 a day, gate not met) and one 7 days 1 minute old (an 8-day window would meet it).
SELECT '00000000-0000-0000-0000-0000000000ad'::uuid, now() - make_interval(hours => g) FROM generate_series(1, 70) g
UNION ALL
SELECT '00000000-0000-0000-0000-0000000000ad'::uuid, now() - interval '7 days 1 minute'
UNION ALL
-- M16 (hermes HA F2): 71 messages in 7 days is over 10 a day (/ 7.0) and under it for any divisor from 7.1 up.
SELECT '00000000-0000-0000-0000-0000000000a0'::uuid, now() - make_interval(hours => g) FROM generate_series(1, 71) g;
-- M10 / M11: streak 3 is a second gate (0.66 with the trial gate) for a user who is not paid; a paid-predicate slip reads
-- them paid (0).
INSERT INTO public.user_progress (user_id, current_streak_weeks) VALUES
  ('00000000-0000-0000-0000-0000000000a5', 2),
  ('00000000-0000-0000-0000-0000000000a6', 3),
  ('00000000-0000-0000-0000-0000000000aa', 3),
  ('00000000-0000-0000-0000-0000000000ab', 3);

-- Plateau inputs that made the OLD score 1.0 for M7 (flat weight + calories over target): the new value must be NULL.
INSERT INTO public.user_profile (user_id, daily_calories) VALUES ('00000000-0000-0000-0000-0000000000a7', 1800);
INSERT INTO public.nutrition_logs (user_id, date, total_calories)
SELECT '00000000-0000-0000-0000-0000000000a7'::uuid, (SELECT d FROM t_today) - o, 2600 FROM generate_series(1, 5) o;

CREATE TEMP TABLE t_cmp AS
SELECT u.id,
       n.dropout_risk_score AS n_drop, n.plateau_risk_score AS n_plat, n.pro_upgrade_probability AS n_up,
       o.dropout_risk_score AS o_drop, o.plateau_risk_score AS o_plat, o.pro_upgrade_probability AS o_up,
       -- the days_no_weigh term of each version, recomputed the way each version computes it
       0.2 * least(1.0, coalesce((SELECT ((SELECT d FROM t_today) - max(w.date))::numeric FROM public.weight_logs w WHERE w.user_id = u.id), 14) / 14.0) AS n_wterm,
       0.2 * least(1.0, coalesce((SELECT extract(epoch FROM now() - max(w.date::timestamptz)) / 86400.0 FROM public.weight_logs w WHERE w.user_id = u.id), 14) / 14.0) AS o_wterm
FROM public.users u
CROSS JOIN LATERAL public.compute_coach_signals_for_user(u.id) n
CROSS JOIN LATERAL public.compute_coach_signals_old(u.id) o
WHERE u.id::text LIKE '%a_';

DO $c$
DECLARE r record; v record; n int;
BEGIN
  SELECT count(*) INTO n FROM t_cmp;
  IF n <> 16 THEN RAISE EXCEPTION 'FAIL C0: matrix has % rows, want 16', n; END IF;

  -- C1: the upgrade value is equal on every row.
  FOR r IN SELECT * FROM t_cmp WHERE n_up IS DISTINCT FROM o_up LOOP
    RAISE EXCEPTION 'FAIL C1: upgrade differs for % (new %, old %)', r.id, r.n_up, r.o_up;
  END LOOP;
  -- C2: the dropout value is equal except for the days_no_weigh term, which is asserted on its own delta.
  -- Every matrix row stays under the least(1.0, ...) cap (C2a), so the difference is exactly the term difference.
  IF EXISTS (SELECT 1 FROM t_cmp WHERE n_drop > 0.99 OR o_drop > 0.99) THEN RAISE EXCEPTION 'FAIL C2a: a matrix row reached the cap'; END IF;
  FOR r IN SELECT * FROM t_cmp WHERE abs((n_drop - o_drop) - (n_wterm - o_wterm)) > 0.0001 LOOP
    RAISE EXCEPTION 'FAIL C2: dropout differs beyond the weigh-in term for % (new %, old %, terms % / %)',
      r.id, r.n_drop, r.o_drop, r.n_wterm, r.o_wterm;
  END LOOP;
  -- C3: the plateau value is NULL on every row of the new function.
  IF EXISTS (SELECT 1 FROM t_cmp WHERE n_plat IS NOT NULL) THEN RAISE EXCEPTION 'FAIL C3: a plateau value is not NULL'; END IF;
  -- C3b: the matrix can see a plateau: the old function scored M7 at 1.0.
  IF (SELECT o_plat FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000a7') IS DISTINCT FROM 1.0::real THEN
    RAISE EXCEPTION 'FAIL C3b: the old function did not score M7 1.0 (the seed no longer shows a plateau)';
  END IF;
  -- C4: the edges of the upgrade gates: M5 meets none (0), M6 meets two (0.66), M4 is paid (0).
  IF (SELECT n_up FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000a5') <> 0 THEN RAISE EXCEPTION 'FAIL C4: M5 upgrade'; END IF;
  IF (SELECT n_up FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000a6') <> 0.66::real THEN RAISE EXCEPTION 'FAIL C4: M6 upgrade'; END IF;
  IF (SELECT n_up FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000a4') <> 0 THEN RAISE EXCEPTION 'FAIL C4: M4 upgrade'; END IF;
  -- C4b (seat A F3): the rows that make the predicates visible, asserted on the new function (C1 holds them equal to
  -- the old one as well). A user older than 22 days has 0 trial days left, which meets the trial gate: M10 / M11
  -- (trial + streak, not paid) 0.66; M13 (trial only; an 8-day window adds the message gate) 0.33; M14 / M15 (trial
  -- days 7.5 and 5, nothing else) 0.33. M9's workout term and M12's capped silence are asserted through the dropout.
  FOR v IN SELECT * FROM (VALUES ('00000000-0000-0000-0000-0000000000aa'::uuid, 0.66::real), ('00000000-0000-0000-0000-0000000000ab'::uuid, 0.66::real),
                                 ('00000000-0000-0000-0000-0000000000ad'::uuid, 0.33::real), ('00000000-0000-0000-0000-0000000000a0'::uuid, 0.66::real),
                                 ('00000000-0000-0000-0000-0000000000ae'::uuid, 0.33::real), ('00000000-0000-0000-0000-0000000000af'::uuid, 0.33::real)) t(id, want) LOOP
    IF (SELECT n_up FROM t_cmp WHERE id = v.id) IS DISTINCT FROM v.want THEN
      RAISE EXCEPTION 'FAIL C4b: % upgrade % (want %)', v.id, (SELECT n_up FROM t_cmp WHERE id = v.id), v.want;
    END IF;
  END LOOP;
  -- M9: 0.4 * (1.5 - 1) / 1.5 + 0.3 (silent) + 0.2 (no weigh) = 0.6333333.
  IF abs((SELECT n_drop FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000a9') - 0.6333333) > 0.0001 THEN
    RAISE EXCEPTION 'FAIL C4b: M9 dropout % (want 0.6333333)', (SELECT n_drop FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000a9');
  END IF;
  -- M12: 0.3 * min(1, 10/7) + 0.2 = 0.5.
  IF abs((SELECT n_drop FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000ac') - 0.5) > 0.0001 THEN
    RAISE EXCEPTION 'FAIL C4b: M12 dropout % (want 0.5)', (SELECT n_drop FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000ac');
  END IF;
  -- C5: a weigh-in today IST is 0 days: M2's weigh-in term is 0, so its dropout is 0.3*1 (silent) + 0 + 0.1*... = 0.3.
  IF abs((SELECT n_drop FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000a2') - 0.3) > 0.0001 THEN
    RAISE EXCEPTION 'FAIL C5: M2 dropout % (want 0.3)', (SELECT n_drop FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000a2');
  END IF;
  -- C6: no weigh-in at all -> the 14-day ceiling: M1 = 0.3 (silent) + 0.2 (no weigh) = 0.5.
  IF abs((SELECT n_drop FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000a1') - 0.5) > 0.0001 THEN
    RAISE EXCEPTION 'FAIL C6: M1 dropout % (want 0.5)', (SELECT n_drop FROM t_cmp WHERE id = '00000000-0000-0000-0000-0000000000a1');
  END IF;

  -- E1..E4: the IST window edges. e1: today-7 is in the 7-day window (w_now 1, history 0 -> nullif -> term 0):
  -- dropout 0.5. e2: today-8 is history (w_avg 0.25, w_now 0 -> term 0.4): 0.9. e3: today-35 is history: 0.9.
  -- e4: today-36 is in neither: 0.5. e5: today-7 is in the 7-day window only (w_now 1, w_avg 4/4 = 1 -> term 0): 0.5;
  -- counting today-7 in the history too would give w_avg 1.25 and a 0.064 term.
  FOR v IN SELECT * FROM (VALUES ('00000000-0000-0000-0000-0000000000e1'::uuid, 0.5), ('00000000-0000-0000-0000-0000000000e2'::uuid, 0.9),
                                 ('00000000-0000-0000-0000-0000000000e3'::uuid, 0.9), ('00000000-0000-0000-0000-0000000000e4'::uuid, 0.5),
                                 ('00000000-0000-0000-0000-0000000000e5'::uuid, 0.5)) t(id, want) LOOP
    SELECT * INTO r FROM public.compute_coach_signals_for_user(v.id);
    IF abs(r.dropout_risk_score - v.want) > 0.0001 THEN
      RAISE EXCEPTION 'FAIL E: % dropout % (want %)', v.id, r.dropout_risk_score, v.want;
    END IF;
  END LOOP;

  -- C7: a user with no users row: (0, NULL, 0).
  -- IS DISTINCT FROM and FOUND: a NULL score or no row at all fails (seat A F1).
  IF (SELECT count(*) FROM public.compute_coach_signals_for_user('00000000-0000-0000-0000-0000000000ff')) <> 1 THEN
    RAISE EXCEPTION 'FAIL C7: the missing-user return is not exactly one row';
  END IF;
  SELECT * INTO r FROM public.compute_coach_signals_for_user('00000000-0000-0000-0000-0000000000ff');
  IF NOT FOUND OR r.dropout_risk_score IS DISTINCT FROM 0 OR r.plateau_risk_score IS NOT NULL
     OR r.pro_upgrade_probability IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'FAIL C7: missing-user return (%, %, %)', r.dropout_risk_score, r.plateau_risk_score, r.pro_upgrade_probability;
  END IF;

  -- C8: the stored scores were cleared by the migration (the replica seeded two before the apply).
  IF EXISTS (SELECT 1 FROM public.coach_memory WHERE plateau_risk_score IS NOT NULL) THEN RAISE EXCEPTION 'FAIL C8: a stored score is left'; END IF;
  IF (SELECT count(*) FROM public.coach_memory) <> 3 THEN RAISE EXCEPTION 'FAIL C8: coach_memory rows lost'; END IF;
  -- C9: the untouched row (no score) kept its updated_at; the cleared rows were bumped by the trigger.
  IF (SELECT updated_at FROM public.coach_memory WHERE user_id = '00000000-0000-0000-0000-0000000000c3') <> '2026-01-01 00:00:00+00' THEN
    RAISE EXCEPTION 'FAIL C9: a row without a score was rewritten';
  END IF;
  -- C9b (hermes HA F1): every other column of every row is as seeded; only plateau_risk_score and updated_at moved.
  IF EXISTS (SELECT 1 FROM public.coach_memory m JOIN (VALUES
      ('00000000-0000-0000-0000-0000000000c1'::uuid, 0.42::real, 0.33::real, 'n1'),
      ('00000000-0000-0000-0000-0000000000c2'::uuid, 0.10::real, 0.66::real, 'n2'),
      ('00000000-0000-0000-0000-0000000000c3'::uuid, 0.20::real, 1.0::real, 'n3')) t(id, d, u, n) ON t.id = m.user_id
    WHERE m.dropout_risk_score IS DISTINCT FROM t.d OR m.pro_upgrade_probability IS DISTINCT FROM t.u
       OR m.coach_notes IS DISTINCT FROM t.n OR m.signals_computed_at IS DISTINCT FROM '2026-01-02 00:00:00+00') THEN
    RAISE EXCEPTION 'FAIL C9b: the reset changed a column other than plateau_risk_score';
  END IF;

  -- C10: the ACL: anon and authenticated cannot execute; service_role can.
  IF has_function_privilege('anon', 'public.compute_coach_signals_for_user(uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.compute_coach_signals_for_user(uuid)', 'EXECUTE')
     OR NOT has_function_privilege('service_role', 'public.compute_coach_signals_for_user(uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'FAIL C10: the ACL';
  END IF;
END
$c$;

ROLLBACK;
SELECT 'ALL CASES PASSED';
