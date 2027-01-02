// AS1c session changes sync (OI-718): source pins of migration 216. The
// behaviour is proven by the local rehearsal test/sql/user_session_changes_local.sh.
// Plan: docs/plans/athlete-state-as1c-session-changes-sync.md (D1, T10).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final sql = File('supabase/migrations/216_user_session_changes.sql')
      .readAsStringSync()
      .split('\n')
      .map((l) => l.contains('--') ? l.substring(0, l.indexOf('--')) : l)
      .join('\n')
      .replaceAll(RegExp(r'\s+'), ' ');

  test('the table: owner cascade, key, checks', () {
    expect(sql, contains('CREATE TABLE public.user_session_changes ('));
    expect(sql, isNot(contains('IF NOT EXISTS')));
    expect(sql, contains('REFERENCES public.users(id) ON DELETE CASCADE'));
    expect(sql, contains('PRIMARY KEY (user_id, id)'));
    expect(sql, contains("(payload->>'id') IS NOT DISTINCT FROM id::text"));
    expect(sql, contains('octet_length(payload::text) <= 65536'));
    expect(sql, contains('CHECK (shape_version >= 1)'));
  });

  test('own rows only: three policies, no delete, an allow-list grant', () {
    expect(sql, contains('ENABLE ROW LEVEL SECURITY'));
    expect(RegExp(r'CREATE POLICY').allMatches(sql), hasLength(3));
    expect(
      RegExp(r'\(SELECT auth\.uid\(\)\) = user_id').allMatches(sql),
      hasLength(4),
    );
    expect(sql, isNot(contains('FOR DELETE')));
    expect(sql, isNot(contains('FOR ALL')));
    for (final r in ['PUBLIC', 'anon', 'authenticated']) {
      expect(
        sql,
        contains('REVOKE ALL ON TABLE public.user_session_changes FROM $r;'),
      );
    }
    expect(
      RegExp(r'GRANT ([A-Z, ]+) ON').allMatches(sql).map((m) => m.group(1)),
      ['SELECT, INSERT, UPDATE'],
    );
  });

  test('the no-op trigger and the lock cap', () {
    expect(
      sql,
      contains(
        'CREATE TRIGGER trg_suppress_redundant_updates BEFORE UPDATE '
        'ON public.user_session_changes FOR EACH ROW EXECUTE FUNCTION '
        'suppress_redundant_updates_trigger()',
      ),
    );
    expect(sql, contains("SET LOCAL lock_timeout = '5s'"));
  });
}
