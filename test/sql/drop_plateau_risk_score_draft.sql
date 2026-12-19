-- Intent: OI-606 (founder go 2026-12-19): remove the retired plateau score: drop coach_memory.plateau_risk_score (NULL in every row since migration 197) and the third output column of compute_coach_signals_for_user, whose body is otherwise unchanged; the one plateau rule is the app's e1RM scan (OI-538 Landing 4d-ii).
-- Destructive?: yes   -- drops a column; guarded: aborts if any row holds a value, so no data can be lost
-- Rollback strategy: inline   -- re-add the column with its 0..1 CHECK and re-create the three-column function (block at the end of the file)
-- Linked diagnose-doc: n/a   -- a removal tracked as OI-606 (plan docs/plans/oi606-drop-plateau-risk-score.md); no bug
-- DRAFT: lives at test/sql/drop_plateau_risk_score_draft.sql until reviewed; then mint a number (sh scripts/mint_migration.sh), copy byte for byte to supabase/migrations/<n>_drop_plateau_risk_score.sql (cmp), rehearse that file (F=<file> bash test/sql/drop_plateau_risk_score_local.sh), apply AFTER compute-coach-signals is deployed from the merged code (the old bundle sends the key and would fail every upsert), and commit file + ledger (Gate 39 hash) + backups/live_schema_columns.json together, deleting this draft and, in the SAME commit, re-pointing test/contracts/drop_plateau_risk_score_draft_pin_test.dart (its draft path and its "the draft is a draft" test become "ONE applied migration": one holder, one ledger entry) and the rehearsal's default F= to the applied file.

-- APPLY AS ONE TRANSACTION: MCP apply_migration sends the file as one statement string (an implicit transaction), as
-- 197 was; the rehearsal runs it the same way (psql -c "$(cat file)"). A failed guard or self-check rolls back all of it.
--
-- The function body is migration 197's, byte for byte (md5 of 197's body = the live prosrc md5
-- 5a4599c625fbd8d7d7be6354d38404af, length 3653, read 2026-12-19), except the two `return query` lines lose their
-- `null::real` column. The signature changes, so it is DROP + CREATE, not CREATE OR REPLACE; a new function in
-- public gets the schema's default privileges (live pg_default_acl, postgres and supabase_admin: EXECUTE to anon,
-- authenticated, service_role), so the REVOKE below is REQUIRED, not belt-and-braces.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

-- DROP COLUMN needs ACCESS EXCLUSIVE; taking it first means no lock upgrade, and no write can put a value in between
-- the guard and the drop. A lock timeout rolls everything back; retry later (never inside 02:25 to 03:00 IST, the
-- nightly compute-coach-signals run).
LOCK TABLE public.coach_memory IN ACCESS EXCLUSIVE MODE;

DO $guard$
BEGIN
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid = 'public.compute_coach_signals_for_user(uuid)'::regprocedure)
     IS DISTINCT FROM '5a4599c625fbd8d7d7be6354d38404af' THEN
    RAISE EXCEPTION 'drop_plateau_risk_score: the live compute_coach_signals_for_user is not the reviewed body';
  END IF;
  IF EXISTS (SELECT 1 FROM public.coach_memory WHERE plateau_risk_score IS NOT NULL) THEN
    RAISE EXCEPTION 'drop_plateau_risk_score: a row holds a plateau score; nothing is dropped';
  END IF;
END
$guard$;

DROP FUNCTION public.compute_coach_signals_for_user(uuid);

CREATE FUNCTION public.compute_coach_signals_for_user(p_user_id uuid)
 returns table(dropout_risk_score real, pro_upgrade_probability real)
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
    return query select 0::real, 0::real;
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

  return query select v_dropout, v_upgrade;
end;
$function$;

REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM anon;
REVOKE ALL ON FUNCTION public.compute_coach_signals_for_user(uuid) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.compute_coach_signals_for_user(uuid) TO service_role;

ALTER TABLE public.coach_memory DROP COLUMN plateau_risk_score;

-- Self-check: the column and its CHECK are gone; definer, pinned path, the two output columns, the exact ACL, no
-- execute for anon / authenticated; the missing-user return is one row (0, 0).
DO $chk$
DECLARE
  v_oid oid := 'public.compute_coach_signals_for_user(uuid)'::regprocedure;
  v_r record;
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.columns
             WHERE table_schema = 'public' AND table_name = 'coach_memory' AND column_name = 'plateau_risk_score') THEN
    RAISE EXCEPTION 'drop_plateau_risk_score: the column is still there';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'coach_memory_plateau_risk_score_check') THEN
    RAISE EXCEPTION 'drop_plateau_risk_score: the CHECK is still there';
  END IF;
  IF NOT (SELECT prosecdef FROM pg_proc WHERE oid = v_oid) THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: not SECURITY DEFINER';
  END IF;
  IF (SELECT proconfig FROM pg_proc WHERE oid = v_oid) IS DISTINCT FROM ARRAY['search_path=public'] THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: proconfig is not exactly search_path=public';
  END IF;
  IF pg_get_function_result(v_oid) IS DISTINCT FROM 'TABLE(dropout_risk_score real, pro_upgrade_probability real)' THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: output columns are %', pg_get_function_result(v_oid);
  END IF;
  IF (SELECT proargnames[2:3] FROM pg_proc WHERE oid = v_oid)
     IS DISTINCT FROM ARRAY['dropout_risk_score', 'pro_upgrade_probability'] THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: output names changed';
  END IF;
  IF (SELECT proacl::text FROM pg_proc WHERE oid = v_oid)
     IS DISTINCT FROM '{postgres=X/postgres,service_role=X/postgres}' THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: ACL is %', (SELECT proacl::text FROM pg_proc WHERE oid = v_oid);
  END IF;
  IF has_function_privilege('anon', v_oid, 'EXECUTE') OR has_function_privilege('authenticated', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: anon or authenticated can execute';
  END IF;
  IF NOT has_function_privilege('service_role', v_oid, 'EXECUTE') THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: service_role cannot execute';
  END IF;
  IF (SELECT count(*) FROM public.compute_coach_signals_for_user('00000000-0000-0000-0000-000000000000'::uuid)) <> 1 THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: the missing-user return is not one row';
  END IF;
  SELECT * INTO v_r FROM public.compute_coach_signals_for_user('00000000-0000-0000-0000-000000000000'::uuid);
  IF NOT FOUND OR v_r.dropout_risk_score IS DISTINCT FROM 0 OR v_r.pro_upgrade_probability IS DISTINCT FROM 0 THEN
    RAISE EXCEPTION 'compute_coach_signals_for_user: the missing-user return changed';
  END IF;
END
$chk$;

NOTIFY pgrst, 'reload schema';

-- Rollback (inline, one transaction; no data to restore: every value was NULL):
-- ALTER TABLE public.coach_memory ADD COLUMN plateau_risk_score real
--   CONSTRAINT coach_memory_plateau_risk_score_check CHECK (plateau_risk_score >= 0 AND plateau_risk_score <= 1);
-- DROP FUNCTION public.compute_coach_signals_for_user(uuid);
-- then re-run migration 197 lines 29-157 (its CREATE OR REPLACE, now a create, and its four REVOKE/GRANT lines),
-- and check md5(prosrc) = '5a4599c625fbd8d7d7be6354d38404af' and proacl = '{postgres=X/postgres,service_role=X/postgres}'.
