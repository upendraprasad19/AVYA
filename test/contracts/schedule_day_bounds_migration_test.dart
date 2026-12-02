// OI-538 Landing 4c: `public.schedule_day_bounds`, the box-wide first / last schedule day the app's rank completion
// rule reads (`WorkoutRepository._scheduleRowBounds`), and what the two size bounds skipped.
//
// PRESENCE ONLY. CI runs no SQL, so the behaviour (listed weeks only, the own-week lookup, the size bounds and their
// report, the cross-user legs, the caps) is proven by the local docker rehearsal `test/sql/schedule_day_bounds_local.sh`
// (cases + mutants, self-attested in the diagnose). This file pins the text that makes the function safe to expose:
// who may call it, the pinned search path, the caps, the size bounds tested before any read, and the skip report.
//
// Reviewed as the draft `test/sql/schedule_day_bounds_draft.sql`, copied byte for byte to
// `supabase/migrations/195_schedule_day_bounds.sql` when it is applied; exactly one of the two exists at any commit.
//
// Diagnose: docs/diagnoses/2026-12-01-server-on-target-and-completion-rules-4c7e1a.md
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _migration = 'supabase/migrations/195_schedule_day_bounds.sql';
const _draft = 'test/sql/schedule_day_bounds_draft.sql';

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

  test('signature and the five output columns, the skip report last', () {
    pin('lock timeout', "SET LOCAL lock_timeout = '5s';");
    pin('one argument', RegExp(r'CREATE FUNCTION public\.schedule_day_bounds\(\s*p_user_ids uuid\[\]\s*\)'));
    pin(
        'five output columns',
        RegExp(r'RETURNS TABLE \(\s*user_id uuid,\s*first_day date,\s*last_day date,\s*'
            r'skipped_weeks integer,\s*manifest_skipped boolean\s*\)'));
  });

  test('definer, stable, pinned path; the whole ACL; the self-check', () {
    pin('SECURITY DEFINER', RegExp(r'^SECURITY DEFINER$', multiLine: true));
    pin('STABLE', RegExp(r'^STABLE$', multiLine: true));
    expect(sql.contains('SECURITY INVOKER'), isFalse);
    pin("search_path = ''", RegExp(r"^SET search_path = ''$", multiLine: true));
    for (final role in ['PUBLIC', 'anon', 'authenticated']) {
      pin('REVOKE from $role', 'REVOKE ALL ON FUNCTION public.schedule_day_bounds(uuid[]) FROM $role;');
    }
    pin('GRANT to service_role', 'GRANT EXECUTE ON FUNCTION public.schedule_day_bounds(uuid[]) TO service_role;');
    pin('self-check block', 'DO \$chk\$');
    for (final m in [
      'not SECURITY DEFINER',
      'not STABLE',
      'search_path not pinned',
      'output columns changed',
      'anon or authenticated can execute',
      'service_role cannot execute',
    ]) {
      pin('self-check: $m', "RAISE EXCEPTION 'schedule_day_bounds: $m'");
    }
  });

  test('caps: a null argument and more than 100 users raise', () {
    pin('null argument', 'IF p_user_ids IS NULL THEN');
    pin('100 users', RegExp(r'cardinality\(p_user_ids\) > 100(?!\d)'));
  });

  test('listed weeks only; the size and entry bounds before any read, and reported; the own-week lookup; no key expansion', () {
    pin('only the asked users (owners and plans)', 'WHERE p.user_id = ANY (p_user_ids)');
    pin('the manifest size and entry bounds first',
        RegExp(r"AND CASE WHEN pg_column_size\(p\.weeks\) <= 65536 AND jsonb_typeof\(p\.weeks\) = 'array'\n"
            r'               THEN jsonb_array_length\(p\.weeks\) <= 260(?!\d)'));
    pin('the manifest skip is reported (size, then entries)',
        RegExp(r'CASE WHEN pg_column_size\(p\.weeks\) > 65536 THEN true\n'
            r"                WHEN jsonb_typeof\(p\.weeks\) = 'array' THEN jsonb_array_length\(p\.weeks\) > 260(?!\d)"));
    pin('week rows of the asked users only', 'AND w.user_id = ANY (p_user_ids)');
    pin('a manifest entry is a real date in the exact form, never cast unchecked',
        "CASE WHEN e.v ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}\$' AND pg_input_is_valid(e.v, 'date') THEN e.v::date END AS ws");
    pin('a string entry only', "CASE WHEN jsonb_typeof(j.x) = 'string' THEN j.x #>> '{}' END");
    pin('each entry once', 'SELECT DISTINCT pl.user_id,');
    pin('a week row by its own user and listed Monday (key lookup)',
        'JOIN public.user_schedule_weeks w ON w.user_id = l.user_id AND w.week_start = l.ws');
    expect(sql.contains('@>'), isFalse, reason: 'no scan of every owned row (B-pass seat A F1)');
    pin('the week size flag from the stored size only',
        'SELECT w.user_id, w.week_start, w.days, pg_column_size(w.days) > 262144 AS too_big');
    pin('the week size bound before any read', 'WHERE CASE WHEN wk.too_big THEN false');
    pin('the own seven days', 'CROSS JOIN generate_series(0, 6) AS g(i)');
    pin('the direct key lookup, an object day',
        "AND jsonb_typeof(wk.days -> ('schedule_' || to_char(wk.week_start + g.i, 'YYYY-MM-DD'))) = 'object'");
    pin('skipped weeks counted', RegExp(r'FROM wk\s*\n\s*WHERE wk\.too_big\s*\n\s*GROUP BY wk\.user_id'));
    pin('the answer: bounds, the count (0 when none), the manifest flag',
        'SELECT o.user_id, s.f, s.l, coalesce(k.n, 0), o.too_big');
    pin('min and max', 'SELECT h.user_id, min(h.d) AS f, max(h.d) AS l');
    expect(sql.contains('jsonb_each'), isFalse, reason: 'no key expansion');
  });
}
