// AS3b-1: source pins of migration 218. The behaviour is proven by the local
// rehearsal test/sql/user_proposal_decisions_local.sh. Plan:
// docs/plans/athlete-state-as3b1-decision-log.md (D3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final sql = File('supabase/migrations/218_user_proposal_decisions.sql')
      .readAsStringSync()
      .split('\n')
      .map((l) => l.contains('--') ? l.substring(0, l.indexOf('--')) : l)
      .join('\n')
      .replaceAll(RegExp(r'\s+'), ' ');

  test('the table: owner cascade, key, what the incremental pull needs', () {
    expect(sql, contains('CREATE TABLE public.user_proposal_decisions ('));
    expect(sql, isNot(contains('IF NOT EXISTS')));
    expect(sql, contains('REFERENCES public.users(id) ON DELETE CASCADE'));
    expect(sql, contains('PRIMARY KEY (user_id, id)'));
    expect(sql, contains('updated_at timestamptz NOT NULL DEFAULT now()'));
    expect(sql, contains('deleted_at timestamptz,'));
    expect(sql,
        contains('ON public.user_proposal_decisions (user_id, updated_at);'));
    expect(
        sql,
        contains('CREATE UNIQUE INDEX uq_user_proposal_decisions_outcome ON '
            "public.user_proposal_decisions (user_id, accept_id) WHERE kind = 'outcome';"));
  });

  test('own rows only: select and insert, nothing else for a client', () {
    expect(sql, contains('ENABLE ROW LEVEL SECURITY'));
    expect(
        RegExp(r'CREATE POLICY \S+ ON \S+ FOR (\w+)')
            .allMatches(sql)
            .map((m) => m.group(1)),
        ['SELECT', 'INSERT']);
    expect(RegExp(r'\(SELECT auth\.uid\(\)\) = user_id').allMatches(sql),
        hasLength(2));
    for (final r in ['PUBLIC', 'anon', 'authenticated']) {
      expect(
          sql,
          contains(
              'REVOKE ALL ON TABLE public.user_proposal_decisions FROM $r;'));
    }
    expect(RegExp(r'GRANT ([A-Z, ]+) ON').allMatches(sql).map((m) => m.group(1)),
        ['SELECT, INSERT']);
  });

  test('the touch trigger drops a no-op before it stamps; the lock cap', () {
    final noop = sql.indexOf('IF NEW IS NOT DISTINCT FROM OLD THEN RETURN NULL;');
    expect(noop, greaterThan(0));
    expect(sql.indexOf('NEW.updated_at := now();'), greaterThan(noop));
    expect(
        sql,
        contains('BEFORE UPDATE ON public.user_proposal_decisions FOR EACH ROW '
            'EXECUTE FUNCTION private.user_proposal_decisions_touch()'));
    expect(sql, contains("SET LOCAL lock_timeout = '5s'"));
  });
}
