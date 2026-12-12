-- Intent: OI-674 - a streak-freeze refund is paid only for a spend of this week or last week, and only when no workout day after it and before this week's Monday was missed without cover (the freeze would have been used there).
-- Destructive?: no   -- CREATE OR REPLACE of one function body; no table, column, row, signature or grant changes
-- Rollback strategy: inline   -- re-run the CREATE OR REPLACE FUNCTION public._settle_streak_freezes_at text of migration 207 (it pays old refunds again)
-- Linked diagnose-doc: c4d9e2   -- plan docs/plans/streak-freeze-refund-replay.md (two plan review rounds)

-- WHY. The refund step of migration 207 gave back ANY past spend whose day the cloud holds as
-- completed. On the founder's account it returned a freeze spent for 2026-09-16, although the
-- account missed workouts with no freeze left in the weeks after: a freeze that had not been
-- wrongly spent would have been used there. A refund must not create a freeze the account's own
-- history had already consumed.
--
-- WHAT CHANGES. Step 4 of _settle_streak_freezes_at only (marked "books" and "Replay" below). The
-- rest of the body is migration 207's text, byte for byte (pinned by
-- test/contracts/streak_refund_replay_body_diff_test.dart). SECURITY DEFINER and the empty
-- search_path are restated (a replace resets them); the signature is unchanged, so the grants of
-- migration 207 are kept. Local proof: test/sql/streak_settle_local.sh (cases R1..).

BEGIN;
SET LOCAL lock_timeout = '5s';

CREATE OR REPLACE FUNCTION public._settle_streak_freezes_at(
  p_uid uuid,
  p_now timestamptz,
  p_client_ist_date date,
  p_candidates jsonb,
  p_gap_start date,
  p_history_ready boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  c_tz constant text := 'Asia/Kolkata';
  c_ms_max constant numeric := 4102444800000;  -- 2100-01-01 UTC in epoch milliseconds
  v_enabled boolean;
  v_today date;
  v_monday date;
  v_pro boolean;
  v_cap integer;
  v_row public.user_progress%ROWTYPE;
  v_avail integer;
  v_used text[];
  v_stamp date;
  v_stamp0 date;
  v_grant boolean;
  v_gap date;
  v_week jsonb;
  v_blocked boolean;
  v_x date;
  v_xtxt text;
  v_dates date[] := ARRAY[]::date[];
  v_newer boolean[] := ARRAY[]::boolean[];
  v_verd text[] := ARRAY[]::text[];
  v_n integer := 0;
  v_credit_due boolean;
  v_horizon_on boolean;
  v_credited boolean := false;
  v_granted boolean := false;
  v_clamped boolean := false;
  v_gap_reset boolean := false;
  v_spent text[] := ARRAY[]::text[];
  v_refunded text[] := ARRAY[]::text[];
  v_completions jsonb := '[]'::jsonb;
  v_entry text;
  v_d date;
  v_dtxt text;
  v_day jsonb;
  v_owed boolean;
  v_ms numeric;
  v_into date;
  v_pass integer;
  v_in_pass boolean;
  v_stopped boolean;
  v_stop_label text;
  v_has_completion boolean;
  v_not_workout boolean;
  v_changed boolean;
  v_version bigint;
  v_verdicts jsonb := '[]'::jsonb;
  i integer;
BEGIN
  IF p_uid IS NULL THEN
    RAISE EXCEPTION 'settle_streak_freezes: no authenticated user' USING ERRCODE = '42501';
  END IF;

  -- The switch and the clock come first and write nothing.
  SELECT c.enabled INTO v_enabled FROM public.streak_settle_config c WHERE c.id;
  IF NOT coalesce(v_enabled, false) THEN
    RETURN jsonb_build_object('status', 'disabled');
  END IF;

  v_today := (p_now AT TIME ZONE c_tz)::date;
  IF p_client_ist_date IS DISTINCT FROM v_today THEN
    RETURN jsonb_build_object('status', 'clock_mismatch',
                              'server_ist_date', to_char(v_today, 'YYYY-MM-DD'));
  END IF;
  v_monday := date_trunc('week', v_today::timestamp)::date;

  -- Candidates: an array of {d, local_newer}; malformed members dropped, duplicates collapsed
  -- (a local_newer true wins), newest first, only [today - 365, today).
  IF p_candidates IS NOT NULL AND jsonb_typeof(p_candidates) = 'array' THEN
    IF jsonb_array_length(p_candidates) > 60 THEN
      RAISE EXCEPTION 'settle_streak_freezes: at most 60 candidates' USING ERRCODE = '22023';
    END IF;
    SELECT coalesce(array_agg(y.d ORDER BY y.d DESC), ARRAY[]::date[]),
           coalesce(array_agg(y.ln ORDER BY y.d DESC), ARRAY[]::boolean[])
      INTO v_dates, v_newer
    FROM (
      SELECT x.d, bool_or(x.ln) AS ln
      FROM (
        SELECT public._streak_try_date(e.value ->> 'd') AS d,
               coalesce(e.value -> 'local_newer' = 'true'::jsonb, false) AS ln
        FROM jsonb_array_elements(p_candidates) AS e(value)
        WHERE jsonb_typeof(e.value) = 'object'
      ) x
      WHERE x.d IS NOT NULL AND x.d >= v_today - 365 AND x.d < v_today
      GROUP BY x.d
    ) y;
  END IF;
  -- A device whose restore has not settled may hold none of last week's rows. It still calls
  -- (the grant, the lapse clamp, the refunds and the gap reset read the cloud and need no device
  -- history), but no day is judged and no weekly credit is given: a credit stamped now would put
  -- a miss of last week, sent after the restore, beyond the stamp for good (settle, THEN credit).
  IF NOT coalesce(p_history_ready, true) THEN
    v_dates := ARRAY[]::date[];
    v_newer := ARRAY[]::boolean[];
  END IF;
  v_n := coalesce(array_length(v_dates, 1), 0);
  IF v_n > 0 THEN
    v_verd := array_fill(NULL::text, ARRAY[v_n]);
  END IF;

  -- The row (inserted with the column defaults when absent), locked for the whole call.
  INSERT INTO public.user_progress (user_id) VALUES (p_uid) ON CONFLICT (user_id) DO NOTHING;
  SELECT * INTO v_row FROM public.user_progress up WHERE up.user_id = p_uid FOR UPDATE;

  v_avail := coalesce(v_row.streak_freezes_available, 1);
  v_used := coalesce(v_row.streak_freezes_used_dates, ARRAY[]::text[]);
  v_stamp := v_row.streak_freezes_last_refill;
  v_grant := coalesce(v_row.streak_freezes_first_pro_grant_done, false);
  v_gap := v_row.streak_freezes_last_gap_reset;

  -- 1. Tier (the predicate of migration 193; a referral trial is a row of this table).
  v_pro := EXISTS (
    SELECT 1 FROM public.subscriptions s
    WHERE s.user_id = p_uid AND s.status = 'active' AND s.end_date > p_now
  );
  v_cap := CASE WHEN v_pro THEN 3 ELSE 1 END;

  -- 2. Lapse clamp, only once the subscription has been over for 72 hours (a webhook, renewal or
  --    store-mirror lag must not destroy banked freezes). Only a row that can still become or
  --    just was PRO holds the clamp back: an 'active' or 'expired' row by its end, any row by
  --    its creation. A cancelled or refunded row with months left does not.
  IF NOT v_pro AND v_avail > 1 AND NOT EXISTS (
    SELECT 1 FROM public.subscriptions s
    WHERE s.user_id = p_uid
      AND ((s.status IN ('active', 'expired') AND s.end_date > p_now - interval '72 hours')
           OR s.created_at > p_now - interval '72 hours')
  ) THEN
    v_avail := 1;
    v_clamped := true;
  END IF;

  -- 3. First-PRO grant, once.
  IF v_pro AND NOT v_grant THEN
    v_avail := greatest(v_avail, 3);
    v_grant := true;
    v_granted := true;
  END IF;

  -- 4. Refunds: a spend on a day that was not a miss. Paid only while there is room; an unpaid
  --    date gets NO marker and stays owed.
  FOR v_entry IN
    SELECT u.e FROM unnest(v_used) AS u(e) WHERE u.e NOT LIKE 'refund:%' ORDER BY u.e
  LOOP
    v_d := public._streak_try_date(v_entry);
    CONTINUE WHEN v_d IS NULL OR v_d >= v_today;
    CONTINUE WHEN ('refund:' || v_entry) = ANY (v_used);
    -- The books of a week close when the next week ends: only a spend for a day of this week or of
    -- last week can still be given back. An older one is final (no marker).
    CONTINUE WHEN v_d < v_monday - 7;
    v_owed := EXISTS (
      SELECT 1 FROM public.workout_schedule_completions c
      WHERE c.user_id = p_uid AND c.scheduled_date = v_d
        AND c.completed_at >= (v_d::timestamp AT TIME ZONE c_tz)
        AND c.completed_at < (((v_d + 1)::timestamp + interval '6 hours') AT TIME ZONE c_tz)
    );
    IF NOT v_owed THEN
      v_day := public._streak_cloud_day(p_uid, v_d);
      IF v_day IS NOT NULL THEN
        -- moved away in time: a non-workout row arranged before the day ended (a stamp is required).
        IF (coalesce(v_day ->> 'type', '') IN ('rest', 'off')
            OR coalesce(v_day ->> 'status', '') IN ('moved', 'dropped'))
           AND jsonb_typeof(v_day -> 'arranged_at_ms') = 'number' THEN
          v_ms := (v_day ->> 'arranged_at_ms')::numeric;
          -- A stamp outside 1970..2100 is no stamp (to_timestamp raises on a huge number, and this
          -- loop revisits the date on every call, so one bad row would wedge the account).
          IF v_ms >= 0 AND v_ms <= c_ms_max THEN
            IF to_timestamp(v_ms / 1000.0) < ((v_d + 1)::timestamp AT TIME ZONE c_tz) THEN
              v_owed := true;
            END IF;
          END IF;
        END IF;
        -- rescued into a later day of the same week (current week only).
        IF NOT v_owed AND v_d >= v_monday AND coalesce(v_day ->> 'type', '') = 'rest'
           AND jsonb_typeof(v_day -> 'rescued_into') = 'string' THEN
          v_into := public._streak_try_date(v_day ->> 'rescued_into');
          IF v_into IS NOT NULL AND v_into > v_d
             AND date_trunc('week', v_into::timestamp) = date_trunc('week', v_d::timestamp) THEN
            v_owed := true;
          END IF;
        END IF;
      END IF;
    END IF;
    IF v_owed AND v_avail < v_cap THEN
      -- Replay: the freeze comes back only if it could not have been used since. A workout day
      -- after v_d and before this week's Monday that was missed without cover would have taken it.
      -- (Days of this week are judged below, with the refunded stock.) The range is the rest of
      -- last week; that week must be readable (the guards of _streak_cloud_day), else no refund yet.
      -- A missed day that THIS call judges and can still fund (a candidate not behind the stamp) is
      -- not a blocker: the passes below charge it against the refunded stock. Blocking on it would
      -- deny the refund and then answer no_stock for the very day the freeze was owed to.
      v_blocked := false;
      IF v_d < v_monday - 1 THEN
        v_week := NULL;
        SELECT w.days INTO v_week
        FROM public.user_schedule_weeks w
        JOIN public.user_workout_plan pl ON pl.user_id = w.user_id
        WHERE w.user_id = p_uid
          AND w.week_start = v_monday - 7
          AND CASE WHEN pg_column_size(pl.weeks) <= 65536 THEN jsonb_typeof(pl.weeks) = 'array' ELSE false END
          AND pl.weeks @> jsonb_build_array(to_char(w.week_start, 'YYYY-MM-DD'))
          AND CASE WHEN pg_column_size(w.days) <= 262144 THEN jsonb_typeof(w.days) = 'object' ELSE false END;
        IF v_week IS NULL THEN
          v_blocked := true;
        ELSE
          v_x := v_d + 1;
          WHILE v_x < v_monday LOOP
            v_xtxt := to_char(v_x, 'YYYY-MM-DD');
            v_day := v_week -> ('schedule_' || v_xtxt);
            IF v_day IS NOT NULL AND jsonb_typeof(v_day) = 'object'
               AND NOT (v_xtxt = ANY (v_used))
               AND NOT (v_x = ANY (v_dates)
                        AND NOT (v_stamp IS NOT NULL AND v_stamp <= v_monday AND v_x < v_stamp))
               AND coalesce(v_day ->> 'status', '') <> 'completed'
               AND NOT EXISTS (SELECT 1 FROM public.workout_schedule_completions c
                               WHERE c.user_id = p_uid AND c.scheduled_date = v_x)
               AND NOT (coalesce(v_day ->> 'type', '') IN ('rest', 'off')
                        OR coalesce(v_day ->> 'status', '') IN ('rest', 'moved', 'dropped')) THEN
              v_blocked := true;
              EXIT;
            END IF;
            v_x := v_x + 1;
          END LOOP;
        END IF;
      END IF;
      IF NOT v_blocked THEN
        v_avail := v_avail + 1;
        v_used := v_used || ('refund:' || v_entry);
        v_refunded := v_refunded || v_entry;
      END IF;
    END IF;
  END LOOP;

  -- 5. Gap reset, once per gap date; a reset that arrives after a later credit keeps that credit.
  IF p_gap_start IS NOT NULL AND p_gap_start <= v_today AND p_gap_start >= v_today - 365
     AND (v_gap IS NULL OR v_gap < p_gap_start) THEN
    v_gap := p_gap_start;
    IF NOT (v_stamp IS NOT NULL AND v_stamp > p_gap_start) THEN
      v_avail := 0;
      v_gap_reset := true;
    END IF;
  END IF;

  -- 6. Stamp facts (parity with _calculateStreak).
  v_stamp0 := v_stamp;
  v_credit_due := coalesce(p_history_ready, true) AND (v_stamp0 IS NULL OR v_stamp0 < v_monday);
  v_horizon_on := v_stamp0 IS NOT NULL AND v_stamp0 <= v_monday;

  -- 7-9. Passes, newest first. Pass 2 runs only when a credit is due, after the credit.
  FOR v_pass IN 1..2 LOOP
    IF v_pass = 2 THEN
      EXIT WHEN NOT v_credit_due;
      -- 8. The weekly credit: +1 (never lowers a count above the cap), stamp, prune.
      v_avail := least(v_avail + 1, greatest(v_cap, v_avail));
      v_stamp := v_monday;
      v_credited := true;
      SELECT coalesce(array_agg(u.e ORDER BY u.ord), ARRAY[]::text[]) INTO v_used
      FROM unnest(v_used) WITH ORDINALITY AS u(e, ord)
      WHERE coalesce(public._streak_try_date(replace(u.e, 'refund:', '')), v_today) >= v_today - 365;
    END IF;

    v_stopped := false;
    v_stop_label := NULL;
    FOR i IN 1..v_n LOOP
      v_d := v_dates[i];
      IF v_pass = 1 THEN
        v_in_pass := (NOT v_credit_due) OR v_stamp0 IS NULL OR v_d < v_monday;
      ELSIF v_stamp0 IS NULL THEN
        v_in_pass := v_d >= v_monday AND v_verd[i] IN ('no_stock', 'beyond_break');
      ELSE
        v_in_pass := v_d >= v_monday;
      END IF;
      CONTINUE WHEN NOT v_in_pass;

      IF v_stopped THEN
        v_verd[i] := v_stop_label;
        CONTINUE;
      END IF;

      v_dtxt := to_char(v_d, 'YYYY-MM-DD');
      IF v_dtxt = ANY (v_used) THEN
        v_verd[i] := 'covered';
        CONTINUE;
      END IF;

      v_day := public._streak_cloud_day(p_uid, v_d);
      v_has_completion := EXISTS (
        SELECT 1 FROM public.workout_schedule_completions c
        WHERE c.user_id = p_uid AND c.scheduled_date = v_d
      );
      IF v_has_completion OR (v_day IS NOT NULL AND coalesce(v_day ->> 'status', '') = 'completed') THEN
        v_verd[i] := 'completed';
        CONTINUE;
      END IF;

      v_not_workout := v_day IS NOT NULL
        AND (coalesce(v_day ->> 'type', '') IN ('rest', 'off')
             OR coalesce(v_day ->> 'status', '') IN ('rest', 'moved', 'dropped'));

      IF v_newer[i] AND (v_day IS NULL OR v_not_workout) THEN
        v_verd[i] := 'unknown';
        v_stopped := true;
        v_stop_label := 'after_unknown';
      ELSIF v_not_workout THEN
        v_verd[i] := 'not_workout';
      ELSIF v_horizon_on AND v_d < v_stamp0 THEN
        v_verd[i] := 'unfundable';
        v_stopped := true;
        v_stop_label := 'beyond_break';
      ELSIF v_avail > 0 THEN
        v_avail := v_avail - 1;
        v_used := v_used || v_dtxt;
        v_spent := v_spent || v_dtxt;
        v_verd[i] := 'spent';
      ELSE
        v_verd[i] := 'no_stock';
        v_stopped := true;
        v_stop_label := 'beyond_break';
      END IF;
    END LOOP;
  END LOOP;

  -- 10. Write. The first ok call makes the row server-owned; the version moves on any change.
  v_changed := v_avail IS DISTINCT FROM v_row.streak_freezes_available
    OR v_used IS DISTINCT FROM v_row.streak_freezes_used_dates
    OR v_stamp IS DISTINCT FROM v_row.streak_freezes_last_refill
    OR v_grant IS DISTINCT FROM v_row.streak_freezes_first_pro_grant_done
    OR v_gap IS DISTINCT FROM v_row.streak_freezes_last_gap_reset
    OR NOT v_row.streak_freezes_server_owned;
  v_version := v_row.streak_progress_version;
  IF v_changed THEN
    v_version := v_version + 1;
    UPDATE public.user_progress up
       SET streak_freezes_available = v_avail,
           streak_freezes_used_dates = v_used,
           streak_freezes_last_refill = v_stamp,
           streak_freezes_first_pro_grant_done = v_grant,
           streak_freezes_last_gap_reset = v_gap,
           streak_freezes_server_owned = true,
           streak_progress_version = v_version
     WHERE up.user_id = p_uid;
  END IF;

  -- 11. Answer: one verdict per candidate (the last judgment), and the completion of each
  --     `completed` candidate (from the completions table, else from the day row).
  FOR i IN 1..v_n LOOP
    v_d := v_dates[i];
    v_dtxt := to_char(v_d, 'YYYY-MM-DD');
    v_verdicts := v_verdicts || jsonb_build_object('d', v_dtxt, 'verdict', v_verd[i]);
    IF v_verd[i] = 'completed' THEN
      v_completions := v_completions || coalesce(
        (SELECT jsonb_build_object(
                  'scheduled_date', v_dtxt,
                  'completed_at', to_char(c.completed_at AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
                  'duration_seconds', c.duration_seconds,
                  'workout_name', c.workout_name)
           FROM public.workout_schedule_completions c
          WHERE c.user_id = p_uid AND c.scheduled_date = v_d),
        (SELECT jsonb_build_object(
                  'scheduled_date', v_dtxt,
                  'completed_at', CASE WHEN jsonb_typeof(d.v -> 'completed_at_ms') = 'number'
                                        AND (d.v ->> 'completed_at_ms')::numeric BETWEEN 0 AND c_ms_max
                                       THEN to_char(to_timestamp((d.v ->> 'completed_at_ms')::numeric / 1000.0) AT TIME ZONE 'UTC',
                                                    'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') END,
                  'duration_seconds', NULL,
                  'workout_name', d.v ->> 'workout_name')
           FROM (SELECT public._streak_cloud_day(p_uid, v_d) AS v) d));
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'status', 'ok',
    'server_ist_date', to_char(v_today, 'YYYY-MM-DD'),
    'row', jsonb_build_object(
      'available', v_avail,
      'used_dates', to_jsonb(v_used),
      'last_refill', CASE WHEN v_stamp IS NULL THEN NULL ELSE to_char(v_stamp, 'YYYY-MM-DD') END,
      'grant_done', v_grant,
      'last_gap_reset', CASE WHEN v_gap IS NULL THEN NULL ELSE to_char(v_gap, 'YYYY-MM-DD') END,
      'version', v_version),
    'verdicts', v_verdicts,
    'spent_now', to_jsonb(v_spent),
    'refunded_now', to_jsonb(v_refunded),
    'credited', v_credited,
    'granted', v_granted,
    'clamped', v_clamped,
    'gap_reset', v_gap_reset,
    'completions', v_completions);
END;
$fn$;

-- Self-check: the replace kept the security mode, the search path and the grants.
DO $chk$
DECLARE
  v_oid oid := 'public._settle_streak_freezes_at(uuid,timestamptz,date,jsonb,date,boolean)'::regprocedure;
BEGIN
  IF NOT (SELECT p.prosecdef FROM pg_proc p WHERE p.oid = v_oid) THEN
    RAISE EXCEPTION 'refund replay: the function is not SECURITY DEFINER';
  END IF;
  IF (SELECT p.proconfig::text FROM pg_proc p WHERE p.oid = v_oid) IS DISTINCT FROM '{"search_path=\"\""}' THEN
    RAISE EXCEPTION 'refund replay: the search path is not empty';
  END IF;
  IF has_function_privilege('anon', v_oid, 'execute') OR has_function_privilege('authenticated', v_oid, 'execute') THEN
    RAISE EXCEPTION 'refund replay: the inner function is executable by a client role';
  END IF;
END
$chk$;

COMMIT;
