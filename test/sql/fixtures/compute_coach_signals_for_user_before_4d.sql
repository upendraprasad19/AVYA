-- Live definition read 2026-12-02 ~11:35 IST via pg_get_functiondef (md5 of def d74ab03da88ab28a76cabb638a8c9ac0, len 4973).
-- prosecdef true; proconfig {search_path=public}; proacl {postgres=X/postgres,service_role=X/postgres}.
CREATE OR REPLACE FUNCTION public.compute_coach_signals_for_user(p_user_id uuid)
 RETURNS TABLE(dropout_risk_score real, plateau_risk_score real, pro_upgrade_probability real)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_w_now               numeric;
  v_w_avg               numeric;
  v_days_silent         numeric;
  v_days_no_weigh       numeric;
  v_sleep_avg           numeric;
  v_weight_min_10d      numeric;
  v_weight_max_10d      numeric;
  v_weight_logs_10d     int;
  v_avg_calories_10d    numeric;
  v_daily_calorie_target int;
  v_weight_unchanged    boolean := false;
  v_calorie_surplus     boolean := false;
  v_plateau_components  int := 0;
  v_account_created     timestamptz;
  v_trial_days_remaining numeric;
  v_msgs_per_day_7d     numeric;
  v_current_streak_weeks int;
  v_has_paid_sub        boolean;
  v_pro_gates_met       int := 0;
  v_dropout             real := 0;
  v_plateau             real := 0;
  v_upgrade             real := 0;
begin
  select created_at
    into v_account_created
  from public.users
  where id = p_user_id;

  if v_account_created is null then
    return query select 0::real, 0::real, 0::real;
    return;
  end if;

  select count(*)::numeric
    into v_w_now
  from public.workout_logs
  where user_id = p_user_id
    and date >= (now() - interval '7 days')::date;

  select count(*)::numeric / 4.0
    into v_w_avg
  from public.workout_logs
  where user_id = p_user_id
    and date >= (now() - interval '35 days')::date
    and date <  (now() - interval '7 days')::date;

  select extract(epoch from now() - max(created_at)) / 86400.0
    into v_days_silent
  from public.ai_coach_interactions
  where user_id = p_user_id;

  select extract(epoch from now() - max(date::timestamptz)) / 86400.0
    into v_days_no_weigh
  from public.weight_logs
  where user_id = p_user_id;

  select avg(duration_hrs)
    into v_sleep_avg
  from public.sleep_logs
  where user_id = p_user_id
    and date >= (now() - interval '7 days')::date;

  v_dropout := least(1.0,
      0.4 * greatest(0, (coalesce(v_w_avg, 0) - coalesce(v_w_now, 0)) / nullif(v_w_avg, 0))
    + 0.3 * least(1.0, coalesce(v_days_silent, 7) / 7.0)
    + 0.2 * least(1.0, coalesce(v_days_no_weigh, 14) / 14.0)
    + 0.1 * greatest(0, (6.0 - coalesce(v_sleep_avg, 7)) / 6.0)
  );
  v_dropout := coalesce(v_dropout, 0)::real;

  select count(*), min(weight_kg), max(weight_kg)
    into v_weight_logs_10d, v_weight_min_10d, v_weight_max_10d
  from public.weight_logs
  where user_id = p_user_id
    and date >= (now() - interval '10 days')::date;

  if v_weight_logs_10d >= 2
     and v_weight_min_10d is not null
     and (v_weight_max_10d - v_weight_min_10d) < 0.3 then
    v_weight_unchanged := true;
  end if;

  select coalesce(daily_calories, 2200)
    into v_daily_calorie_target
  from public.user_profile
  where user_id = p_user_id
  limit 1;
  v_daily_calorie_target := coalesce(v_daily_calorie_target, 2200);

  select avg(daily_total)
    into v_avg_calories_10d
  from (
    select date, sum(total_calories) as daily_total
    from public.nutrition_logs
    where user_id = p_user_id
      and date >= (now() - interval '10 days')::date
    group by date
  ) d;

  if v_avg_calories_10d is not null
     and v_avg_calories_10d > (v_daily_calorie_target + 100) then
    v_calorie_surplus := true;
  end if;

  v_plateau_components := (case when v_weight_unchanged then 1 else 0 end)
                       + (case when v_calorie_surplus  then 1 else 0 end);
  v_plateau := (case
    when v_plateau_components = 2 then 1.0
    when v_plateau_components = 1 then 0.5
    else 0.0
  end)::real;

  select exists (
    select 1
    from public.subscriptions
    where user_id = p_user_id
      and status = 'active'
      and end_date > now()
  ) into v_has_paid_sub;

  if v_has_paid_sub then
    v_upgrade := 0;
  else
    v_trial_days_remaining := greatest(
      0,
      30 - extract(epoch from now() - v_account_created) / 86400.0
    );

    select count(*)::numeric / 7.0
      into v_msgs_per_day_7d
    from public.ai_coach_interactions
    where user_id = p_user_id
      and created_at >= now() - interval '7 days';

    select coalesce(current_streak_weeks, 0)
      into v_current_streak_weeks
    from public.user_progress
    where user_id = p_user_id
    limit 1;
    v_current_streak_weeks := coalesce(v_current_streak_weeks, 0);

    if v_trial_days_remaining < 8 then
      v_pro_gates_met := v_pro_gates_met + 1;
    end if;
    if coalesce(v_msgs_per_day_7d, 0) > 10 then
      v_pro_gates_met := v_pro_gates_met + 1;
    end if;
    if v_current_streak_weeks > 2 then
      v_pro_gates_met := v_pro_gates_met + 1;
    end if;

    v_upgrade := (case
      when v_pro_gates_met = 3 then 1.0
      when v_pro_gates_met = 2 then 0.66
      when v_pro_gates_met = 1 then 0.33
      else 0.0
    end)::real;
  end if;

  return query select v_dropout, v_plateau, v_upgrade;
end;
$function$
