-- Two made-up users with rows in every table a reload reads (scripts/ci/restore_bundle_check.py). Throwaway database
-- only, as supabase_admin: triggers and foreign keys are off while it runs. User A is the one compared; B's rows must
-- never appear in A's answer. C has more than one answer may hold, D has no rows, E has two busy years.
SET session_replication_role = replica;
SET client_min_messages = warning;

DO $seed$
DECLARE
  a constant uuid := 'aaaaaaaa-0000-4000-8000-00000000000a';
  b constant uuid := 'bbbbbbbb-0000-4000-8000-00000000000b';
  c constant uuid := 'cccccccc-0000-4000-8000-00000000000c';
  e constant uuid := 'eeeeeeee-0000-4000-8000-00000000000e';
  t0 constant timestamptz := '2026-03-04T05:06:07.891011Z';
  u uuid; tag text; tpl uuid; meal uuid; col record; v text;
BEGIN
  -- 1. One row per table and user, with what the rules of the tables ask for.
  FOREACH u IN ARRAY ARRAY[a, b] LOOP
    tag := CASE WHEN u = a THEN 'mine' ELSE 'NOT-MINE' END;
    tpl := gen_random_uuid(); meal := gen_random_uuid();
    UPDATE public.users SET full_name = tag || ' "quoted" \ नमस्ते 😀' WHERE id = u;
    INSERT INTO public.user_profile (id, user_id, city, diet_strategy, measurement_unit, units_system, pace_preference, coach_extraction_locked_fields)
      VALUES (gen_random_uuid(), u, tag, 'keto', 'cm', 'metric', 'slow', '{primary_goal}');
    INSERT INTO public.user_progress (id, user_id, plan_json, streak_freezes_available, streak_freezes_used_dates,
        streak_progress_version, deployments_complete, current_streak_days, longest_gap_days,
        streak_freezes_first_pro_grant_done, sync_epoch, streak_freezes_server_owned, detected_experience_level)
      VALUES (gen_random_uuid(), u, '{"must": "never be sent"}', 2, '{2026-01-02,2026-01-09}', 9007199254740991, 1, 4, 3, true, 5, true, tag);
    INSERT INTO public.user_preferences (id, user_id, coaching_notes) VALUES (gen_random_uuid(), u, tag);
    INSERT INTO public.workout_templates (id, user_id, name) VALUES (tpl, u, tag || ' push');
    INSERT INTO public.template_exercises (id, template_id, order_index, exercise_name)
      SELECT gen_random_uuid(), tpl, n, tag || n FROM generate_series(1, 3) n;
    INSERT INTO public.user_custom_exercises (id, user_id, name, logging_type) VALUES (gen_random_uuid(), u, tag, 'reps');
    INSERT INTO public.user_custom_foods (id, user_id, name, weight_unit, calories_per_100g) VALUES (gen_random_uuid(), u, tag, 'ml', 0.1234567890123);
    INSERT INTO public.workout_logs (id, user_id, workout_name, date, created_at) VALUES (gen_random_uuid(), u, tag, '2026-03-04', t0);
    INSERT INTO public.workout_log_exercises (id, workout_log_id, user_id, exercise_id, exercise_name, set_number, completed_at)
      VALUES (gen_random_uuid(), 'log-1', u, 'ex-1', tag, 1, t0);
    INSERT INTO public.workout_log_sets (id, user_id, workout_log_id, exercise_id, set_number)
      VALUES (gen_random_uuid(), u, gen_random_uuid(), tag, 1);
    INSERT INTO public.workout_schedule_completions (id, user_id, scheduled_date, completed_at, workout_name)
      VALUES (gen_random_uuid(), u, '2026-03-04', t0, tag);
    INSERT INTO public.weight_logs (id, user_id, date, weight_kg, notes) VALUES (gen_random_uuid(), u, '2026-03-04', 71.50, tag);
    INSERT INTO public.daily_steps (id, user_id, date, steps, source) VALUES (gen_random_uuid(), u, '2026-03-04', 8000, tag);
    INSERT INTO public.nutrition_logs (id, user_id, date, meal_type, rev, updated_at, legacy_rev)
      VALUES (meal, u, '2026-03-04', 'lunch', 7, t0, 2);
    INSERT INTO public.nutrition_log_items (id, log_id, item_index, food_name)
      SELECT gen_random_uuid(), meal, n, tag || n FROM generate_series(0, 2) n;
    INSERT INTO public.body_measurements (id, user_id, date, notes) VALUES (gen_random_uuid(), u, '2026-03-04', tag);
    INSERT INTO public.water_logs (id, user_id, date, urine_status) VALUES (gen_random_uuid(), u, '2026-03-04', tag);
    INSERT INTO public.sleep_logs (id, user_id, date, notes) VALUES (gen_random_uuid(), u, '2026-03-04', tag);
    INSERT INTO public.streaks (id, user_id, week_start)
      SELECT gen_random_uuid(), u, date '2025-01-06' + 7 * n FROM generate_series(1, 55) n;
    INSERT INTO public.scheduled_workouts (id, user_id, template_id, scheduled_date, status)
      VALUES (gen_random_uuid(), u, tpl, '2026-03-04', tag);
    INSERT INTO public.user_saved_meals (id, user_id, name, items)
      SELECT gen_random_uuid(), u, tag || n, '[{"n": 1.50, "x": null}]' FROM generate_series(1, 3) n;
    INSERT INTO public.ai_coach_interactions (id, user_id, user_message, client_key, client_request_id, created_at)
      VALUES (gen_random_uuid(), u, tag, 'coach_1767225600000', 'req_0123456789abcdef0123', now());
    INSERT INTO public.coach_memory (user_id, communication_style, depth_preference, humor_tolerance, motivation_style,
        weak_day, private_mode, updated_at, locked_field_conflicts, coach_notes, excuse_patterns)
      VALUES (u, 'english', 'action_taker', 'low', 'gentle', 'mon', false, t0, '{}', tag, '["server only"]');
    INSERT INTO public.notifications_inbox (id, user_id, notif_type, title, body, created_at)
      SELECT gen_random_uuid(), u, 'x', tag, 'b' || n, t0 + n * interval '1 minute' FROM generate_series(1, 205) n;
    INSERT INTO public.saved_diet_plans (user_id, plan_json, saved_at) VALUES (u, jsonb_build_object('who', tag, 'kcal', 2100.0), t0);
    INSERT INTO public.rank_promotions (id, user_id, rank_code, achieved_at, trigger_type)
      SELECT gen_random_uuid(), u, tag || n, t0 + n * interval '1 day', 'calendar' FROM generate_series(1, 22) n;
    INSERT INTO public.referral_codes (id, user_id, code, created_at, expires_at)
      VALUES (gen_random_uuid(), u, 'CODE-' || tag, t0, now() + interval '30 days');
    INSERT INTO public.referral_redemptions (id, referrer_id, referee_id, code, days_granted_each, created_at)
      SELECT gen_random_uuid(), u, gen_random_uuid(), 'CODE-' || tag, 7, t0 + n * interval '1 hour' FROM generate_series(1, 52) n;
    INSERT INTO public.user_schedule_weeks (user_id, week_start, days, updated_at)
      SELECT u, date '2026-03-02' + 7 * n, jsonb_build_object('who', tag, 'n', n), t0 FROM generate_series(0, 3) n;
    INSERT INTO public.user_workout_plan (user_id, plan, plan_start_date, plan_end_date, weeks, updated_at)
      VALUES (u, jsonb_build_object('who', tag), '2026-03-02', '2026-03-29', '{"1": [1, 2]}', t0);
  END LOOP;

  -- 2. No column stays empty, so a column that one side leaves out or writes differently cannot hide behind a null.
  FOR col IN
    SELECT c.table_name t, c.column_name n, c.data_type d FROM information_schema.columns c
    WHERE c.table_schema = 'public' AND c.is_generated = 'NEVER' AND NOT (c.table_name = 'workout_templates' AND c.column_name = 'deleted_at')
      AND NOT (c.table_name = 'referral_redemptions') AND c.table_name IN (
        'user_profile','user_progress','user_preferences','workout_templates','template_exercises','user_custom_exercises',
        'user_custom_foods','workout_logs','workout_log_exercises','workout_log_sets','workout_schedule_completions','weight_logs',
        'daily_steps','nutrition_logs','nutrition_log_items','body_measurements','water_logs','sleep_logs','streaks','scheduled_workouts',
        'user_saved_meals','ai_coach_interactions','coach_memory','notifications_inbox','rank_promotions')
  LOOP
    v := CASE
      WHEN col.d = 'uuid' THEN 'gen_random_uuid()'
      WHEN col.d = 'boolean' THEN 'true'
      WHEN col.d IN ('integer', 'bigint') THEN '3'
      WHEN col.d = 'real' THEN '0.25'
      WHEN col.d = 'numeric' THEN '12.50'
      WHEN col.d = 'date' THEN quote_literal('2026-03-04')
      WHEN col.d = 'time without time zone' THEN quote_literal('06:30')
      WHEN col.d = 'timestamp with time zone' THEN quote_literal('2026-03-04T05:06:07.123Z')
      WHEN col.d = 'jsonb' THEN quote_literal('{"b": [1, 2.50, null], "a": {"z": "é"}}')
      WHEN col.d = 'ARRAY' THEN quote_literal('{one,"two, three"}')
      WHEN col.d = 'text' THEN quote_literal('filled')
    END;
    IF v IS NULL THEN RAISE EXCEPTION 'no test value for % % %', col.t, col.n, col.d; END IF;
    -- Only the rows made here: other tests leave rows of their own.
    EXECUTE format('UPDATE public.%I SET %I = %s WHERE %I IS NULL AND ', col.t, col.n, v, col.n) || CASE col.t
      WHEN 'template_exercises' THEN 'template_id IN (SELECT id FROM public.workout_templates WHERE user_id = ANY ($1))'
      WHEN 'nutrition_log_items' THEN 'log_id IN (SELECT id FROM public.nutrition_logs WHERE user_id = ANY ($1))'
      ELSE 'user_id = ANY ($1)' END USING ARRAY[a, b];
  END LOOP;

  -- 3. The awkward rows, for A only.
  -- More than two pages of 1,000 with only three different times.
  INSERT INTO public.workout_log_sets (id, user_id, workout_log_id, exercise_id, set_number, completed_at, created_at)
    SELECT gen_random_uuid(), a, ('00000000-0000-4000-8000-' || lpad(l::text, 12, '0'))::uuid, 'many', s,
           t0 + (l % 3) * interval '1 day', t0 FROM generate_series(1, 50) l, generate_series(1, 50) s;
  -- More coach messages than are kept.
  INSERT INTO public.ai_coach_interactions (id, user_id, user_message, created_at)
    SELECT gen_random_uuid(), a, 'm' || n, t0 + n * interval '1 minute' FROM generate_series(1, 1005) n;
  -- Older than 2020, or without a time: not part of a reload.
  INSERT INTO public.workout_logs (id, user_id, workout_name, date, created_at)
    VALUES (gen_random_uuid(), a, 'TOO-OLD', '2019-12-30', '2019-12-31T23:59:59Z'), (gen_random_uuid(), a, 'TOO-OLD no time', '2019-12-31', NULL);
  INSERT INTO public.daily_steps (id, user_id, date, steps, source)
    VALUES (gen_random_uuid(), a, '2019-12-31', 1, 'TOO-OLD'), (gen_random_uuid(), a, '2020-01-01', 2, 'just new enough');
  -- A deleted template that still has a day, one without exercises, and a day that points at B's template.
  tpl := gen_random_uuid();
  INSERT INTO public.workout_templates (id, user_id, name, deleted_at, created_at) VALUES (tpl, a, 'deleted', t0, t0), (gen_random_uuid(), a, 'bare', NULL, t0);
  INSERT INTO public.template_exercises (id, template_id, order_index, exercise_name) VALUES (gen_random_uuid(), tpl, 1, 'old');
  INSERT INTO public.scheduled_workouts (id, user_id, template_id, scheduled_date) VALUES
    (gen_random_uuid(), a, tpl, '2026-03-05'),
    (gen_random_uuid(), a, (SELECT id FROM public.workout_templates WHERE user_id = b), '2026-03-06'),
    (gen_random_uuid(), a, NULL, '2026-03-07');
  -- A meal without items; A was invited by B; B's code has run out.
  INSERT INTO public.nutrition_logs (id, user_id, date, meal_type, rev, updated_at, legacy_rev, created_at)
    VALUES (gen_random_uuid(), a, '2026-03-05', 'dinner', 1, t0, 0, t0);
  INSERT INTO public.referral_redemptions (id, referrer_id, referee_id, code, days_granted_each, created_at)
    VALUES (gen_random_uuid(), b, a, 'INVITED', 7, now());
  UPDATE public.referral_codes SET expires_at = now() - interval '1 day' WHERE user_id = b;

  -- 4. C has one 9 MB row, a single list of 270,000 items (jsonb_agg needed 33 s for it).
  INSERT INTO public.user_saved_meals (id, user_id, name, items, created_at)
    SELECT gen_random_uuid(), c, 'huge', jsonb_agg(md5(n::text)), t0 FROM generate_series(1, 270000) n;

  -- 5. E: 730 days of four meals with three foods each, and four workouts of 20 sets a week.
  INSERT INTO public.nutrition_logs (id, user_id, date, meal_type, rev, updated_at, legacy_rev, created_at, total_calories, total_protein, total_carbs, total_fat, total_fiber)
    SELECT md5('m' || d || '-' || m)::uuid, e, date '2024-03-01' + d, 'meal ' || m, 1, t0, 0, t0 - (730 - d) * interval '1 day', 512.5, 31.25, 60, 14.5, 7.75
    FROM generate_series(0, 729) d, generate_series(1, 4) m;
  INSERT INTO public.nutrition_log_items (id, log_id, item_index, food_name, quantity_g, calories, protein, carbs, fat, fiber, created_at, entry_key)
    SELECT gen_random_uuid(), md5('m' || d || '-' || m)::uuid, i, 'Moong dal chilla with paneer ' || i, 120.5, 170.8, 10.4, 20, 4.8, 2.6, t0, md5(d || '-' || m || '-' || i)
    FROM generate_series(0, 729) d, generate_series(1, 4) m, generate_series(0, 2) i;
  INSERT INTO public.workout_log_sets (id, user_id, workout_log_id, exercise_id, set_number, weight_kg, reps, completed_at, created_at)
    SELECT gen_random_uuid(), e, md5('w' || w)::uuid, 'exercise-' || (s % 5), s, 42.5, 10, t0 - w * interval '40 hours', t0
    FROM generate_series(1, 416) w, generate_series(1, 20) s;
END;
$seed$;
