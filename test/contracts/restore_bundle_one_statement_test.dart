// Scale phase 4a-1 (docs/plans/scale4-startup-sync.md): the reload in one statement.
//
// PRESENCE only. That `public.restore_bundle()` returns the same rows as the reads is proven on a real database by
// scripts/ci/restore_bundle_check.py (CI job "Supabase Integration Tests"); how restore-user-snapshot treats its answers
// by supabase/functions/restore-user-snapshot/restore_bundle_test.ts. This file keeps the three hand-written lists of
// names together and pins what must never quietly change about the database function.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icanbefitter/core/services/sync_service.dart';

/// The newest text of the function: a numbered migration, else the draft CI runs against.
String _functionSql() {
  final head = RegExp(r'CREATE (OR REPLACE )?FUNCTION public\.restore_bundle\(');
  final files = [
    for (final dir in ['supabase/local/drafts', 'supabase/migrations'])
      if (Directory(dir).existsSync())
        ...(Directory(dir)
            .listSync()
            .whereType<File>()
            .where((f) => RegExp(r'(drafts[\\/]\w+|[\\/]\d{3}[a-z]?_\w+)\.sql$').hasMatch(f.path))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path))),
  ].where((f) => head.hasMatch(f.readAsStringSync())).toList();
  expect(files, isNotEmpty, reason: 'no file creates public.restore_bundle()');
  return files.last
      .readAsStringSync()
      .replaceAll('\r\n', '\n')
      .split('\n')
      .where((l) => !l.trimLeft().startsWith('--'))
      .join('\n');
}

String _ts(String name) => File('supabase/functions/restore-user-snapshot/$name')
    .readAsStringSync()
    .replaceAll('\r\n', '\n')
    .split('\n')
    .where((l) => !l.trimLeft().startsWith('//'))
    .join('\n');

void main() {
  late String sql;
  setUpAll(() => sql = _functionSql());

  test('the statement, the reads and the app name the same keys', () {
    final inSql = RegExp(r"^    '([a-z_]+)', ", multiLine: true).allMatches(sql).map((m) => m.group(1)!).toList();
    final reads = _ts('restore_reads.ts');
    final block = reads.substring(reads.indexOf('export const READS'), reads.indexOf('\n];'));
    final inReads = RegExp(r'^  \["([a-z_]+)", "', multiLine: true).allMatches(block).map((m) => m.group(1)!).toList();
    final inApp = {...SyncService.singleCallBundleKeys, ...SyncService.singleCallWeekRowKeys};
    expect(inSql.length, 31);
    expect(inSql.toSet().length, 31, reason: 'a key twice');
    expect(inReads.toSet(), inSql.toSet());
    expect(inApp, inSql.toSet());
  });

  test('the function reads only, as the signed-in user, and takes no user id', () {
    expect(sql, contains('FUNCTION public.restore_bundle()\nRETURNS json\nLANGUAGE plpgsql\nSTABLE\nSECURITY INVOKER\n'));
    expect(sql, contains('v_uid    uuid := auth.uid();'));
    expect(sql, contains("SET search_path = public, pg_temp\nSET timezone = 'UTC'\n"));
    final body = sql.substring(sql.indexOf(r'AS $fn$'), sql.indexOf(r'$fn$;'));
    expect(RegExp(r'\b(INSERT|UPDATE|DELETE|TRUNCATE|EXECUTE|PERFORM|CREATE|DROP)\b', caseSensitive: false).hasMatch(body), isFalse);
    // Every read names the user, or hangs on a row that does.
    final reads = RegExp(r'FROM public\.([a-z_]+)([^)]*)').allMatches(body).toList();
    expect(reads.length, greaterThanOrEqualTo(33));
    for (final read in reads) {
      final parent = {'template_exercises': RegExp(r'template_id = [rt]\.id'), 'nutrition_log_items': RegExp(r'log_id = r\.id')};
      expect((parent[read.group(1)] ?? RegExp(r'\b(user_id|u\.id|referrer_id) = v_uid')).hasMatch(read.group(2)!), isTrue,
          reason: 'public.${read.group(1)} is read without the user');
    }
  });

  test('only a signed-in user may call it', () {
    for (final role in ['PUBLIC', 'anon', 'service_role']) {
      expect(sql, contains('REVOKE ALL ON FUNCTION public.restore_bundle() FROM $role;'));
    }
    expect(RegExp(r'^GRANT .*$', multiLine: true).allMatches(sql).map((m) => m.group(0)).toList(),
        ['GRANT EXECUTE ON FUNCTION public.restore_bundle() TO authenticated;']);
  });

  test('restore-user-snapshot asks with the token of the caller, only for an app that wants week rows', () {
    final index = _ts('index.ts');
    expect(RegExp(r'if \(weekRows\) \{\s*const asked = [^;]+;\s*const answer = await askForBundle\(\{').hasMatch(index), isTrue);
    expect(RegExp(r'anonKey: Deno\.env\.get\("SUPABASE_ANON_KEY"\),\s*token,\s*lever: Deno\.env\.get\("RESTORE_BUNDLE"\),').hasMatch(index), isTrue);
    expect(index, contains('if (answer.kind === "busy") return jsonError(500,'));
    expect(index.indexOf('auth.getUser(token)'), lessThan(index.indexOf('askForBundle({')), reason: 'the token is checked first');
    expect(index.indexOf('askForBundle({'), lessThan(index.indexOf('await assembleTables(')), reason: 'the reads are the way back');
    expect(RegExp(r'SERVICE_ROLE|service_role', caseSensitive: false).hasMatch(_ts('restore_bundle.ts')), isFalse);
    // A missing anon key must not stop the function from starting.
    final startup = index.substring(index.indexOf('if (!SUPABASE_URL'), index.indexOf('function jsonError'));
    expect(startup, isNot(contains('ANON')));
  });

  test('a draft is gone once its migration is there', () {
    final drafts = Directory('supabase/local/drafts').listSync().whereType<File>().where((f) => f.path.endsWith('.sql'));
    final made = RegExp(r'^\s*CREATE\s+(?:OR\s+REPLACE\s+)?(?:FUNCTION|TABLE|VIEW)\s+(?:IF\s+NOT\s+EXISTS\s+)?([a-z0-9_."]+)',
        multiLine: true, caseSensitive: false);
    Set<String> names(File f) => {for (final m in made.allMatches(f.readAsStringSync())) m.group(1)!.toLowerCase().replaceAll('"', '').replaceFirst('public.', '')};
    final structure = File('supabase/local/live_structure.sql').readAsStringSync();
    final mark = int.parse(RegExp(r'^-- includes migrations through: (\d+)$', multiLine: true).firstMatch(structure)!.group(1)!);
    final numbered = Directory('supabase/migrations').listSync().whereType<File>()
        .where((f) => RegExp(r'[\\/]\d{3}[a-z]?_\w+\.sql$').hasMatch(f.path)).toList();
    // By number, then letter: a name alone would sort two files of one number by their words.
    String order(File m) => RegExp(r'^\d{3}[a-z]?').stringMatch(m.uri.pathSegments.last)!;
    final newer = numbered.where((f) => int.parse(order(f).substring(0, 3)) > mark - 10).toList();
    for (final draft in drafts) {
      expect(draft.readAsStringSync(), isNot(contains(RegExp(r'^\s*CREATE (FUNCTION|VIEW|TRIGGER) ', multiLine: true))),
          reason: '${draft.path}: write CREATE OR REPLACE, another branch may meet it twice');
      // A new version of something live names the migration it replaces; its own migration, once there, is a later one.
      final replaced = RegExp(r'^-- Replaces: (\d{3}[a-z]?_\w+\.sql)\s*$', multiLine: true).firstMatch(draft.readAsStringSync())?.group(1);
      final makers = numbered.where((m) => names(draft).intersection(names(m)).isNotEmpty).toList()
        ..sort((a, b) => order(a).compareTo(order(b)));
      if (replaced != null) {
        expect(makers.map((m) => m.uri.pathSegments.last).lastOrNull, replaced,
            reason: '${draft.path}: it must name the newest migration that makes the same thing, and be deleted once its own is there');
        expect(makers.where((m) => order(m) == order(makers.last)), hasLength(1), reason: '${draft.path}: two migrations of one number');
        continue;
      }
      for (final m in newer) {
        expect(names(draft).intersection(names(m)), isEmpty,
            reason: '${draft.path} and ${m.path} make the same thing: delete the draft in the commit that adds the migration');
      }
    }
  });

  test('CI compares the two on a real database', () {
    final job = File('.github/workflows/test.yml').readAsStringSync();
    expect(job, contains('run: bash scripts/ci/local_supabase.sh bundle'));
    expect(File('scripts/ci/local_supabase.sh').readAsStringSync(), contains('restore_bundle_check.py'));
  });
}
