// OI-538 Landing 4d-i: `public.compute_coach_signals_for_user` loses the old plateau score (flat body weight + calories
// over target; founder ruling (g): the one plateau definition is the app's e1RM scan), its day windows become IST dates,
// and every stored `coach_memory.plateau_risk_score` is cleared.
//
// PRESENCE ONLY. CI runs no SQL, so the behaviour (the new function against the old live body on a seeded matrix, the IST
// window edges, the score reset, the ACL) is proven by the local docker rehearsal
// `test/sql/coach_signals_no_plateau_local.sh` (cases + mutants, self-attested in the diagnose). This file pins the text
// the rehearsal cannot tell apart from its equivalent mutants (the restated revokes, `count(id)`) and the shape the
// callers rely on.
//
// Reviewed as the draft `test/sql/coach_signals_no_plateau_draft.sql`, copied byte for byte to
// `supabase/migrations/197_coach_signals_no_plateau.sql` when it is applied; exactly one of the two exists at any commit.
//
// Diagnose: docs/diagnoses/2026-12-02-coach-signals-no-plateau-65d0a1.md
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _migration = 'supabase/migrations/197_coach_signals_no_plateau.sql';
const _draft = 'test/sql/coach_signals_no_plateau_draft.sql';
const _fn = 'public.compute_coach_signals_for_user(uuid)';

/// Comments out, so a pin can only match code.
String _code(String path) => File(path)
    .readAsStringSync()
    .split('\n')
    .map((l) => l.replaceFirst(RegExp(r'--.*$'), ''))
    .join('\n');

void main() {
  late String sql;
  setUpAll(() {
    final m = File(_migration).existsSync();
    final d = File(_draft).existsSync();
    expect(m != d, isTrue,
        reason: 'exactly one of $_migration and $_draft exists (the draft is '
            'deleted in the commit that adds the applied migration)');
    sql = _code(m ? _migration : _draft);
  });

  void pin(String what, Pattern p) => expect(sql.contains(p), isTrue, reason: what);
  void absent(String what, Pattern p) => expect(sql.contains(p), isFalse, reason: what);

  test('the return shape is unchanged; the plateau column is NULL on both returns', () {
    pin(
        'three output columns',
        RegExp(r'returns table\(dropout_risk_score real, plateau_risk_score real, '
            r'pro_upgrade_probability real\)'));
    pin('missing-user return', 'return query select 0::real, null::real, 0::real;');
    pin('normal return', 'return query select v_dropout, null::real, v_upgrade;');
    expect(RegExp(r'return query select').allMatches(sql).length, 2, reason: 'exactly two returns');
  });

  test('the old plateau inputs are gone', () {
    for (final gone in [
      'v_plateau',
      'v_weight_unchanged',
      'v_calorie_surplus',
      'v_daily_calorie_target',
      'v_avg_calories_10d',
      'nutrition_logs',
      'daily_calories',
    ]) {
      absent('$gone is not read', gone);
    }
  });

  test('day windows are IST dates; no UTC day window is left', () {
    pin('v_today in IST', "v_today               date := (now() at time zone 'Asia/Kolkata')::date;");
    absent('no interval day window cast to a date', RegExp(r"interval '[0-9]+ days'\)::date"));
    absent('no UTC weigh-in cast', 'date::timestamptz');
    pin('weigh-in days are IST days; a weigh-in after today is left out (seat A F7, hermes HA F6)',
        'select (v_today - max(date) filter (where date <= v_today))::numeric');
    for (final w in ['and date >= v_today - 35', 'and date <  v_today - 7;']) {
      pin('window $w', w);
    }
    // Seat A F4: one substring matched both the workout and the sleep window; each is pinned with its table.
    pin('workout 7-day window',
        RegExp(r'from public\.workout_logs\s+where user_id = p_user_id\s+and date >= v_today - 7;'));
    pin('sleep 7-day window',
        RegExp(r'from public\.sleep_logs\s+where user_id = p_user_id\s+and date >= v_today - 7;'));
    expect('and date >= v_today - 7;'.allMatches(sql).length, 2,
        reason: 'exactly the workout and the sleep window');
  });

  test('count(id) on ai_coach_interactions (check_usage_counter_source.dart)', () {
    pin('count(id)', 'select count(id)::numeric / 7.0');
    absent('no count(*) over ai_coach_interactions',
        RegExp(r'count\(\*\)[^;]{0,200}ai_coach_interactions'));
  });

  test('definer, pinned path, the whole ACL, the score reset, the self-check', () {
    pin('SECURITY DEFINER', RegExp(r'^ security definer$', multiLine: true));
    absent('not INVOKER', RegExp('security invoker', caseSensitive: false));
    pin('search_path', RegExp(r"^ set search_path to 'public'$", multiLine: true));
    for (final role in ['PUBLIC', 'anon', 'authenticated']) {
      pin('REVOKE from $role', 'REVOKE ALL ON FUNCTION $_fn FROM $role;');
    }
    pin('GRANT to service_role', 'GRANT EXECUTE ON FUNCTION $_fn TO service_role;');
    pin('score reset', RegExp(r'UPDATE public\.coach_memory\s+SET plateau_risk_score = NULL\s+WHERE plateau_risk_score IS NOT NULL;'));
    pin('lock timeout', "SET LOCAL lock_timeout = '5s';");
    pin('statement timeout (seat A F5)', "SET LOCAL statement_timeout = '60s';");
    pin('the dropout score is floored at 0 (hermes HD F5)', 'v_dropout := greatest(0, coalesce(v_dropout, 0))::real;');
    pin('self-check block', r'DO $chk$');
    for (final m in [
      'not SECURITY DEFINER',
      'proconfig is not exactly search_path=public',
      "IS DISTINCT FROM ARRAY['search_path=public']",
      'ACL changed',
      "IS DISTINCT FROM '{postgres=X/postgres,service_role=X/postgres}'",
      'IF NOT FOUND OR v_r.plateau_risk_score IS NOT NULL OR v_r.dropout_risk_score IS DISTINCT FROM 0',
      'output columns changed',
      'anon or authenticated can execute',
      'service_role cannot execute',
      'the missing-user return changed',
      'the missing-user return is not one row',
      'a stored plateau score is left',
    ]) {
      pin('self-check: $m', m);
    }
  });
}
