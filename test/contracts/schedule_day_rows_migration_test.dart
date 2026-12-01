// OI-538 Landing 4a: `public.schedule_day_rows`, the one server reader of the app's schedule.
//
// PRESENCE ONLY. CI runs no SQL, so the function's behaviour (listed weeks, the key filter, impossible dates, paging
// order, the caps) is proven by the local docker rehearsal `test/sql/schedule_day_rows_local.sh` (cases C1-C15 and
// mutants M1-M21, self-attested in the diagnose). This file pins the text that makes the function safe to expose
// and safe to page: who may call it, the pinned search path, the caps and the ordering.
//
// The migration is reviewed as a draft (`test/sql/schedule_day_rows_draft.sql`) and copied byte for byte to
// `supabase/migrations/194_schedule_day_rows.sql` when it is applied (supabase/migrations/CLAUDE.md); exactly one
// of the two exists at any commit.
//
// Diagnose: docs/diagnoses/2026-12-01-server-pushes-follow-the-week-strip-85e99f.md
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _migration = 'supabase/migrations/194_schedule_day_rows.sql';
const _draft = 'test/sql/schedule_day_rows_draft.sql';

String _sql() {
  final m = File(_migration).existsSync();
  final d = File(_draft).existsSync();
  expect(m != d, isTrue,
      reason: 'exactly one of $_migration and $_draft exists (the draft is '
          'deleted in the commit that adds the applied migration)');
  // Comments out, so a pin can only match code.
  return File(m ? _migration : _draft)
      .readAsStringSync()
      .split('\n')
      .map((l) => l.replaceFirst(RegExp(r'--.*$'), ''))
      .join('\n');
}

void main() {
  late String sql;
  setUpAll(() => sql = _sql());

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
}
