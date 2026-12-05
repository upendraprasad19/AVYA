// OI-538 Landing 4a: `public.schedule_day_rows`, the one server reader of the app's schedule.
//
// PRESENCE ONLY. CI runs no SQL, so the function's behaviour (listed weeks, the key filter, impossible dates, paging
// order, the caps) is proven by the local docker rehearsals: `test/sql/schedule_day_rows_local.sh` (migration 194,
// cases C1-C15, mutants M1-M21) and `test/sql/schedule_day_rows_v2_local.sh` (the re-created function: 194's cases
// C1-C15 again plus V1-V6, mutants W1-W25 less the two equivalent ones), self-attested in the diagnose. This file pins
// the text that makes the function safe to expose and safe to page: who may call it, the pinned search path, the
// caps, the size bounds and the ordering.
//
// Migration 194 is APPLIED (2026-12-01; its file is never edited, and its header still says DRAFT: recorded in the
// diagnose). Hermes folds H-2a / H-3 re-create the function (a new return column, a direct key lookup, two size
// bounds): reviewed as a draft under test/sql/, copied byte for byte to `supabase/migrations/196_schedule_day_rows_v2.sql`
// and APPLIED 2026-12-02 (the draft was deleted in the same commit). The live function is 196's.
//
// Diagnose: docs/diagnoses/2026-12-01-server-pushes-follow-the-week-strip-85e99f.md
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _migration = 'supabase/migrations/194_schedule_day_rows.sql';
const _v2Migration = 'supabase/migrations/196_schedule_day_rows_v2.sql';

/// Comments out, so a pin can only match code.
String _code(String path) => File(path)
    .readAsStringSync()
    .split('\n')
    .map((l) => l.replaceFirst(RegExp(r'--.*$'), ''))
    .join('\n');

void main() {
  late String sql;
  late String v2;
  setUpAll(() {
    expect(File(_migration).existsSync(), isTrue, reason: '194 is applied');
    expect(File(_v2Migration).existsSync(), isTrue, reason: '196 is applied');
    sql = _code(_migration);
    v2 = _code(_v2Migration);
  });

  void pin(String what, Pattern p) =>
      expect(sql.contains(p), isTrue, reason: what);

  test('signature: users, IST span and the page arguments', () {
    pin(
        'the five arguments',
        RegExp(r'CREATE OR REPLACE FUNCTION public\.schedule_day_rows\(\s*'
            r'p_user_ids uuid\[\],\s*p_from date,\s*p_to date,\s*'
            r'p_offset integer,\s*p_limit integer\s*\)'));
  });

  test('definer with a pinned empty search path; service_role only', () {
    // Anchored to its own line: the self-check's RAISE message also contains the words (4a B-pass seat A F1).
    pin('SECURITY DEFINER', RegExp(r'^SECURITY DEFINER$', multiLine: true));
    expect(sql.contains('SECURITY INVOKER'), isFalse, reason: 'never invoker');
    pin("search_path = ''", RegExp(r"SET search_path = ''"));
    for (final role in ['PUBLIC', 'anon', 'authenticated']) {
      pin(
          'REVOKE from $role',
          'REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid[], date, date, '
              'integer, integer) FROM $role;');
    }
    pin(
        'GRANT to service_role',
        'GRANT EXECUTE ON FUNCTION public.schedule_day_rows(uuid[], date, date, '
            'integer, integer) TO service_role;');
  });

  test('caps: 100 users, 70 days, 1000-row pages; a bad page raises', () {
    // `(?!\d)`: `> 100` must not also match `> 1000` (4a B-pass seat A F1).
    pin('100 users', RegExp(r'cardinality\(p_user_ids\) > 100(?!\d)'));
    pin('70 days', RegExp(r'p_to < p_from OR p_to - p_from > 69(?!\d)'));
    pin('bad page', RegExp(r'p_offset < 0 OR p_limit < 1(?!\d)'));
    pin('null arguments raise',
        'IF p_user_ids IS NULL OR p_from IS NULL OR p_to IS NULL OR p_offset IS NULL OR p_limit IS NULL THEN');
    pin('page cap', RegExp(r'LIMIT least\(p_limit, 1000\)'));
    pin('offset', RegExp(r'OFFSET p_offset'));
  });

  test('listed weeks only; date keys only; a key read from its own week', () {
    pin('manifest lists the week',
        RegExp(r"pl\.weeks @> jsonb_build_array\(to_char\(w\.week_start, 'YYYY-MM-DD'\)\)"));
    pin('key regex',
        r"e.key ~ '^schedule_[0-9]{4}-[0-9]{2}-[0-9]{2}$'");
    pin('own week', RegExp(r'va\.dt >= va\.week_start AND va\.dt < va\.week_start \+ 7'));
    pin('total paging order, the later week last',
        RegExp(r'ORDER BY va\.user_id, va\.dt, va\.week_start\s*\n'));
    pin('a listed Monday is inside the span', RegExp(r'AND w\.week_start <= p_to\n'));
    pin('day 00 is not a day', RegExp(r'AND kv\.d >= 1\n'));
    pin('guards materialized', RegExp(r'kv AS MATERIALIZED'));
    pin('guards materialized', RegExp(r'valid AS MATERIALIZED'));
  });

  group('the re-created function (hermes folds H-2a / H-3)', () {
    void pin2(String what, Pattern p) =>
        expect(v2.contains(p), isTrue, reason: what);

    test('DROP + CREATE with the same five arguments; the return gains template_id', () {
      pin2('lock timeout', "SET LOCAL lock_timeout = '5s';");
      pin2('drops the 194 function',
          'DROP FUNCTION IF EXISTS public.schedule_day_rows(uuid[], date, date, integer, integer);');
      pin2(
          'the five arguments',
          RegExp(r'CREATE FUNCTION public\.schedule_day_rows\(\s*'
              r'p_user_ids uuid\[\],\s*p_from date,\s*p_to date,\s*'
              r'p_offset integer,\s*p_limit integer\s*\)'));
      pin2(
          'eight output columns, template_id last',
          RegExp(r'RETURNS TABLE \(\s*user_id uuid,\s*day date,\s*type text,\s*status text,\s*'
              r'completed_at text,\s*reason text,\s*workout_name text,\s*template_id text\s*\)'));
    });

    test('definer, stable, pinned path; the whole ACL restated; the self-check', () {
      pin2('SECURITY DEFINER', RegExp(r'^SECURITY DEFINER$', multiLine: true));
      pin2('STABLE', RegExp(r'^STABLE$', multiLine: true));
      expect(v2.contains('SECURITY INVOKER'), isFalse);
      pin2("search_path = ''", RegExp(r"^SET search_path = ''$", multiLine: true));
      for (final role in ['PUBLIC', 'anon', 'authenticated']) {
        pin2(
            'REVOKE from $role',
            'REVOKE ALL ON FUNCTION public.schedule_day_rows(uuid[], date, date, '
                'integer, integer) FROM $role;');
      }
      pin2(
          'GRANT to service_role',
          'GRANT EXECUTE ON FUNCTION public.schedule_day_rows(uuid[], date, date, '
              'integer, integer) TO service_role;');
      pin2('self-check block', 'DO \$chk\$');
      pin2('self-check: definer', "RAISE EXCEPTION 'schedule_day_rows: not SECURITY DEFINER'");
      pin2('self-check: stable', "RAISE EXCEPTION 'schedule_day_rows: not STABLE'");
      pin2('self-check: path', "RAISE EXCEPTION 'schedule_day_rows: search_path not pinned'");
      pin2('self-check: columns', "RAISE EXCEPTION 'schedule_day_rows: output columns changed'");
      pin2('self-check: anon / authenticated',
          "RAISE EXCEPTION 'schedule_day_rows: anon or authenticated can execute'");
      pin2('self-check: service_role', "RAISE EXCEPTION 'schedule_day_rows: service_role cannot execute'");
    });

    test('the same caps and arguments checks as 194', () {
      pin2('100 users', RegExp(r'cardinality\(p_user_ids\) > 100(?!\d)'));
      pin2('70 days', RegExp(r'p_to < p_from OR p_to - p_from > 69(?!\d)'));
      pin2('bad page', RegExp(r'p_offset < 0 OR p_limit < 1(?!\d)'));
      pin2('null arguments raise',
          'IF p_user_ids IS NULL OR p_from IS NULL OR p_to IS NULL OR p_offset IS NULL OR p_limit IS NULL THEN');
      pin2('page cap', RegExp(r'LIMIT least\(p_limit, 1000\);'));
      pin2('offset', RegExp(r'OFFSET p_offset\n'));
    });

    test('listed weeks only; both size bounds; a direct key lookup per day of the own week; no key expansion', () {
      pin2('only the asked users', 'WHERE p.user_id = ANY (p_user_ids)');
      // Hermes delta seat B F1: the stored-size bound is tested BEFORE jsonb_typeof reads (and decompresses) the value.
      pin2('the manifest size bound first (FR2-F1)',
          "AND CASE WHEN pg_column_size(p.weeks) <= 65536 THEN jsonb_typeof(p.weeks) = 'array' ELSE false END");
      // Seat B F2: two legs keep another user's week rows out: the join and a redundant filter of its own.
      pin2('week rows of the asked users only', 'WHERE w.user_id = ANY (p_user_ids)');
      pin2('a week row joins its own user\'s plan', 'JOIN plans pl ON pl.user_id = w.user_id');
      pin2('manifest lists the week',
          RegExp(r"AND pl\.weeks @> jsonb_build_array\(to_char\(w\.week_start, 'YYYY-MM-DD'\)\)"));
      pin2('the week size bound first (H-3, seat B F1)',
          "AND CASE WHEN pg_column_size(w.days) <= 262144 THEN jsonb_typeof(w.days) = 'object' ELSE false END");
      pin2('weeks from the Monday of p_from',
          "AND w.week_start >= date_trunc('week', p_from::timestamp)::date");
      pin2('the lookup computed once (seat B F3)', 'hit AS MATERIALIZED (');
      pin2('a listed Monday is inside the span', RegExp(r'AND w\.week_start <= p_to\n'));
      pin2('every day of the span',
          "FROM generate_series(p_from::timestamp, p_to::timestamp, interval '1 day') g");
      pin2('the direct key lookup', "wk.days -> ('schedule_' || to_char(s.d, 'YYYY-MM-DD')) AS v");
      pin2('own week', 'JOIN span s ON s.d >= wk.week_start AND s.d < wk.week_start + 7');
      pin2('an object day value', "WHERE jsonb_typeof(h.v) = 'object'");
      pin2('template_id returned', "h.v ->> 'workout_name', h.v ->> 'template_id'");
      pin2('total paging order, the later week last', RegExp(r'ORDER BY h\.user_id, h\.d, h\.week_start\n'));
      expect(v2.contains('jsonb_each'), isFalse, reason: 'no key expansion (H-3)');
    });
  });
}
