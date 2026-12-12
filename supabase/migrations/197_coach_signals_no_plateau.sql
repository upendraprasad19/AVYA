-- Intent: compute_coach_signals_for_user (OI-538 Landing 4d-i): the old plateau score (10-day flat body weight + calories over target) is removed and returned as NULL, the signal day windows become IST dates, and every stored plateau_risk_score is cleared; the one plateau definition is the app's e1RM scan (founder ruling (g), 2026-11-30), ported in 4d-ii.
-- Destructive?: yes   -- rewrites rows: coach_memory.plateau_risk_score set to NULL where not null (a derived score the nightly job recomputes; no user-entered data)
-- Rollback strategy: inline   -- re-apply test/sql/fixtures/compute_coach_signals_for_user_before_4d.sql (the live body read 2026-12-02); cleared scores are not restored (derived, and no reader after 4d-i)
-- Linked diagnose-doc: 2026-12-02-coach-signals-no-plateau-65d0a1

-- APPLY AS ONE TRANSACTION (MCP apply_migration sends the file as one statement string; psql needs
-- --single-transaction): a failed self-check must roll back the CREATE and the UPDATE with it.
--
-- DRAFT (supabase/migrations/CLAUDE.md "Review a migration as a DRAFT outside this directory"): reviewed and rehearsed
-- here (test/sql/coach_signals_no_plateau_local.sh); after review it is copied byte for byte to
-- supabase/migrations/197_coach_signals_no_plateau.sql (number reserved: mig/197) and applied.
--
-- Rewritten from the LIVE definition (pg_get_functiondef read 2026-12-02, md5 d74ab03da88ab28a76cabb638a8c9ac0: the body
-- of migration 028 with its comments stripped). Changes:
--   1. The plateau block and its nine variables are deleted; plateau_risk_score is NULL on both returns (the return
--      shape is unchanged, so compute-coach-signals and the app's CoachMemory model are untouched).
--   2. Day windows are IST dates: v_today = (now() at time zone 'Asia/Kolkata')::date, and `v_today - N` is a date
--      (the two workout windows, the sleep window); days_no_weigh = whole IST days since the last weigh-in date (was a
--      fractional difference from UTC midnight), and a weigh-in dated after today is left out (it gave a negative count
--      that could push the dropout score below coach_memory's CHECK 0..1), and the score is floored at 0 (a future-dated
--      message did the same through the silence term). The 7-day message count stays an instant window.
--   3. count(id) on ai_coach_interactions (scripts/check_usage_counter_source.dart).
-- CREATE OR REPLACE resets SECURITY DEFINER and proconfig unless restated (supabase/migrations/CLAUDE.md): both are
-- restated below, and the grants are restated after it.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE OR REPLACE FUNCTION public.compute_coach_signals_for_user(p_user_id uuid)
 returns table(dropout_risk_score real, plateau_risk_score real, pro_upgrade_probability real)
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_today               date := (now() at time zone 'Asia/Kolkata')::date;
  v_w_now               numeric;
  v_w_avg               numeric;
  v_days_silent         numeric;
  v_days_no_weigh       numeric;
  v_sleep_avg           numeric;
  v_account_created     timestamptz;
  v_trial_days_remaining numeric;
  v_msgs_per_day_7d     numeric;
  v_current_streak_weeks int;
  v_has_paid_sub        boolean;
  v_pro_gates_met       int := 0;
  v_dropout             real := 0;
  v_upgrade             real := 0;
begin
  select created_at
    into v_account_created
  from public.users
  where id = p_user_id;

  if v_account_created is null then
    return query select 0::real, null::real, 0::real;
    return;
  end if;

  select count(*)::numeric
    into v_w_now
  from public.workout_logs
  where user_id = p_user_id
    and date >= v_today - 7;

  select count(*)::numeric / 4.0
    into v_w_avg
  from public.workout_logs
  where user_id = p_user_id
    and date >= v_today - 35
    and date <  v_today - 7;

  select extract(epoch from now() - max(created_at)) / 86400.0
    into v_days_silent
  from public.ai_coach_interactions
  where user_id = p_user_id;

  -- A weigh-in dated after IST today is not a weigh-in (bad data or a skewed clock): it is left out, so it cannot
  -- give a negative count (which pushed the dropout score below coach_memory's CHECK 0..1, B-pass seat A F7) or hide a
  -- real gap (hermes HA F6). No weigh-in on or before today stays NULL (the 14-day default).
  select (v_today - max(date) filter (where date <= v_today))::numeric
    into v_days_no_weigh
  from public.weight_logs
  where user_id = p_user_id;

  select avg(duration_hrs)
    into v_sleep_avg
  from public.sleep_logs
  where user_id = p_user_id
    and date >= v_today - 7;

  v_dropout := least(1.0,
      0.4 * greatest(0, (coalesce(v_w_avg, 0) - coalesce(v_w_now, 0)) / nullif(v_w_avg, 0))
    + 0.3 * least(1.0, coalesce(v_days_silent, 7) / 7.0)
    + 0.2 * least(1.0, coalesce(v_days_no_weigh, 14) / 14.0)
    + 0.1 * greatest(0, (6.0 - coalesce(v_sleep_avg, 7)) / 6.0)
  );
  -- Never below 0 (hermes HD F5): a future-dated row (a message, a skewed clock) gives a negative term, and
  -- coach_memory.dropout_risk_score has a CHECK 0..1 that would fail the nightly upsert.
  v_dropout := greatest(0, coalesce(v_dropout, 0))::real;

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

    select count(id)::numeric / 7.0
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

  return query select v_dropout, null::real, v_upgrade;
end;
$function$;

REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM anon;
REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.compute_coach_signals_for_user(uuid) TO service_role;

UPDATE public.coach_memory
   SET plateau_risk_score = NULL
 WHERE plateau_risk_score IS NOT NULL;

-- Self-check: definer, pinned path, the three output columns, no execute for anon / authenticated, the plateau column
-- NULL for a user with no users row, and no stored score left.
DO $chk$
DECLARE
  v_oid oid := 'public.compute_coach_signals_for_user(uuid)'::regprocedure;
  v_r record;
BEGIN
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid) THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: not SECURITY DEFINER';
  END IF;
  IF (SELECT proconfig FROM pg_proc WHERE oid = v_oid) IS DISTINCT FROM ARRAY['search_path=public'] THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: proconfig is not exactly search_path=public';
  END IF;
  -- The live ACL read 2026-12-02 (CREATE OR REPLACE keeps it; the statements above restate it): no other grantee.
  IF (SELECT proacl::text FROM pg_proc WHERE oid = v_oid)
     IS DISTINCT FROM '{postgres=X/postgres,service_role=X/postgres}' THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: ACL changed';
  END IF;
  IF (SELECT proargnames[2:4] FROM pg_proc WHERE oid = v_oid)
     IS DISTINCT FROM ARRAY['dropout_risk_score', 'plateau_risk_score', 'pro_upgrade_probability'] THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: output columns changed';
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: anon or authenticated can execute';
  END IF;
  IF NOT has_function_privilege('service_role', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: service_role cannot execute';
  END IF;
  -- Exactly one row (hermes HA F3: a missing `return;` would add a second row computed for nobody).
  IF (SELECT count(*) FROM public.compute_coach_signals_for_user('00000000-0000-0000-0000-000000000000'::uuid)) <> 1 THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: the missing-user return is not one row';
  END IF;
  SELECT * INTO v_r FROM public.compute_coach_signals_for_user('00000000-0000-0000-0000-000000000000'::uuid);
  -- IS DISTINCT FROM: a NULL score must fail this check, and so must no row at all (seat A F1).
  IF NOT FOUND OR v_r.plateau_risk_score IS NOT NULL OR v_r.dropout_risk_score IS DISTINCT FROM 0
     OR v_r.pro_upgrade_probability IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: the missing-user return changed';
  END IF;
  IF EXISTS (SELECT 1 FROM public.coach_memory WHERE plateau_risk_score IS NOT NULL) THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: a stored plateau score is left';
  END IF;
END
$chk$;

-- Rollback (inline): re-apply test/sql/fixtures/compute_coach_signals_for_user_before_4d.sql as one transaction, then
-- the four grant statements above.
