// AS6c (OI-300), docs/plans/athlete-state-as6c-progress-review-server.md: the stored Progress Reviews.
//
// PRESENCE only. The quota, the access rights and two sessions at once are proven on a real Postgres by
// test/sql/progress_reviews_local.sh (local docker); what the function answers and stores by
// supabase/functions/progress-review/index_test.ts. This file pins the switched-off state, the exact form of the
// function's write, and the names both sides use.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

String _code(String text, List<String> comments) => text
    .split('\n')
    .where((l) => !comments.any(l.trimLeft().startsWith))
    .join('\n');

/// The numbered migration once it is applied, else the draft. Never both.
String _sqlFile() {
  final migrations = Directory('supabase/migrations')
      .listSync()
      .whereType<File>()
      .where((f) => RegExp(r'[\\/]\d{3}_progress_reviews\.sql$').hasMatch(f.path))
      .toList();
  final draft = File('supabase/local/drafts/progress_reviews.sql');
  expect(migrations.length + (draft.existsSync() ? 1 : 0), 1,
      reason: 'the draft goes in the commit that adds the migration (supabase/local/drafts/README.md)');
  return _read(migrations.isEmpty ? draft.path : migrations.single.path);
}

void main() {
  late String sql, ts;
  setUpAll(() {
    sql = _code(_sqlFile(), ['--']);
    ts = _code(_read('supabase/functions/progress-review/index.ts'), ['//', '*', '/*']);
  });

  test('one off switch for all, one for the comparison and one for the sections, and the server looks at its own data before a review is full (AS6d-1)', () {
    expect(ts, contains('if (Deno.env.get("DISABLE_PROGRESS_REVIEW") === "true") return answer(200, { status: "disabled" }, "disabled");'));
    expect(ts, contains('const besideEarlierOn = () => Deno.env.get("DISABLE_REVIEW_COMPARISON") !== "true";'));
    expect(ts, contains('const sectionsOn = () => Deno.env.get("DISABLE_REVIEW_SECTIONS") !== "true";'));
    // They and the two of the client: no other setting decides anything.
    expect('Deno.env.get('.allMatches(ts).length, 5);
    expect(ts, isNot(contains('PROGRESS_REVIEW_BUILT')));
    expect(ts, contains('await (deps.safety ?? serverSafety)(userId, deps.client, today)'));
    expect(ts, contains('safe = facts.server_safety === "clear";'));
  });

  test('the only write is an insert that changes nothing on a conflict', () {
    expect(
        ts,
        contains('.upsert({ user_id: userId, period_key: periodKey, review }, {\n'
            '        onConflict: "user_id,period_key",\n'
            '        ignoreDuplicates: true,\n'
            '      });'));
    for (final other in ['.insert(', '.update(', '.delete(', '.rpc(']) {
      expect(ts, isNot(contains(other)));
    }
    expect('.upsert('.allMatches(ts).length, 1);
  });

  test('the table has what the function writes and reads, and its quota', () {
    for (final column in ['id', 'user_id', 'period_key', 'review', 'created_at']) {
      expect(sql, matches(RegExp('^    $column +\\w+ ', multiLine: true)), reason: column);
    }
    expect(sql, contains('UNIQUE (user_id, period_key)'));
    expect(sql, contains('REFERENCES public.users(id) ON DELETE CASCADE'));
    expect(sql, contains("'^(free_lifetime|pro_[0-9]{4}-(0[1-9]|1[0-2]))\$'"));
  });

  test('clients read their own rows only; the function reads and adds, nothing else', () {
    expect(sql, contains('REVOKE ALL ON TABLE public.progress_reviews FROM PUBLIC, anon, authenticated, service_role;'));
    expect(RegExp(r'GRANT .*;').allMatches(sql).map((m) => m.group(0)), [
      'GRANT SELECT ON TABLE public.progress_reviews TO authenticated;',
      'GRANT SELECT, INSERT ON TABLE public.progress_reviews TO service_role;',
    ]);
    expect(RegExp('CREATE POLICY').allMatches(sql).length, 1);
    expect(sql, contains('FOR SELECT TO authenticated USING ((SELECT auth.uid()) = user_id);'));
  });
}
