# OI-674: mutation proof of supabase/migrations/207_streak_settle.sql (rule 21; reviewed as the draft test/sql/streak_settle_draft.sql).
# Each mutant is the SQL file with ONE protection broken (the match count is
# asserted), run through test/sql/streak_settle_local.sh in its own container.
# A mutant must turn the harness red. Usage (from anywhere):
#   python3 test/sql/streak_settle_mutations.py            (all, four at a time)
#   python3 test/sql/streak_settle_mutations.py m09 m13    (some)
# Known equivalent: m57 (the CHECK keeps the count at 3 or below).
# The inner function lives in TWO files since the refund replay: migration 207 (superseded copy) and the
# replay file (effective). Each mutant is made in the file that is effective for its anchor.
import subprocess, sys, os, tempfile, concurrent.futures as cf
W=os.path.abspath(os.path.join(os.path.dirname(__file__),'..','..'))
OUT=tempfile.mkdtemp(prefix='streak_settle_mut_')
import glob
src=open((glob.glob(W+'/supabase/migrations/[0-9][0-9][0-9]_streak_settle.sql') or [W+'/test/sql/streak_settle_draft.sql'])[0]).read()
# The refund replay file REPLACES the inner function, so a mutant of that function must be made in
# it (a mutant of migration 207's copy would change nothing). Target of a mutant: the replay file
# when its anchor is inside 207's inner function (or its name starts with r), else migration 207.
rsrc=open((glob.glob(W+'/supabase/migrations/[0-9][0-9][0-9]_streak_settle_refund_replay.sql') or [W+'/test/sql/streak_refund_replay_draft.sql'])[0]).read()
_i=src.index('CREATE OR REPLACE FUNCTION public._settle_streak_freezes_at('); _j=src.index('$fn$;',_i)
inner207=src[_i:_j]; outer207=src[:_i]+src[_j:]
M=[
('m01_drop_covered', "IF v_dtxt = ANY (v_used) THEN\n        v_verd[i] := 'covered';", "IF false THEN\n        v_verd[i] := 'covered';"),
('m02_drop_completion_row', "IF v_has_completion OR (v_day IS NOT NULL", "IF (v_day IS NOT NULL"),
('m03_drop_completed_status', "IF v_has_completion OR (v_day IS NOT NULL AND coalesce(v_day ->> 'status', '') = 'completed') THEN", "IF v_has_completion THEN"),
('m04_drop_unknown', "IF v_newer[i] AND (v_day IS NULL OR v_not_workout) THEN", "IF false THEN"),
('m05_drop_not_workout', "ELSIF v_not_workout THEN\n        v_verd[i] := 'not_workout';", "ELSIF false THEN\n        v_verd[i] := 'not_workout';"),
('m06_drop_unfundable', "ELSIF v_horizon_on AND v_d < v_stamp0 THEN", "ELSIF false THEN"),
('m07_credit_before_pass1', "IF v_pass = 2 THEN\n      EXIT WHEN NOT v_credit_due;", "EXIT WHEN v_pass = 2 AND NOT v_credit_due;\n    IF v_pass = 1 AND v_credit_due THEN"),
('m08_pass1_takes_all', "v_in_pass := (NOT v_credit_due) OR v_stamp0 IS NULL OR v_d < v_monday;", "v_in_pass := true;"),
('m09_no_for_update', "WHERE up.user_id = p_uid FOR UPDATE;", "WHERE up.user_id = p_uid;"),
('m10_credit_no_cap', "v_avail := least(v_avail + 1, greatest(v_cap, v_avail));", "v_avail := v_avail + 1;"),
('m11_refund_no_cap', "IF v_owed AND v_avail < v_cap THEN", "IF v_owed THEN"),
('m12_marker_when_unpaid', [("IF v_owed AND v_avail < v_cap THEN", "IF v_owed THEN"), ("      IF NOT v_blocked THEN\n        v_avail := v_avail + 1;", "      IF NOT v_blocked THEN\n        IF v_avail < v_cap THEN v_avail := v_avail + 1; END IF;")], None),
('m13_no_marker_test', "CONTINUE WHEN ('refund:' || v_entry) = ANY (v_used);", ""),
('m14_wide_completion_window', "interval '6 hours') AT TIME ZONE c_tz)", "interval '30 hours') AT TIME ZONE c_tz)"),
('m15_no_window_lower_bound', "AND c.completed_at >= (v_d::timestamp AT TIME ZONE c_tz)\n", "\n"),
('m16_no_clock_check', "IF p_client_ist_date IS DISTINCT FROM v_today THEN", "IF false THEN"),
('m17_clamp_unconditional', "IF NOT v_pro AND v_avail > 1 AND NOT EXISTS (", "IF NOT v_pro AND v_avail > 1 AND NOT false AND NOT EXISTS (\n    SELECT 1 WHERE false) OR false AND EXISTS ("),
('m18_split_without_credit', "v_in_pass := (NOT v_credit_due) OR v_stamp0 IS NULL OR v_d < v_monday;", "v_in_pass := v_stamp0 IS NULL OR v_d < v_monday;"),
('m19_no_manifest', "    AND pl.weeks @> jsonb_build_array(to_char(w.week_start, 'YYYY-MM-DD'))\n", ""),
('m20_no_evidence_is_not_workout', "v_not_workout := v_day IS NOT NULL\n        AND (", "v_not_workout := v_day IS NULL\n        OR ("),
('m21_credit_lowers_to_cap', "v_avail := least(v_avail + 1, greatest(v_cap, v_avail));", "v_avail := least(v_avail + 1, v_cap);"),
('m22_refund_today', "CONTINUE WHEN v_d IS NULL OR v_d >= v_today;", "CONTINUE WHEN v_d IS NULL;"),
('m23_candidate_today', "AND x.d >= v_today - 365 AND x.d < v_today", "AND x.d >= v_today - 365 AND x.d <= v_today"),
('m24_newer_always_unknown', "IF v_newer[i] AND (v_day IS NULL OR v_not_workout) THEN", "IF v_newer[i] THEN"),
('m25_skip_pass2_after_stop', "    v_stopped := false;\n    v_stop_label := NULL;", "    EXIT WHEN v_stopped;\n    v_stopped := false;\n    v_stop_label := NULL;"),
('m26_refund_unstamped_rest', "           AND jsonb_typeof(v_day -> 'arranged_at_ms') = 'number' THEN\n          v_ms := (v_day ->> 'arranged_at_ms')::numeric;", "           THEN\n          v_ms := coalesce(CASE WHEN jsonb_typeof(v_day -> 'arranged_at_ms') = 'number' THEN (v_day ->> 'arranged_at_ms')::numeric END, 0);"),
('m27_gap_no_date_compare', "     AND (v_gap IS NULL OR v_gap < p_gap_start) THEN", "     THEN"),
('m28_gap_zero_despite_credit', "IF NOT (v_stamp IS NOT NULL AND v_stamp > p_gap_start) THEN", "IF true THEN"),
('m29_old_rpc_no_owned_branch', "     AND EXISTS (SELECT 1 FROM public.user_progress up\n                 WHERE up.user_id = p_user_id AND up.streak_freezes_server_owned) THEN", "     THEN"),
('m30_old_rpc_no_enabled_branch', "IF EXISTS (SELECT 1 FROM public.streak_settle_config c WHERE c.id AND c.enabled)\n     AND EXISTS", "IF EXISTS"),
('m31_old_rpc_no_guard', "  IF EXISTS (SELECT 1 FROM public.streak_settle_config c WHERE c.id AND c.enabled)\n     AND EXISTS (SELECT 1 FROM public.user_progress up\n                 WHERE up.user_id = p_user_id AND up.streak_freezes_server_owned) THEN\n    RETURN NULL;\n  END IF;", ""),
('m32_arranged_day_end_late', "IF to_timestamp(v_ms / 1000.0) < ((v_d + 1)::timestamp AT TIME ZONE c_tz) THEN", "IF to_timestamp(v_ms / 1000.0) <= ((v_d + 1)::timestamp AT TIME ZONE c_tz) THEN"),
('m33_arranged_any_time', "IF to_timestamp(v_ms / 1000.0) < ((v_d + 1)::timestamp AT TIME ZONE c_tz) THEN", "IF true THEN"),
('m34_rescue_any_week', "IF NOT v_owed AND v_d >= v_monday AND coalesce(v_day ->> 'type', '') = 'rest'", "IF NOT v_owed AND coalesce(v_day ->> 'type', '') = 'rest'"),
('m35_rescue_any_target', "IF v_into IS NOT NULL AND v_into > v_d\n             AND date_trunc('week', v_into::timestamp) = date_trunc('week', v_d::timestamp) THEN", "IF v_into IS NOT NULL THEN"),
('m36_rescue_other_week', "IF v_into IS NOT NULL AND v_into > v_d\n             AND date_trunc('week', v_into::timestamp) = date_trunc('week', v_d::timestamp) THEN", "IF v_into IS NOT NULL AND v_into > v_d THEN"),
('m37_rescue_non_rest', "IF NOT v_owed AND v_d >= v_monday AND coalesce(v_day ->> 'type', '') = 'rest'", "IF NOT v_owed AND v_d >= v_monday"),
('m38_moved_refund_workout_row', "IF (coalesce(v_day ->> 'type', '') IN ('rest', 'off')\n            OR coalesce(v_day ->> 'status', '') IN ('moved', 'dropped'))\n           AND", "IF true\n           AND"),
('m39_clamp_ignores_created_at', "           OR s.created_at > p_now - interval '72 hours')", "           )"),
('m40_clamp_ignores_end_date', "AND ((s.status IN ('active', 'expired') AND s.end_date > p_now - interval '72 hours')\n           OR s.created_at > p_now - interval '72 hours')", "AND (s.created_at > p_now - interval '72 hours')"),
('m41_no_prune', "WHERE coalesce(public._streak_try_date(replace(u.e, 'refund:', '')), v_today) >= v_today - 365;", ";"),
('m42_pro_ignores_end_date', "WHERE s.user_id = p_uid AND s.status = 'active' AND s.end_date > p_now", "WHERE s.user_id = p_uid AND s.status = 'active'"),
('m43_pro_ignores_status', "WHERE s.user_id = p_uid AND s.status = 'active' AND s.end_date > p_now", "WHERE s.user_id = p_uid AND s.end_date > p_now"),
('m44_grant_every_call', "IF v_pro AND NOT v_grant THEN", "IF v_pro THEN"),
('m45_no_uid_check', "IF p_uid IS NULL THEN", "IF false THEN"),
('m46_no_365_floor', "WHERE x.d IS NOT NULL AND x.d >= v_today - 365 AND x.d < v_today", "WHERE x.d IS NOT NULL AND x.d < v_today"),
('m47_no_60_cap', "IF jsonb_array_length(p_candidates) > 60 THEN", "IF false THEN"),
('m48_dup_newer_loses', "SELECT x.d, bool_or(x.ln) AS ln", "SELECT x.d, bool_and(x.ln) AS ln"),
('m49_spend_without_stock', "ELSIF v_avail > 0 THEN", "ELSIF true THEN"),
('m50_null_stamp_pass2_all', "v_in_pass := v_d >= v_monday AND v_verd[i] IN ('no_stock', 'beyond_break');", "v_in_pass := false;"),
('m51_disabled_ignored', "IF NOT coalesce(v_enabled, false) THEN", "IF false THEN"),
('m52_no_oversize_bound', "CASE WHEN pg_column_size(w.days) <= 262144 THEN jsonb_typeof(w.days) = 'object' ELSE false END", "jsonb_typeof(w.days) = 'object'"),
('m53_day_value_any_type', "WHEN jsonb_typeof(w.days -> ('schedule_' || to_char(p_day, 'YYYY-MM-DD'))) = 'object'", "WHEN true"),
('m54_wrapper_granted_to_anon', "REVOKE ALL ON FUNCTION public.settle_streak_freezes(date, jsonb, date, boolean) FROM PUBLIC, anon;", ""),
('m55_inner_callable', "REVOKE ALL ON FUNCTION public._settle_streak_freezes_at(uuid, timestamptz, date, jsonb, date, boolean) FROM PUBLIC, anon, authenticated;", ""),
('m56_never_owned', "           streak_freezes_server_owned = true,\n", ""),
('m57_grant_sets_3_flat', "v_avail := greatest(v_avail, 3);", "v_avail := 3 - 0 * v_avail;"),
('m58_horizon_on_future_stamp', "v_horizon_on := v_stamp0 IS NOT NULL AND v_stamp0 <= v_monday;", "v_horizon_on := v_stamp0 IS NOT NULL;"),
('m59_credit_on_future_stamp', "v_credit_due := coalesce(p_history_ready, true) AND (v_stamp0 IS NULL OR v_stamp0 < v_monday);", "v_credit_due := coalesce(p_history_ready, true) AND (v_stamp0 IS NULL OR v_stamp0 <> v_monday);"),
('m60_wrapper_trusts_client_uid', "SELECT public._settle_streak_freezes_at(auth.uid(), now(),", "SELECT public._settle_streak_freezes_at(coalesce(auth.uid(), gen_random_uuid()), now(),"),
# Code review of PR 501: the range bounds, the clamp statuses, the write test per column, the boundaries.
 ('m61_ms_site1',"IF v_ms >= 0 AND v_ms <= c_ms_max THEN","IF true THEN"),
 ('m62_ms_site2',"AND (d.v ->> 'completed_at_ms')::numeric BETWEEN 0 AND c_ms_max\n",""),
 ('m63_ms_site2_always_null',"BETWEEN 0 AND c_ms_max","BETWEEN 0 AND 1"),
 ('m64_clamp_status',"(s.status IN ('active', 'expired') AND s.end_date > p_now - interval '72 hours')","(s.end_date > p_now - interval '72 hours')"),
 ('m65_clamp_active_only',"s.status IN ('active', 'expired') AND s.end_date","s.status IN ('expired') AND s.end_date"),
 ('m66_changed_used',"    OR v_used IS DISTINCT FROM v_row.streak_freezes_used_dates\n",""),
 ('m67_changed_stamp',"    OR v_stamp IS DISTINCT FROM v_row.streak_freezes_last_refill\n",""),
 ('m68_changed_grant',"    OR v_grant IS DISTINCT FROM v_row.streak_freezes_first_pro_grant_done\n",""),
 ('m69_changed_gap',"    OR v_gap IS DISTINCT FROM v_row.streak_freezes_last_gap_reset\n",""),
 ('m70_floor_364',"x.d >= v_today - 365","x.d >= v_today - 364"),
 ('m71_newer_string',"coalesce(e.value -> 'local_newer' = 'true'::jsonb, false)","coalesce(e.value ->> 'local_newer' = 'true', false)"),
 ('m72_gap_stamp_ge',"IF NOT (v_stamp IS NOT NULL AND v_stamp > p_gap_start) THEN","IF NOT (v_stamp IS NOT NULL AND v_stamp >= p_gap_start) THEN"),
 ('m73_refund_no_off',"IN ('rest', 'off')\n            OR","IN ('rest')\n            OR"),
 ('m74_refund_no_dropped',"IN ('moved', 'dropped'))\n           AND jsonb_typeof","IN ('moved'))\n           AND jsonb_typeof"),
 ('m75_refund_order',"WHERE u.e NOT LIKE 'refund:%' ORDER BY u.e\n","WHERE u.e NOT LIKE 'refund:%' ORDER BY u.e DESC\n"),
 ('m76_gap_today_lt',"p_gap_start <= v_today AND","p_gap_start < v_today AND"),
 ('m77_gap_364',"p_gap_start >= v_today - 365","p_gap_start >= v_today - 364"),
 ('m78_pass2_label',"v_verd[i] IN ('no_stock', 'beyond_break')","v_verd[i] IN ('no_stock')"),
# Delta review of the fix round: a device whose history is not ready.
 ('m79_unready_still_credits', "v_credit_due := coalesce(p_history_ready, true) AND (", "v_credit_due := ("),
 ('m80_unready_still_judges', "  IF NOT coalesce(p_history_ready, true) THEN\n    v_dates := ARRAY[]::date[];", "  IF false THEN\n    v_dates := ARRAY[]::date[];"),
 ('m81_wrapper_drops_ready', "p_client_ist_date, p_candidates, p_gap_start, p_history_ready)\n$fn$;", "p_client_ist_date, p_candidates, p_gap_start, true)\n$fn$;"),
 ('m82_null_ready_is_unready', "  IF NOT coalesce(p_history_ready, true) THEN\n    v_dates", "  IF NOT coalesce(p_history_ready, false) THEN\n    v_dates"),
# The refund replay (plan docs/plans/streak-freeze-refund-replay.md): the age bound, the replay, its evidence.
 ('r01_no_age_bound', "    CONTINUE WHEN v_d < v_monday - 7;\n", ""),
 ('r02_age_6', "CONTINUE WHEN v_d < v_monday - 7;", "CONTINUE WHEN v_d < v_monday - 6;"),
 ('r03_age_8', "CONTINUE WHEN v_d < v_monday - 7;", "CONTINUE WHEN v_d < v_monday - 8;"),
 ('r04_age_inverted', "CONTINUE WHEN v_d < v_monday - 7;", "CONTINUE WHEN v_d >= v_monday - 7;"),
 ('r05_no_replay', "IF v_d < v_monday - 1 THEN\n        v_week := NULL;", "IF false THEN\n        v_week := NULL;"),
 ('r06_unreadable_week_pays', "IF v_week IS NULL THEN\n          v_blocked := true;", "IF v_week IS NULL THEN\n          v_blocked := false;"),
 ('r07_no_manifest', "          AND pl.weeks @> jsonb_build_array(to_char(w.week_start, 'YYYY-MM-DD'))\n", ""),
 ('r09_no_days_object_guard', "          AND CASE WHEN pg_column_size(w.days) <= 262144 THEN jsonb_typeof(w.days) = 'object' ELSE false END;", ";"),
 ('r10_range_starts_late', "v_x := v_d + 1;", "v_x := v_d + 2;"),
 ('r11_range_ends_early', "WHILE v_x < v_monday LOOP", "WHILE v_x < v_monday - 1 LOOP"),
 ('r12_cover_ignored', "               AND NOT (v_xtxt = ANY (v_used))\n", ""),
 ('r13_completed_status_ignored', "               AND coalesce(v_day ->> 'status', '') <> 'completed'\n", ""),
 ('r14_completion_row_ignored', "               AND NOT EXISTS (SELECT 1 FROM public.workout_schedule_completions c\n                               WHERE c.user_id = p_uid AND c.scheduled_date = v_x)\n", ""),
 ('r15_off_is_a_miss', "AND NOT (coalesce(v_day ->> 'type', '') IN ('rest', 'off')\n                        OR", "AND NOT (coalesce(v_day ->> 'type', '') IN ('rest')\n                        OR"),
 ('r16_rest_type_is_a_miss', "AND NOT (coalesce(v_day ->> 'type', '') IN ('rest', 'off')\n                        OR", "AND NOT (coalesce(v_day ->> 'type', '') IN ('off')\n                        OR"),
 ('r17_moved_is_a_miss', "IN ('rest', 'moved', 'dropped')) THEN\n              v_blocked := true;", "IN ('rest', 'dropped')) THEN\n              v_blocked := true;"),
 ('r18_dropped_is_a_miss', "IN ('rest', 'moved', 'dropped')) THEN\n              v_blocked := true;", "IN ('rest', 'moved')) THEN\n              v_blocked := true;"),
 ('r19_status_rest_is_a_miss', "IN ('rest', 'moved', 'dropped')) THEN\n              v_blocked := true;", "IN ('moved', 'dropped')) THEN\n              v_blocked := true;"),
 ('r20_non_object_day_is_a_miss', "IF v_day IS NOT NULL AND jsonb_typeof(v_day) = 'object'\n", "IF v_day IS NOT NULL\n"),
 ('r21_sunday_needs_a_week', "IF v_d < v_monday - 1 THEN\n        v_week := NULL;", "IF v_d < v_monday THEN\n        v_week := NULL;"),
 ('r22_wrong_week', "AND w.week_start = v_monday - 7\n", "AND w.week_start = v_monday\n"),
 ('r23_marker_on_denied', "      IF NOT v_blocked THEN\n        v_avail := v_avail + 1;", "      IF v_blocked THEN v_used := v_used || ('refund:' || v_entry); END IF;\n      IF NOT v_blocked THEN\n        v_avail := v_avail + 1;"),
 # Code review of PR 508.
 ('r25_candidate_never_unblocks', "               AND NOT (v_x = ANY (v_dates)\n                        AND NOT (v_stamp IS NOT NULL AND v_stamp <= v_monday AND v_x < v_stamp))\n", ""),
 ('r26_any_candidate_unblocks', "AND NOT (v_stamp IS NOT NULL AND v_stamp <= v_monday AND v_x < v_stamp))", "AND true)"),
 ('r27_unfundable_edge', "AND v_x < v_stamp))", "AND v_x > v_stamp))"),
 ('r28_saturday_skips_replay', "IF v_d < v_monday - 1 THEN\n        v_week := NULL;", "IF v_d < v_monday - 2 THEN\n        v_week := NULL;"),
 ('r29_days_size_bound', "AND CASE WHEN pg_column_size(w.days) <= 262144 THEN jsonb_typeof(w.days) = 'object' ELSE false END;\n        IF v_week IS NULL", "AND CASE WHEN pg_column_size(w.days) <= 262144000 THEN jsonb_typeof(w.days) = 'object' ELSE false END;\n        IF v_week IS NULL"),
 ('r30_manifest_size_bound', "          AND CASE WHEN pg_column_size(pl.weeks) <= 65536 THEN jsonb_typeof(pl.weeks) = 'array' ELSE false END\n          AND pl.weeks @> jsonb_build_array(to_char(w.week_start, 'YYYY-MM-DD'))\n          AND CASE", "          AND CASE WHEN pg_column_size(pl.weeks) <= 65536000 THEN jsonb_typeof(pl.weeks) = 'array' ELSE false END\n          AND pl.weeks @> jsonb_build_array(to_char(w.week_start, 'YYYY-MM-DD'))\n          AND CASE"),
 ('r31_any_older_week', "AND w.week_start = v_monday - 7\n", "AND w.week_start >= v_monday - 14\n"),
 ('r32_cap_raised_in_refund', "    IF v_owed AND v_avail < v_cap THEN\n", "    IF v_owed AND v_avail < v_cap THEN\n      v_cap := 3;\n"),
 ('r33_foreign_completion_covers', "               AND NOT EXISTS (SELECT 1 FROM public.workout_schedule_completions c\n                               WHERE c.user_id = p_uid AND c.scheduled_date = v_x)", "               AND NOT EXISTS (SELECT 1 FROM public.workout_schedule_completions c\n                               WHERE c.scheduled_date = v_x)"),
 ('r34_on_the_stamp_is_behind', "AND v_x < v_stamp))", "AND v_x <= v_stamp))"),
 ('r35_future_stamp_sets_a_horizon', "AND NOT (v_stamp IS NOT NULL AND v_stamp <= v_monday AND v_x < v_stamp))", "AND NOT (v_stamp IS NOT NULL AND v_x < v_stamp))"),
 ('r24_blocked_never_pays_reset', "          v_blocked := true;\n        ELSE", "          v_blocked := true;\n          v_cap := 0;\n        ELSE"),
]
only=sys.argv[1:]
def one(m):
    name,a,b=m
    pairs=a if isinstance(a,list) else [(a,b)]
    in_inner=name.startswith('r') or all(inner207.count(x)==1 or rsrc.count(x)==1 and outer207.count(x)==0 for x,_ in pairs)
    base=rsrc if in_inner else src
    if not in_inner and any(outer207.count(x)!=1 for x,_ in pairs):
        return (name,'NOT-APPLIED outside count=%s'%[outer207.count(x) for x,_ in pairs],'')
    if any(base.count(x)!=1 for x,_ in pairs):
        return (name,'NOT-APPLIED count=%s in %s'%([base.count(x) for x,_ in pairs],'replay' if in_inner else '207'),'')
    out=base
    for x,y in pairs: out=out.replace(x,y)
    f=os.path.join(OUT,'%s.sql'%name)
    open(f,'w').write(out)
    env=dict(os.environ,STREAK_SETTLE_CONTAINER='oi674-mut-'+name.split('_')[0])
    env['RSQL' if in_inner else 'FSQL']=os.path.abspath(f)
    r=subprocess.run(['bash',W+'/test/sql/streak_settle_local.sh'],env=env,capture_output=True,text=True)
    fails=[l[5:].split(' ')[0] for l in r.stdout.splitlines() if l.startswith('FAIL ')]
    tail='' if fails else (r.stdout.strip().splitlines() or ['(no output)'])[-1][:120]
    # A 207 mutant that leaves the inner function client-callable is stopped by the replay file's own
    # self-check (it raises, so the file does not apply): that is a kill, reported as such.
    if not fails and r.returncode==2 and 'the refund replay file failed to apply' in tail and 'executable by a client role' in (r.stdout+r.stderr):
        return (name+' [207]','KILLED-AT-APPLY by the replay self-check',tail)
    return (name+(' [replay]' if in_inner else ' [207]'),'rc=%d red=%d'%(r.returncode,len(fails)),' '.join(fails) or tail)
ms=[m for m in M if not only or m[0].split('_')[0] in only]
with cf.ThreadPoolExecutor(4) as ex:
    for res in ex.map(one,ms): print(*res,sep=' | ',flush=True)
