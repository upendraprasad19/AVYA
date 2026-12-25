// AS7 (OI-708), docs/plans/athlete-state-as7-server-reminder.md: the workout reminder at the usual training time.
//
// PRESENCE only. The time rule, the claim, two sessions at once and the access rights are proven on a real Postgres by
// test/sql/workout_reminder_sends_local.sh (local docker); how the function treats the answers by
// supabase/functions/workout-window-closing/index_test.ts. This file keeps the names the function calls and the
// database's own text together, and pins what must not quietly change.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

String _code(String text, String comment) =>
    text.split('\n').where((l) => !l.trimLeft().startsWith(comment)).join('\n');

/// The reviewed text: the numbered migration once it is applied, else the draft CI runs against. Never both.
String _sqlFile() {
  final migrations = Directory('supabase/migrations')
      .listSync()
      .whereType<File>()
      .where((f) => RegExp(r'[\\/]\d{3}_workout_reminder_sends\.sql$').hasMatch(f.path))
      .toList();
  final draft = File('supabase/local/drafts/workout_reminder_sends.sql');
  expect(migrations.length + (draft.existsSync() ? 1 : 0), 1,
      reason: 'the draft goes in the commit that adds the migration (supabase/local/drafts/README.md)');
  return _read(migrations.isEmpty ? draft.path : migrations.single.path);
}

/// The scheduled job: the numbered migration once it is applied, else its draft. Never both. A later migration that
/// takes the job away names it too and is not meant.
String _jobFile() {
  final schedules = RegExp(r"cron\.schedule\(\s*'workout_reminder_early'");
  final migrations = Directory('supabase/migrations')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.sql') && schedules.hasMatch(_code(_read(f.path), '--')))
      .toList();
  final draft = File('test/sql/workout_reminder_early_job_draft.sql');
  expect(migrations.length + (draft.existsSync() ? 1 : 0), 1,
      reason: 'the draft goes in the commit that adds the migration');
  return _read(migrations.isEmpty ? draft.path : migrations.single.path);
}

void main() {
  late String whole, sql;
  setUpAll(() {
    whole = _sqlFile();
    sql = _code(whole, '--');
  });
  final ts = _code(_read('supabase/functions/workout-window-closing/reminder_timing.ts'), '//');

  test('the function calls exactly the database functions that exist, with their argument names', () {
    final created = {
      for (final m in RegExp(r'CREATE OR REPLACE FUNCTION public\.(\w+)\(([^;]*?)\) RETURNS').allMatches(sql))
        m.group(1)!: RegExp(r'\b(p_\w+)\b').allMatches(m.group(2)!).map((a) => a.group(1)!).toList(),
    };
    expect(created.keys,
        ['workout_reminder_open', 'workout_reminder_due', 'workout_reminder_claim', 'workout_reminder_release']);
    final called = {
      for (final m in RegExp(r'\.rpc\("(\w+)", \{([^}]*)\}').allMatches(ts))
        m.group(1)!: RegExp(r'\b(p_\w+):').allMatches(m.group(2)!).map((a) => a.group(1)!).toList(),
    };
    expect(called.keys, ['workout_reminder_due', 'workout_reminder_claim', 'workout_reminder_release']);
    for (final entry in called.entries) {
      // `p_now` is for the tests of the clock: the function never sends a time of its own.
      expect(entry.value, created[entry.key]!.where((a) => a != 'p_now').toList(), reason: entry.key);
    }
  });

  test('the time rule exists once: the pick and the claim ask it, and no server code repeats it', () {
    expect('public.workout_reminder_open('.allMatches(sql.split('REVOKE ALL ON FUNCTION').first).length, 3,
        reason: 'its definition, the pick and the claim');
    for (final f in ['index.ts', 'reminder_timing.ts', 'message.ts']) {
      final code = _code(_read('supabase/functions/workout-window-closing/$f'), '*').toLowerCase();
      expect(code.contains('wake_up_time') || code.contains('preferred_workout_time'), isFalse, reason: f);
    }
  });

  test('one statement decides a claim, and only for a later day', () {
    expect(sql, contains('ON CONFLICT (user_id) DO UPDATE'));
    expect(sql, contains('WHERE s.sent_day < excluded.sent_day;'));
  });

  test('service role only, the callers own rights, and an empty search path', () {
    expect(sql, contains('ENABLE ROW LEVEL SECURITY'));
    expect(sql, isNot(contains('CREATE POLICY')));
    expect(sql, contains('REVOKE ALL ON TABLE public.workout_reminder_sends FROM PUBLIC, anon, authenticated, service_role;'));
    expect(RegExp(r'REVOKE ALL ON FUNCTION public\.workout_reminder_\w+\([^)]*\) FROM PUBLIC, anon, authenticated;')
        .allMatches(sql)
        .length, 4);
    expect("SET search_path TO ''".allMatches(sql).length, 4);
    // Also in a comment: the blast-radius gate would rate the file catastrophic.
    expect(RegExp(r'security\s+definer', caseSensitive: false).hasMatch(whole), isFalse);
  });

  test('switched on, but for one kill switch', () {
    expect(ts, contains('Deno.env.get("DISABLE_WORKOUT_REMINDER_TIMING")'));
    expect(ts, contains('return killSwitch !== "true";'));
  });

  test('one job, every quarter of an hour: only when somebody is due, as the early run, with the secret from the vault',
      () {
    final job = _jobFile();
    // The whole text: the database stores it unread, so a slip would show at the first tick only. A wrong address
    // answers 404 every quarter while the job itself counts as succeeded.
    expect(_code(job, '--').replaceAll(RegExp(r'\s+'), ' ').trim(),
        "SELECT cron.schedule( 'workout_reminder_early', '*/15 * * * *', "
        r'$job$ '
        "SELECT net.http_post( "
        "url := 'https://dedsavbjuwgarrhphgnl.supabase.co/functions/v1/workout-window-closing', "
        "headers := jsonb_build_object( 'Content-Type', 'application/json', "
        "'Authorization', 'Bearer ' || private.cron_get_secret() ), "
        "body := '{\"mode\": \"early\"}'::jsonb, "
        "timeout_milliseconds := 120000 ) "
        "WHERE EXISTS (SELECT 1 FROM public.workout_reminder_due(0, 1)); "
        r'$job$ );');
    // The mode is one the function takes.
    expect(_read('supabase/functions/workout-window-closing/index.ts'), contains('modes: ["evening", "early"]'));
    // Gate 31 reads a quoted name in it as "the job is gone", in a comment too.
    expect(RegExp(r"unschedule\s*\(\s*'").hasMatch(job), isFalse);
  });
}
