-- Intent: public.restore_bundle(): everything a full reload of the app needs, for the signed-in user, in ONE read-only statement instead of about 60 requests (scale phase 4a-1). restore-user-snapshot asks it first and keeps its own reads as the way back.
-- Destructive?: no   -- one new function; no table, row, column, policy or existing function is touched
-- Rollback strategy: inline   -- reverse DDL commented at the end of this file; without the function restore-user-snapshot reads as before
-- Linked diagnose-doc: n/a   -- cost and speed, not a bug fix; plan docs/plans/scale4-startup-sync.md

-- The keys, columns, filters, orders and limits are those of supabase/functions/restore-user-snapshot/restore_reads.ts and
-- paged_reads.ts with `week_rows: true`: a change there is a new version of this function (test: scripts/ci/restore_bundle_check.py).
-- It runs with the caller's rights, so row security applies to every read; the filters on v_uid are there for the indexes
-- and as a second fence. It takes no parameters: the user can only be the one in the token.

CREATE FUNCTION public.restore_bundle()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = public, pg_temp
SET timezone = 'UTC'
AS $fn$
DECLARE
  v_uid    uuid := auth.uid();
  v_since  constant timestamptz := '2020-01-01T00:00:00Z';
  v_tables jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'restore_bundle: no signed-in user' USING ERRCODE = '42501';
  END IF;

  SELECT jsonb_build_object(
    'user_profile', (
      SELECT coalesce(jsonb_agg(to_jsonb(r)), '[]'::jsonb)
      FROM (SELECT * FROM public.user_profile WHERE user_id = v_uid LIMIT 1) r),
    'users', (
      SELECT jsonb_build_object('full_name', u.full_name, 'email', u.email)
      FROM public.users u WHERE u.id = v_uid),
    -- plan_json is the old plan bundle (up to 1 MB); no app build reads it (OI-530 Landing D).
    'user_progress', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) - 'plan_json'), '[]'::jsonb)
      FROM (SELECT * FROM public.user_progress WHERE user_id = v_uid LIMIT 1) r),
    'user_preferences', (
      SELECT coalesce(jsonb_agg(to_jsonb(r)), '[]'::jsonb)
      FROM (SELECT * FROM public.user_preferences WHERE user_id = v_uid LIMIT 1) r),
    -- Deleted templates too, live ones first: the app removes its copies of the deleted ones.
    'workout_templates', (
      SELECT coalesce(jsonb_agg(
               to_jsonb(r) || jsonb_build_object('template_exercises', (
                 SELECT coalesce(jsonb_agg(to_jsonb(e) ORDER BY e.order_index, e.id), '[]'::jsonb)
                 FROM public.template_exercises e WHERE e.template_id = r.id))
               ORDER BY r.deleted_at NULLS FIRST, r.id), '[]'::jsonb)
      FROM (SELECT * FROM public.workout_templates WHERE user_id = v_uid
            ORDER BY deleted_at NULLS FIRST, id LIMIT 500) r),
    -- Always empty; every app build asks for the key.
    'workout_plan', '[]'::jsonb,
    'user_custom_exercises', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.created_at, r.id), '[]'::jsonb)
      FROM public.user_custom_exercises r WHERE r.user_id = v_uid),
    'user_custom_foods', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.created_at, r.id), '[]'::jsonb)
      FROM public.user_custom_foods r WHERE r.user_id = v_uid),
    'workout_logs', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.created_at, r.id), '[]'::jsonb)
      FROM public.workout_logs r WHERE r.user_id = v_uid AND r.created_at >= v_since),
    'workout_log_exercises', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.completed_at, r.created_at, r.id), '[]'::jsonb)
      FROM public.workout_log_exercises r WHERE r.user_id = v_uid AND r.completed_at >= v_since),
    'workout_log_sets', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.completed_at, r.created_at, r.id), '[]'::jsonb)
      FROM public.workout_log_sets r WHERE r.user_id = v_uid AND r.completed_at >= v_since),
    'workout_schedule_completions', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.scheduled_date, r.id), '[]'::jsonb)
      FROM public.workout_schedule_completions r WHERE r.user_id = v_uid AND r.completed_at >= v_since),
    'weight_logs', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.created_at, r.id), '[]'::jsonb)
      FROM public.weight_logs r WHERE r.user_id = v_uid AND r.created_at >= v_since),
    'daily_steps', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.date, r.id), '[]'::jsonb)
      FROM public.daily_steps r WHERE r.user_id = v_uid AND r.date >= v_since::date),
    'nutrition_logs', (
      SELECT coalesce(jsonb_agg(
               to_jsonb(r) || jsonb_build_object('nutrition_log_items', (
                 SELECT coalesce(jsonb_agg(to_jsonb(i) ORDER BY i.item_index, i.id), '[]'::jsonb)
                 FROM public.nutrition_log_items i WHERE i.log_id = r.id))
               ORDER BY r.created_at, r.id), '[]'::jsonb)
      FROM public.nutrition_logs r WHERE r.user_id = v_uid AND r.created_at >= v_since),
    'body_measurements', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.created_at, r.id), '[]'::jsonb)
      FROM public.body_measurements r WHERE r.user_id = v_uid AND r.created_at >= v_since),
    'water_logs', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.date, r.id), '[]'::jsonb)
      FROM public.water_logs r WHERE r.user_id = v_uid AND r.date >= v_since::date),
    'sleep_logs', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.created_at, r.id), '[]'::jsonb)
      FROM public.sleep_logs r WHERE r.user_id = v_uid AND r.created_at >= v_since),
    'streaks', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.week_start DESC, r.id), '[]'::jsonb)
      FROM (SELECT * FROM public.streaks WHERE user_id = v_uid ORDER BY week_start DESC, id LIMIT 52) r),
    -- A template of another user is not visible here, so its slot is null, as scopeEmbed answers.
    'scheduled_workouts', (
      SELECT coalesce(jsonb_agg(
               to_jsonb(r) || jsonb_build_object('template', (
                 SELECT jsonb_build_object(
                   'id', t.id, 'name', t.name, 'workout_type', t.workout_type, 'deleted_at', t.deleted_at,
                   'template_exercises', (
                     SELECT coalesce(jsonb_agg(to_jsonb(e) ORDER BY e.order_index, e.id), '[]'::jsonb)
                     FROM public.template_exercises e WHERE e.template_id = t.id))
                 FROM public.workout_templates t WHERE t.id = r.template_id AND t.user_id = v_uid))
               ORDER BY r.scheduled_date, r.id), '[]'::jsonb)
      FROM public.scheduled_workouts r WHERE r.user_id = v_uid AND r.scheduled_date >= v_since::date),
    'user_saved_meals', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.created_at, r.id), '[]'::jsonb)
      FROM (SELECT * FROM public.user_saved_meals WHERE user_id = v_uid ORDER BY created_at, id LIMIT 500) r),
    -- The newest 1000, oldest first.
    'ai_coach_interactions', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.created_at, r.id), '[]'::jsonb)
      FROM (SELECT * FROM public.ai_coach_interactions WHERE user_id = v_uid AND created_at >= v_since
            ORDER BY created_at DESC, id DESC LIMIT 1000) r),
    -- These ten columns only: the others are the server's own.
    'coach_memory', (
      SELECT to_jsonb(r)
      FROM (SELECT committed_at, committed_to_lt_cdr, induction_completed_at, why_now, definition_of_winning,
                   known_injuries, typical_wake_time, preferred_workout_time, body_part_priorities, coach_notes
            FROM public.coach_memory WHERE user_id = v_uid) r),
    'freezes', (
      SELECT to_jsonb(r)
      FROM (SELECT streak_freezes_available, streak_freezes_used_dates, streak_freezes_last_refill,
                   streak_freezes_first_pro_grant_done, streak_progress_version
            FROM public.user_progress WHERE user_id = v_uid) r),
    'notifications_inbox', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.created_at DESC, r.id), '[]'::jsonb)
      FROM (SELECT * FROM public.notifications_inbox WHERE user_id = v_uid
            ORDER BY created_at DESC, id LIMIT 200) r),
    'saved_diet_plan', (
      SELECT jsonb_build_object('plan_json', p.plan_json)
      FROM public.saved_diet_plans p WHERE p.user_id = v_uid),
    'rank_promotions', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.achieved_at DESC, r.id), '[]'::jsonb)
      FROM (SELECT * FROM public.rank_promotions WHERE user_id = v_uid
            ORDER BY achieved_at DESC, id LIMIT 20) r),
    'referral_codes', (
      SELECT to_jsonb(r)
      FROM (SELECT code, expires_at, created_at FROM public.referral_codes
            WHERE user_id = v_uid AND expires_at > now() ORDER BY created_at DESC LIMIT 1) r),
    -- By name: a signed-in user may not read every column of this table.
    'referral_redemptions', (
      SELECT coalesce(jsonb_agg(to_jsonb(r) ORDER BY r.created_at DESC), '[]'::jsonb)
      FROM (SELECT code, referrer_id, referee_id, days_granted_each, created_at
            FROM public.referral_redemptions WHERE referrer_id = v_uid OR referee_id = v_uid
            ORDER BY created_at DESC LIMIT 50) r),
    'user_schedule_weeks', (
      SELECT coalesce(jsonb_agg(
               jsonb_build_object('week_start', w.week_start, 'days', w.days, 'updated_at', w.updated_at)
               ORDER BY w.week_start), '[]'::jsonb)
      FROM public.user_schedule_weeks w WHERE w.user_id = v_uid),
    'user_workout_plan', (
      SELECT coalesce(jsonb_agg(to_jsonb(r)), '[]'::jsonb)
      FROM (SELECT plan, plan_start_date, plan_end_date, weeks, updated_at
            FROM public.user_workout_plan WHERE user_id = v_uid LIMIT 1) r)
  ) INTO v_tables;

  -- Too much for one answer (the worker has little memory): the caller then reads page by page.
  IF pg_column_size(v_tables) > 8 * 1024 * 1024 THEN
    RETURN jsonb_build_object('too_large', true);
  END IF;
  RETURN v_tables;
END;
$fn$;

COMMENT ON FUNCTION public.restore_bundle() IS
  'Everything a full reload of the app needs, for the signed-in user (scale phase 4a-1). Read-only; same rows as restore-user-snapshot''s own reads.';

REVOKE ALL ON FUNCTION public.restore_bundle() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.restore_bundle() FROM anon;
REVOKE ALL ON FUNCTION public.restore_bundle() FROM service_role;
GRANT EXECUTE ON FUNCTION public.restore_bundle() TO authenticated;

NOTIFY pgrst, 'reload schema';

-- Reverse:
--   DROP FUNCTION public.restore_bundle();
