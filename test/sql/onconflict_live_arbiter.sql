-- test/sql/onconflict_live_arbiter.sql
--
-- 2026-05-15 — Live-Postgres verification of every `onConflict:` target
-- used by the client-side sync layer (lib/core/services/sync/*).
--
-- Why this file exists
-- --------------------
-- Source-grep contract tests (test/contracts/sync_onconflict_natural_key_test.dart
-- etc.) can prove that the writer SOURCE STRING says
-- `onConflict: 'user_id,date,exercise_name'`, but they CANNOT prove that
-- the live Postgres schema actually has a UNIQUE / EXCLUDE constraint
-- the arbiter resolver will accept. The recurring bug class —
-- "writer/reader drift" with the DB target as the silent third reader —
-- has produced two production incidents already:
--
--   * Audit 2026-05-12 P0-A/P0-B (`3f8a91`): `onConflict: 'id'` while
--     live had a partial UNIQUE on (workout_log_id, exercise_id,
--     set_number). 31 + 16 errors / 24h. Closed by switching the client
--     string. Source-grep test pinned the new value.
--   * Diagnose `76c8f4` (2026-05-15, agent A1): client switched to the
--     natural key in 3f8a91, but the indexes were PARTIAL with
--     `WHERE (... IS NOT NULL)` predicates. PostgreSQL's arbiter
--     resolver rejects partial indexes whose predicate the planner
--     cannot prove from the table schema (the relevant columns were
--     NULLABLE). 47 errors / minute on 2026-05-15 04:10 UTC. Closed by
--     migration 064 which SET NOT NULL + replaced the partial indexes
--     with plain UNIQUE indexes.
--
-- This file pins both layers — it runs the actual upsert against live
-- Postgres in a transaction that ROLLBACKs at the end. If the arbiter
-- rejects the conflict target, the statement fails with SQLSTATE 42P10
-- ("no unique or exclusion constraint matching the ON CONFLICT
-- specification") and the test reports `status='fail'`.
--
-- Expected outcomes
-- -----------------
-- PRE-migration-064 (i.e. before agent A1's fix):
--   workout_logs        (user_id, date, exercise_name)              → FAIL 42P10
--   workout_log_exercises (workout_log_id, exercise_id, set_number) → FAIL 42P10
--   nutrition_logs      (user_id, date, meal_type)                  → FAIL 42P10
--   workout_log_sets    (workout_log_id, exercise_id, set_number)   → OK
--   ALL other onConflict pairs                                      → OK
--
-- POST-migration-064:
--   ALL onConflict pairs → OK
--
-- closes-diagnose: 25e91d
--
-- Execution
-- ---------
-- The companion script `scripts/check_onconflict_live_arbiter.dart` reads
-- this file, sends it to the Supabase Management API
-- (`/v1/projects/{ref}/database/query`) using the service-role PAT from
-- the Management-API token resolved by scripts/supabase_token_path_lib.dart
-- (repo-root `.supabase/` first; the legacy `supabase/.supabase/` file is revoked on the VPS), and parses the
-- returned `_v_results` rows.
--
-- The whole block is wrapped in BEGIN ... ROLLBACK so the writes never
-- persist. Each upsert is its own savepoint+exception-catch block so a
-- failure on one row does not abort the rest.

BEGIN;

-- Temp results table — labeled rows so the Dart script can map back.
CREATE TEMP TABLE _v_results (
  label    text PRIMARY KEY,
  status   text NOT NULL,        -- 'ok' | 'fail'
  sqlstate text,                 -- Postgres SQLSTATE on failure
  msg      text                  -- error message on failure
) ON COMMIT DROP;

-- Synthetic test fixtures. UUIDs are deterministic so the rollback is
-- a complete no-op even if the transaction somehow commits.
DO $outer$
DECLARE
  v_user uuid := '00000000-0000-0000-0000-0000000a11ce'::uuid;   -- "Alice"
  v_now  timestamptz := now();
  v_date date := current_date;
  v_log_id uuid;   -- parent nutrition_logs id for the item arbiter test (f7e3a1)
  v_tmpl_id uuid;  -- parent workout_templates id for the template_exercises FK (F-A)
  v_referrer uuid := '00000000-0000-0000-0000-0000000a11cf'::uuid;  -- "Bob", referral grant referrer (a1c9f4)
  v_greatest uuid := '00000000-0000-0000-0000-0000000a11d0'::uuid;  -- monotonic-expiry trigger test user (a1c9f4)
BEGIN
  -- Insert a synthetic user row so FK-bearing inserts don't hit 23503
  -- on user_id. Best-effort — if the FK isn't there or the user already
  -- exists, just continue.
  BEGIN
    INSERT INTO auth.users (id, email, created_at)
      VALUES (v_user, 'test+arbiter@avya.local', v_now)
      ON CONFLICT (id) DO NOTHING;
  EXCEPTION WHEN OTHERS THEN
    -- auth.users may be locked-down on prod; we'll still try the
    -- public-schema upserts and accept FK failures separately.
    NULL;
  END;

  BEGIN
    INSERT INTO public.users (id, email, full_name)
      VALUES (v_user, 'test+arbiter@avya.local', 'arbiter test')
      ON CONFLICT (id) DO NOTHING;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- a1c9f4 — synthetic referrer + `greatest` users for cases 27/28 (28 is now the OI-202 mirror-dropped case). public.users.id
  -- FKs auth.users (users_id_fk_auth), so seed auth.users FIRST then public.users,
  -- both best-effort like the v_user setup above.
  BEGIN
    INSERT INTO auth.users (id, email, created_at)
      VALUES (v_referrer, 'test+arb-referrer@avya.local', v_now),
             (v_greatest, 'test+arb-greatest@avya.local', v_now)
      ON CONFLICT (id) DO NOTHING;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;
  BEGIN
    INSERT INTO public.users (id, email, full_name)
      VALUES (v_referrer, 'test+arb-referrer@avya.local', 'arbiter referrer'),
             (v_greatest, 'test+arb-greatest@avya.local', 'arbiter greatest')
      ON CONFLICT (id) DO NOTHING;
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- =====================================================================
  -- Test case helper: every block follows the same shape.
  --
  --   1. SAVEPOINT sp;
  --   2. Try the INSERT ... ON CONFLICT ... DO UPDATE.
  --   3. On success → INSERT INTO _v_results VALUES (label, 'ok', ...).
  --      On exception → ROLLBACK TO sp, log fail with SQLSTATE/SQLERRM.
  --
  -- The whole thing runs inside the outer DO block which itself sits in
  -- a BEGIN ... ROLLBACK transaction. So no rows persist.
  -- =====================================================================

  ----- 1. coach_memory (user_id) ----------------------------------------
  BEGIN
    INSERT INTO public.coach_memory (user_id, last_proactive_type)
      VALUES (v_user, 'arbiter_test')
      ON CONFLICT (user_id) DO UPDATE SET last_proactive_type = EXCLUDED.last_proactive_type;
    INSERT INTO _v_results VALUES ('coach_memory:user_id', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('coach_memory:user_id', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 2. ai_coach_interactions (id) ------------------------------------
  BEGIN
    INSERT INTO public.ai_coach_interactions (id, user_id, channel, user_message, ai_response, created_at)
      VALUES (gen_random_uuid(), v_user, 'app', 'arbiter test', 'arbiter response', v_now)
      ON CONFLICT (id) DO UPDATE SET ai_response = EXCLUDED.ai_response;
    INSERT INTO _v_results VALUES ('ai_coach_interactions:id', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('ai_coach_interactions:id', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 3. nutrition_logs (user_id, date, meal_type) ---------------------
  -- PRE-064: FAIL 42P10 (partial UNIQUE rejected by arbiter)
  -- POST-064: OK
  BEGIN
    INSERT INTO public.nutrition_logs (id, user_id, date, meal_type, total_calories)
      VALUES (gen_random_uuid(), v_user, v_date, 'snack', 100)
      ON CONFLICT (user_id, date, meal_type) DO UPDATE SET total_calories = EXCLUDED.total_calories;
    INSERT INTO _v_results VALUES ('nutrition_logs:user_id,date,meal_type', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('nutrition_logs:user_id,date,meal_type', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 4. nutrition_log_items (log_id, item_index) ----------------------
  -- POST-083 (f7e3a1): arbiter is (log_id, item_index); real columns are
  -- log_id / food_name / item_index. The pre-083 block referenced nonexistent
  -- nutrition_log_id / name cols + the dead (id) arbiter (always 42703). Needs a
  -- parent nutrition_logs row for the FK.
  BEGIN
    INSERT INTO public.nutrition_logs (id, user_id, date, meal_type, total_calories)
      VALUES (gen_random_uuid(), v_user, v_date, 'arbiter_item', 1)
      ON CONFLICT (user_id, date, meal_type) DO UPDATE SET total_calories = EXCLUDED.total_calories
      RETURNING id INTO v_log_id;
    INSERT INTO public.nutrition_log_items (log_id, item_index, food_name, quantity_g, calories)
      VALUES (v_log_id, 0, 'arbiter test', 100, 50)
      ON CONFLICT (log_id, item_index) DO UPDATE SET food_name = EXCLUDED.food_name;
    INSERT INTO _v_results VALUES ('nutrition_log_items:log_id,item_index', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('nutrition_log_items:log_id,item_index', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 5. water_logs (user_id, date) ------------------------------------
  BEGIN
    INSERT INTO public.water_logs (user_id, date, total_ml)
      VALUES (v_user, v_date, 250)
      ON CONFLICT (user_id, date) DO UPDATE SET total_ml = EXCLUDED.total_ml;
    INSERT INTO _v_results VALUES ('water_logs:user_id,date', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('water_logs:user_id,date', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 6. user_saved_meals (user_id, name) ------------------------------
  -- POST-083 (f7e3a1): client omits id + arbiters on (user_id, name).
  BEGIN
    INSERT INTO public.user_saved_meals (user_id, name, items)
      VALUES (v_user, 'arbiter test', '[]'::jsonb)
      ON CONFLICT (user_id, name) DO UPDATE SET items = EXCLUDED.items;
    INSERT INTO _v_results VALUES ('user_saved_meals:user_id,name', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('user_saved_meals:user_id,name', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 7. community_reviews (id) ----------------------------------------
  BEGIN
    INSERT INTO public.community_reviews (id, reviewer_id, item_type, item_id, vote)
      VALUES (gen_random_uuid(), v_user, 'exercise', gen_random_uuid(), 'approve')
      ON CONFLICT (id) DO UPDATE SET vote = EXCLUDED.vote;
    INSERT INTO _v_results VALUES ('community_reviews:id', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('community_reviews:id', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 8. user_custom_exercises (id) ------------------------------------
  BEGIN
    INSERT INTO public.user_custom_exercises (id, user_id, name, logging_type)
      VALUES (gen_random_uuid(), v_user, 'arbiter test exercise', 'weight_reps')
      ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
    INSERT INTO _v_results VALUES ('user_custom_exercises:id', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('user_custom_exercises:id', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 9. user_custom_foods (id) ----------------------------------------
  BEGIN
    INSERT INTO public.user_custom_foods (id, user_id, name)
      VALUES (gen_random_uuid(), v_user, 'arbiter test food')
      ON CONFLICT (id) DO UPDATE SET name = EXCLUDED.name;
    INSERT INTO _v_results VALUES ('user_custom_foods:id', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('user_custom_foods:id', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 10. user_profile (user_id) ---------------------------------------
  BEGIN
    INSERT INTO public.user_profile (user_id, city)
      VALUES (v_user, 'Arbiter City')
      ON CONFLICT (user_id) DO UPDATE SET city = EXCLUDED.city;
    INSERT INTO _v_results VALUES ('user_profile:user_id', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('user_profile:user_id', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 11. user_progress (user_id) --------------------------------------
  BEGIN
    -- OI-530 Landing D: repointed from plan_json (nulled, then dropped) to current_phase; only the arbiter matters.
    INSERT INTO public.user_progress (user_id, current_phase)
      VALUES (v_user, 1)
      ON CONFLICT (user_id) DO UPDATE SET current_phase = EXCLUDED.current_phase;
    INSERT INTO _v_results VALUES ('user_progress:user_id', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('user_progress:user_id', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 12. notifications_inbox (id) -------------------------------------
  BEGIN
    INSERT INTO public.notifications_inbox (id, user_id, notif_type, title, body, created_at)
      VALUES (gen_random_uuid(), v_user, 'system', 'arbiter test', 'body', v_now)
      ON CONFLICT (id) DO UPDATE SET title = EXCLUDED.title;
    INSERT INTO _v_results VALUES ('notifications_inbox:id', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('notifications_inbox:id', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 13. sleep_logs (user_id, date) -----------------------------------
  -- POST-082 (d4b8e2): client omits id + arbiters on (user_id, date).
  BEGIN
    INSERT INTO public.sleep_logs (user_id, date, duration_hrs)
      VALUES (v_user, v_date, 8)
      ON CONFLICT (user_id, date) DO UPDATE SET duration_hrs = EXCLUDED.duration_hrs;
    INSERT INTO _v_results VALUES ('sleep_logs:user_id,date', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('sleep_logs:user_id,date', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 14. weight_logs (user_id, date) ----------------------------------
  -- POST-082 (d4b8e2): client omits id + arbiters on (user_id, date).
  BEGIN
    INSERT INTO public.weight_logs (user_id, date, weight_kg)
      VALUES (v_user, v_date, 75)
      ON CONFLICT (user_id, date) DO UPDATE SET weight_kg = EXCLUDED.weight_kg;
    INSERT INTO _v_results VALUES ('weight_logs:user_id,date', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('weight_logs:user_id,date', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 15. body_measurements (user_id, date) ----------------------------
  -- POST-082 (d4b8e2): client omits id + arbiters on (user_id, date).
  BEGIN
    INSERT INTO public.body_measurements (user_id, date)
      VALUES (v_user, v_date)
      ON CONFLICT (user_id, date) DO UPDATE SET date = EXCLUDED.date;
    INSERT INTO _v_results VALUES ('body_measurements:user_id,date', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('body_measurements:user_id,date', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 16. progress_photos (id) -----------------------------------------
  -- POST-154 (d8f2a6): trg_progress_photo_pro refuses a progress_photos INSERT for a user with no
  -- active, unexpired subscription, and triggers fire for the postgres role too. Alice has none at
  -- this point (case 27's redeem_referral_atomic grants hers later), so the case seeds an active
  -- monthly row first and removes it right after the photo INSERT: case 27's referee state stays
  -- byte-identical to what it was before the rule. An exception rolls the seed back with the block.
  BEGIN
    INSERT INTO public.subscriptions (user_id, plan, status, start_date, end_date)
      VALUES (v_user, 'monthly', 'active', v_now, v_now + interval '30 days');
    INSERT INTO public.progress_photos (id, user_id, storage_path, taken_at)
      VALUES (gen_random_uuid(), v_user, 'arbiter/test.jpg', v_now)
      ON CONFLICT (id) DO UPDATE SET storage_path = EXCLUDED.storage_path;
    DELETE FROM public.subscriptions WHERE user_id = v_user;
    INSERT INTO _v_results VALUES ('progress_photos:id', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('progress_photos:id', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 17. daily_steps (user_id, date) ----------------------------------
  BEGIN
    INSERT INTO public.daily_steps (user_id, date, steps)
      VALUES (v_user, v_date, 1000)
      ON CONFLICT (user_id, date) DO UPDATE SET steps = EXCLUDED.steps;
    INSERT INTO _v_results VALUES ('daily_steps:user_id,date', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('daily_steps:user_id,date', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 18. workout_logs (user_id, date, workout_name) -------------------
  -- POST-2026-06-05 (F-A): the live arbiter is
  -- uniq_workout_logs_user_date_workout_name; the column is `workout_name`
  -- (NOT `exercise_name`, which never existed on workout_logs).
  BEGIN
    INSERT INTO public.workout_logs (id, user_id, date, workout_name, logged_at)
      VALUES (gen_random_uuid(), v_user, v_date, 'arbiter test', v_now)
      ON CONFLICT (user_id, date, workout_name) DO UPDATE SET logged_at = EXCLUDED.logged_at;
    INSERT INTO _v_results VALUES ('workout_logs:user_id,date,workout_name', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('workout_logs:user_id,date,workout_name', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 19. workout_log_exercises (user_id, workout_log_id, exercise_id, set_number) -----
  -- POST-082 (d4b8e2): the global (wlog,ex,set) UNIQUE was replaced by the
  -- user-inclusive arbiter; client omits id + arbiters on
  -- (user_id, workout_log_id, exercise_id, set_number). (workout_log_id is a
  -- plain uuid column — no FK — so a synthetic uuid is fine.)
  BEGIN
    INSERT INTO public.workout_log_exercises
      (workout_log_id, exercise_id, exercise_name, set_number, user_id, completed_at)
      VALUES (gen_random_uuid(), 'arbiter exercise', 'arbiter test', 1, v_user, v_now)
      ON CONFLICT (user_id, workout_log_id, exercise_id, set_number) DO UPDATE SET completed_at = EXCLUDED.completed_at;
    INSERT INTO _v_results VALUES ('workout_log_exercises:user_id,workout_log_id,exercise_id,set_number', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('workout_log_exercises:user_id,workout_log_id,exercise_id,set_number', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 20. workout_log_sets (user_id, workout_log_id, exercise_id, set_number) ---
  -- POST-082 (d4b8e2): user-inclusive arbiter (replaces the old global key);
  -- the per-set table also gained user_id in the natural key.
  BEGIN
    INSERT INTO public.workout_log_sets
      (workout_log_id, exercise_id, set_number, user_id, reps, weight_kg)
      VALUES (gen_random_uuid(), 'arbiter exercise', 1, v_user, 10, 50)
      ON CONFLICT (user_id, workout_log_id, exercise_id, set_number) DO UPDATE SET reps = EXCLUDED.reps;
    INSERT INTO _v_results VALUES ('workout_log_sets:user_id,workout_log_id,exercise_id,set_number', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('workout_log_sets:user_id,workout_log_id,exercise_id,set_number', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 21. workout_schedule_completions (user_id, scheduled_date) -------
  BEGIN
    INSERT INTO public.workout_schedule_completions
      (user_id, scheduled_date, workout_name)
      VALUES (v_user, v_date, 'arbiter test')
      ON CONFLICT (user_id, scheduled_date) DO UPDATE SET workout_name = EXCLUDED.workout_name;
    INSERT INTO _v_results VALUES ('workout_schedule_completions:user_id,scheduled_date', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('workout_schedule_completions:user_id,scheduled_date', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 22. streaks (user_id, week_start) --------------------------------
  BEGIN
    INSERT INTO public.streaks (user_id, week_start, workouts_completed)
      VALUES (v_user, v_date, 1)
      ON CONFLICT (user_id, week_start) DO UPDATE SET workouts_completed = EXCLUDED.workouts_completed;
    INSERT INTO _v_results VALUES ('streaks:user_id,week_start', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('streaks:user_id,week_start', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 23. workout_templates (user_id, name) ----------------------------
  BEGIN
    INSERT INTO public.workout_templates (id, user_id, name)
      VALUES (gen_random_uuid(), v_user, 'arbiter template')
      ON CONFLICT (user_id, name) DO UPDATE SET name = EXCLUDED.name;
    INSERT INTO _v_results VALUES ('workout_templates:user_id,name', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('workout_templates:user_id,name', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 24. template_exercises (template_id, order_index) ----------------
  BEGIN
    INSERT INTO public.workout_templates (id, user_id, name)
      VALUES (gen_random_uuid(), v_user, 'arbiter template ex')
      ON CONFLICT (user_id, name) DO UPDATE SET name = EXCLUDED.name
      RETURNING id INTO v_tmpl_id;
    INSERT INTO public.template_exercises
      (id, template_id, order_index, exercise_name)
      VALUES (gen_random_uuid(), v_tmpl_id, 1, 'arbiter test')
      ON CONFLICT (template_id, order_index) DO UPDATE SET exercise_name = EXCLUDED.exercise_name;
    INSERT INTO _v_results VALUES ('template_exercises:template_id,order_index', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('template_exercises:template_id,order_index', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 25. scheduled_workouts (user_id, scheduled_date) -----------------
  BEGIN
    INSERT INTO public.scheduled_workouts
      (user_id, scheduled_date, status)
      VALUES (v_user, v_date, 'planned')
      ON CONFLICT (user_id, scheduled_date) DO UPDATE SET status = EXCLUDED.status;
    INSERT INTO _v_results VALUES ('scheduled_workouts:user_id,scheduled_date', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('scheduled_workouts:user_id,scheduled_date', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 26. saved_diet_plans (user_id) -----------------------------------
  BEGIN
    INSERT INTO public.saved_diet_plans (user_id, plan_json)
      VALUES (v_user, '{}'::jsonb)
      ON CONFLICT (user_id) DO UPDATE SET plan_json = EXCLUDED.plan_json;
    INSERT INTO _v_results VALUES ('saved_diet_plans:user_id', 'ok', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('saved_diet_plans:user_id', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 27. redeem_referral_atomic -> 1 referral_trial subscription, the REFEREE's (a1c9f4, 159) ----
  -- NOT an onConflict test, but the actual failing referral callsite, verified on
  -- the live schema with this same harness. The RPC takes the code as a PARAM and
  -- never reads referral_codes (that lookup lives in the EF), so no code row needed.
  -- Pre-094: the RPC's subscriptions INSERT 23502s on the razorpay_* NOT NULL ->
  -- this case is 'fail'. Post-094 the referee's referral_trial row has a NULL
  -- razorpay_payment_id (proving no UNIQUE-NULL collision) -> 'ok'. Since migration 159 (founder
  -- decision 2026-10-12) the REFERRER gets nothing at redemption - the hourly job credits them when
  -- the friend pays - so the expected count is ONE row, the referee's, and none for the referrer.
  BEGIN
    INSERT INTO public.users (id, email, full_name)
      VALUES (v_referrer, 'test+arbiter-referrer@avya.local', 'arbiter referrer')
      ON CONFLICT (id) DO NOTHING;
    PERFORM public.redeem_referral_atomic('AVYA-ARBTEST', v_referrer, v_user, 7);
    IF (SELECT count(*) FROM public.subscriptions
          WHERE plan = 'referral_trial'
            AND user_id IN (v_referrer, v_user)
            AND razorpay_payment_id IS NULL) = 1
       AND (SELECT count(*) FROM public.subscriptions
             WHERE plan = 'referral_trial' AND user_id = v_user AND razorpay_payment_id IS NULL) = 1 THEN
      INSERT INTO _v_results VALUES ('redeem_referral_atomic:1_referral_trial_row', 'ok', NULL, NULL);
    ELSE
      INSERT INTO _v_results VALUES ('redeem_referral_atomic:1_referral_trial_row', 'fail', 'ASSERT',
        'expected exactly 1 referral_trial row (the referee''s) with NULL razorpay_payment_id and none for the referrer');
    END IF;
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('redeem_referral_atomic:1_referral_trial_row', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 28. subscription mirror dropped; an active grant needs no mirror (OI-202) ----
  -- Migration 152 dropped users.subscription_status / users.subscription_expires_at
  -- and the trigger (trg_subscription_update_user) + functions that maintained them.
  -- (This case used to pin that trigger's monotonic GREATEST expiry guard, a1c9f4 —
  -- moot once the mirror is gone.) Asserts the drop AND that granting an active
  -- subscription still works with no trigger behind it. Pre-152 the columns exist
  -- -> 'fail'; post-152 -> 'ok'.
  BEGIN
    INSERT INTO public.users (id, email, full_name)
      VALUES (v_greatest, 'test+arbiter-greatest@avya.local', 'arbiter greatest')
      ON CONFLICT (id) DO NOTHING;
    INSERT INTO public.subscriptions (user_id, plan, status, start_date, end_date)
      VALUES (v_greatest, 'referral_trial', 'active', v_now, v_now + interval '7 days');
    IF EXISTS (SELECT 1 FROM information_schema.columns
                WHERE table_schema = 'public' AND table_name = 'users'
                  AND column_name IN ('subscription_status', 'subscription_expires_at')) THEN
      INSERT INTO _v_results VALUES ('subscription_mirror:dropped', 'fail', 'ASSERT',
        'users.subscription_status / subscription_expires_at still exist');
    ELSIF EXISTS (SELECT 1 FROM pg_trigger
                   WHERE tgname = 'trg_subscription_update_user' AND NOT tgisinternal) THEN
      INSERT INTO _v_results VALUES ('subscription_mirror:dropped', 'fail', 'ASSERT',
        'trg_subscription_update_user still exists');
    ELSIF (SELECT count(*) FROM public.subscriptions
             WHERE user_id = v_greatest AND status = 'active'
               AND end_date > v_now) <> 1 THEN
      INSERT INTO _v_results VALUES ('subscription_mirror:dropped', 'fail', 'ASSERT',
        'active grant row missing after insert');
    ELSE
      INSERT INTO _v_results VALUES ('subscription_mirror:dropped', 'ok', NULL, NULL);
    END IF;
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('subscription_mirror:dropped', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 29. user_schedule_weeks (user_id, week_start) -- OI-530 Landing B ----
  -- `_pushScheduleWeeks` (sync_workout.dart) upserts onConflict 'user_id,week_start' (migration 192 PK). The second
  -- upsert must UPDATE the same row (one row, new days), not insert a second.
  BEGIN
    INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
      VALUES (v_user, DATE '2026-11-23', '{"schedule_2026-11-24": {"status": "planned"}}'::jsonb)
      ON CONFLICT (user_id, week_start) DO UPDATE SET days = EXCLUDED.days;
    INSERT INTO public.user_schedule_weeks (user_id, week_start, days)
      VALUES (v_user, DATE '2026-11-23', '{"schedule_2026-11-24": {"status": "completed"}}'::jsonb)
      ON CONFLICT (user_id, week_start) DO UPDATE SET days = EXCLUDED.days;
    IF (SELECT count(*) FROM public.user_schedule_weeks WHERE user_id = v_user AND week_start = DATE '2026-11-23') = 1
       AND (SELECT days->'schedule_2026-11-24'->>'status' FROM public.user_schedule_weeks
             WHERE user_id = v_user AND week_start = DATE '2026-11-23') = 'completed' THEN
      INSERT INTO _v_results VALUES ('user_schedule_weeks:user_id,week_start', 'ok', NULL, NULL);
    ELSE
      INSERT INTO _v_results VALUES ('user_schedule_weeks:user_id,week_start', 'fail', 'ASSERT',
        'expected one row whose days were replaced by the second upsert');
    END IF;
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('user_schedule_weeks:user_id,week_start', 'fail', SQLSTATE, SQLERRM);
  END;

  ----- 30. user_workout_plan (user_id) -- OI-530 Landing B ---------------
  -- `_pushScheduleWeeks` upserts the plan row onConflict 'user_id' (migration 192 PK).
  BEGIN
    INSERT INTO public.user_workout_plan (user_id, plan, plan_start_date, plan_end_date, weeks)
      VALUES (v_user, '{"phase": 1}'::jsonb, '2026-11-16', '2026-12-13', '["2026-11-16"]'::jsonb)
      ON CONFLICT (user_id) DO UPDATE SET plan = EXCLUDED.plan, weeks = EXCLUDED.weeks;
    INSERT INTO public.user_workout_plan (user_id, plan, plan_start_date, plan_end_date, weeks)
      VALUES (v_user, '{"phase": 2}'::jsonb, '2026-11-16', '2026-12-13', '["2026-11-16", "2026-11-23"]'::jsonb)
      ON CONFLICT (user_id) DO UPDATE SET plan = EXCLUDED.plan, weeks = EXCLUDED.weeks;
    IF (SELECT count(*) FROM public.user_workout_plan WHERE user_id = v_user) = 1
       AND (SELECT jsonb_array_length(weeks) FROM public.user_workout_plan WHERE user_id = v_user) = 2 THEN
      INSERT INTO _v_results VALUES ('user_workout_plan:user_id', 'ok', NULL, NULL);
    ELSE
      INSERT INTO _v_results VALUES ('user_workout_plan:user_id', 'fail', 'ASSERT',
        'expected one plan row carrying the second upsert''s manifest');
    END IF;
  EXCEPTION WHEN OTHERS THEN
    INSERT INTO _v_results VALUES ('user_workout_plan:user_id', 'fail', SQLSTATE, SQLERRM);
  END;

END $outer$;

-- Emit results. The Dart caller parses this resultset.
SELECT label, status, sqlstate, msg
  FROM _v_results
 ORDER BY label;

ROLLBACK;
