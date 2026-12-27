// OI-632 (before: OI-527). `Supabase Integration Tests` runs on a throwaway Supabase that the runner builds from
// supabase/local/live_structure.sql. It holds no secret, is required, and can never skip itself or pass with nothing
// tested. The tests of the DEPLOYED backend live in live-integration.yml. Plan: docs/plans/oi632-ci-local-supabase.md.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/safe_pr_merge_lib.dart';
import '../helpers/spawn.dart';
import 'runbook_deploy_verify_jwt_test.dart' show expectedVerifyJwt;

const _liveRef = 'dedsavbjuwgarrhphgnl';
const _jobName = 'Supabase Integration Tests';

String _read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

String _noComments(String text) =>
    text.split('\n').where((l) => !l.trimLeft().startsWith('#')).join('\n');

/// The lines of top-level job [key] (indent 2), comment lines dropped.
String _job(String workflow, String key) {
  final out = <String>[];
  var inside = false;
  for (final line in _noComments(workflow).split('\n')) {
    if (RegExp(r'^  [A-Za-z0-9_-]+:\s*$').hasMatch(line)) inside = line == '  $key:';
    if (inside) out.add(line);
  }
  return out.join('\n');
}

/// Every way the job could stop proving something; empty when it is as planned.
List<String> localJobProblems(String workflow) {
  final job = _job(workflow, 'supabase-tests');
  final problems = <String>[];
  if (!job.contains('    name: $_jobName\n')) problems.add('[name]');
  if (job.contains('secrets.') || job.contains(_liveRef)) problems.add('[live]');
  if (RegExp(r'^\s*(- )?if:', multiLine: true).hasMatch(job)) problems.add('[if]');
  if (job.contains('continue-on-error') || job.contains('||')) problems.add('[soft]');
  final order = [
    'local_supabase.sh up',
    'local_supabase.sh compare',
    'local_supabase.sh migrate',
    'local_supabase.sh user',
    'flutter test test/supabase/ ',
    'check_test_report.py /tmp/supabase.json 38',
    'flutter test test/edge_functions/ ',
    'check_test_report.py /tmp/functions.json 29',
    'local_supabase.sh delete',
  ].map(job.indexOf).toList();
  for (var i = 0; i < order.length; i++) {
    if (order[i] < 0 || (i > 0 && order[i] < order[i - 1])) {
      problems.add('[order]');
      break;
    }
  }
  // Whole lines: `bash -e` has no pipefail, so a pipe behind one of these would hide its failure.
  for (final line in const [
    'up',
    'compare',
    'migrate',
    r'user >> "$GITHUB_ENV"',
    'delete',
  ]) {
    if (!job.contains('        run: bash scripts/ci/local_supabase.sh $line\n')) problems.add('[line]');
  }
  if ('REQUIRE_SUPABASE_TESTS=true'.allMatches(job).length != 2) problems.add('[require]');
  if ('--concurrency=1'.allMatches(job).length != 2) problems.add('[concurrency]');
  return problems;
}

/// Every way the job that decides about the live run could let a draft through or stop deciding; empty when as planned.
List<String> decideJobProblems(String workflow) {
  final job = _job(workflow, 'decide');
  return [
    if (!job.contains("    if: github.event_name == 'pull_request'\n")) '[if]',
    if (job.contains('secrets.') || job.contains(_liveRef)) '[secret]',
    if (!job.contains('          fetch-depth: 0\n')) '[history]',
    if (!job.contains('          BASE: HEAD^1\n          HEAD_SHA: \${{ github.event.pull_request.head.sha }}\n'
        '          BRANCH: \${{ github.head_ref }}\n')) '[inputs]',
    if (!'$job\n'.contains('        run: bash scripts/ci/live_run_decision.sh\n') || 'run: '.allMatches(job).length != 2) '[run]',
    if (!job.contains('    outputs:\n      run: \${{ steps.decide.outputs.run }}\n') || !job.contains('        id: decide\n')) '[output]',
    if (job.contains('continue-on-error')) '[soft]',
    if (job.contains('permissions:') || RegExp(r'uses: (\S+)').allMatches(job).map((m) => m.group(1)).join(' ') !=
        'actions/checkout@v7 subosito/flutter-action@v2') '[steps]',
  ];
}

/// Runs the report check; null when this machine has no Python.
Future<ProcessResult?> _report(Directory dir, List<String> lines, int least) {
  final file = File('${dir.path}/r.json')..writeAsStringSync(lines.join('\n'));
  return _python(['scripts/ci/check_test_report.py', file.path, '$least']);
}

Future<ProcessResult?> _python(List<String> args) async {
  for (final python in ['python3', 'python']) {
    try {
      final r = await runSpawnAsync(python, args,
          why: 'the CI scripts are Python', runInShell: Platform.isWindows, report: (_) {})
          .timeout(const Duration(seconds: 30));
      if (r.exitCode == 0 || r.exitCode == 1) return r;
    } on ProcessException {
      continue;
    }
  }
  return null;
}

void main() {
  final workflow = _read('.github/workflows/test.yml');
  final live = _read('.github/workflows/live-integration.yml');

  group('the throwaway-database job', () {
    test('is as planned', () => expect(localJobProblems(workflow), isEmpty));
    test('is required for a merge', () => expect(requiredSuccessJobs, contains(_jobName)));

    final mutants = <String, (String, String)>{
      '[name]': ('    name: $_jobName\n', '    name: Renamed\n'),
      '[live]': ('run: bash scripts/ci/local_supabase.sh compare', r'run: echo ${{ secrets.SUPABASE_URL }}; bash scripts/ci/local_supabase.sh compare'),
      '[if]': ('      - name: Create the test user\n', '      - name: Create the test user\n        if: false\n'),
      '[soft]': ('python3 scripts/ci/check_test_report.py /tmp/supabase.json 38', 'python3 scripts/ci/check_test_report.py /tmp/supabase.json 38 || true'),
      '[line]': ('local_supabase.sh compare\n', 'local_supabase.sh compare | cat\n'),
      '[order]': ('        run: bash scripts/ci/local_supabase.sh compare\n', '        run: echo no\n'),
      '[line] ': ('        run: bash scripts/ci/local_supabase.sh delete\n', '        run: bash scripts/ci/local_supabase.sh delete | cat\n'),
      '[order] ': ('        run: bash scripts/ci/local_supabase.sh delete\n', '        run: echo no\n'),
      '[require]': ('            --dart-define=REQUIRE_SUPABASE_TESTS=true \\\n            --dart-define=SUPABASE_URL="\$SUPABASE_URL" \\\n', '            --dart-define=SUPABASE_URL="\$SUPABASE_URL" \\\n'),
      '[concurrency]': ('--concurrency=1 --reporter expanded --file-reporter json:/tmp/supabase.json', '--reporter expanded --file-reporter json:/tmp/supabase.json'),
    };
    mutants.forEach((token, change) {
      test('a broken copy is caught: $token', () {
        expect(workflow, contains(change.$1), reason: 'the mutation must apply');
        expect(localJobProblems(workflow.replaceFirst(change.$1, change.$2)), contains(token.trim()));
      });
    });
  });

  group('a run that proved nothing fails', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('report'));
    tearDown(() => dir.deleteSync(recursive: true));
    String start(int id) => '{"type":"testStart","test":{"id":$id,"name":"t$id"}}';
    String end(int id, {String result = 'success', bool skipped = false}) =>
        '{"type":"testDone","testID":$id,"result":"$result","skipped":$skipped,"hidden":false}';
    const ok = '{"type":"done","success":true}';

    final cases = <String, (List<String>, int, int)>{
      'enough tests passed': ([start(1), end(1), ok], 1, 0),
      'no test ran': ([ok], 1, 1),
      'one test skipped itself': ([start(1), end(1), start(2), end(2, skipped: true), ok], 1, 1),
      'one test failed': ([start(1), end(1), start(2), end(2, result: 'error'), '{"type":"done","success":false}'], 1, 1),
      'the run was cut off': ([start(1), end(1)], 1, 1),
      'too few passed': ([start(1), end(1), ok], 2, 1),
    };
    cases.forEach((name, c) {
      test(name, () async {
        final r = await _report(dir, c.$1, c.$2);
        if (r == null) return markTestSkipped('no Python on this machine');
        expect(r.exitCode, c.$3, reason: '${r.stdout}${r.stderr}');
      });
    });
  });

  group('which migrations are applied on top of the structure', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('pick'));
    tearDown(() => dir.deleteSync(recursive: true));
    final cases = <String, (List<String>, List<String>?)>{
      'nothing newer': (['217_a.sql', '218_a.sql', '050b_a.sql', 'all_migrations_combined.sql'], []),
      'newer ones in number and letter order': (
        ['221_a.sql', '219b_a.sql', '219_a.sql', '218b_a.sql', '218_a.sql', '220_a.sql'],
        ['218b_a.sql', '219_a.sql', '219b_a.sql', '220_a.sql', '221_a.sql'],
      ),
      'a name it cannot place stops the job': (['20261230000001_new.sql'], null),
      'one number used twice stops the job': (['219_a.sql', '219_b.sql'], null),
    };
    cases.forEach((name, c) {
      test(name, () async {
        final sql = File('${dir.path}/structure.sql')..writeAsStringSync('-- x\n-- includes migrations through: 218\n');
        final folder = Directory('${dir.path}/m')..createSync();
        for (final f in c.$1) {
          File('${folder.path}/$f').writeAsStringSync('');
        }
        final r = await _python(['scripts/ci/pick_migrations.py', sql.path, folder.path]);
        if (r == null) return markTestSkipped('no Python on this machine');
        expect(r.exitCode, c.$2 == null ? 1 : 0, reason: '${r.stderr}');
        if (c.$2 != null) {
          final got = '${r.stdout}'.split(RegExp(r'\r?\n')).where((l) => l.isNotEmpty).map((l) => l.split(RegExp(r'[/\\]')).last);
          expect(got, c.$2);
        }
      });
    });
    test('the real folder can be placed', () async {
      final r = await _python(['scripts/ci/pick_migrations.py', 'supabase/local/live_structure.sql', 'supabase/migrations']);
      if (r == null) return markTestSkipped('no Python on this machine');
      expect(r.exitCode, 0, reason: '${r.stderr}');
    });
  });

  // Text only: these need a real database, which the CI job itself is. Each line stops the job when its check fails.
  test('the setup script stops on a load error, an open way out and an object the dump cannot write', () {
    final sh = _read('scripts/ci/local_supabase.sh');
    expect(sh, contains('set -euo pipefail\n'));
    expect(sh, contains(r'  [ ! -s "$WORK/load_errors.txt" ] || return 1' '\n'));
    expect(sh, contains('RENAME TO blocked_in_ci'));
    expect(sh, contains(r'''2>&1) && { echo "the database can still call out"; return 1; }'''));
    expect(sh, contains(r'''*"does not exist"*) echo "calls out of the database are blocked" ;; *) echo "unexpected: $answer"; return 1 ;;'''));
    expect(sh, contains('list=\$(python3 "\$ROOT/scripts/ci/pick_migrations.py"'));
    final dump = _read('scripts/ci/dump_live_structure.py');
    expect(dump, contains('    missed = [row["what"] for row in ask(UNSUPPORTED)]\n    if missed:\n        raise SystemExit('));
  });

  // OI-752: the check needs a real database, but that it can end red does not.
  group('the check that an account can be deleted', () {
    const script = 'scripts/ci/delete_account_check.py';
    const db = 'postgresql://x@127.0.0.1:1/postgres';

    for (final (name, asked, code) in [
      ('one thing that does not hold', 'True, False, True', 1),
      ('everything holds', 'True, True', 0),
    ]) {
      test('its end: $name', () async {
        final r = await _python(['-c', '''
import sys
sys.path.insert(0, "scripts/ci")
sys.dont_write_bytecode = True
from delete_account_check import Checks
check = Checks()
for good in ($asked): check(good, "asked")
check.finish("all well")
''']);
        if (r == null) return markTestSkipped('no Python on this machine');
        expect(r.exitCode, code, reason: '${r.stdout}${r.stderr}');
        expect('${r.stdout}'.contains('all well'), code == 0);
      });
    }

    test('it asks through that, says its last word there, and nowhere swallows a red answer (source)', () {
      final code = _noComments(_read(script));
      expect('Checks()'.allMatches(code).length, 1);
      expect(code, contains('\n    check = Checks()\n'));
      expect(code, endsWith('\n    check.finish("an account with a row by every link to a user can be deleted")\n\n\n'
          'if __name__ == "__main__":\n    if len(sys.argv) != 4:\n        raise SystemExit(__doc__)\n    main(*sys.argv[1:])\n'));
      expect(RegExp(r'\bcheck\(').allMatches(code).length, greaterThanOrEqualTo(13));
      expect(code, contains('check(status == 200, f"{what}: the sign-in service deletes the account'));
      expect(code, isNot(contains('sys.exit')));
    });

    for (final (name, auth, database) in [
      ('another sign-in service', 'https://$_liveRef.supabase.co/auth/v1', db),
      ('one that only looks local', 'http://127.0.0.1:1@example.invalid/auth/v1', db),
      ('another database', 'http://127.0.0.1:1/auth/v1', 'postgresql://x@db.example.invalid:5432/postgres'),
      ('one named behind a question mark', 'http://127.0.0.1:1/auth/v1', '$db?host=db.example.invalid'),
    ]) {
      test('it refuses $name', () async {
        final r = await _python([script, auth, 'key', database]);
        if (r == null) return markTestSkipped('no Python on this machine');
        expect(r.exitCode, 1);
        expect('${r.stderr}'.trim(), 'this machine only');
      });
    }

    for (final code in [0, 1]) {
      test('the setup script hands its answer on: $code', () {
        if (Platform.isWindows) return markTestSkipped('needs a POSIX shell');
        final dir = Directory.systemTemp.createTempSync('delete');
        addTearDown(() => dir.deleteSync(recursive: true));
        void tool(String name, String body) {
          final f = File('${dir.path}/$name')..writeAsStringSync('#!/bin/sh\n$body\n');
          runSpawn('chmod', ['+x', f.path], why: 'a stand-in the setup script can start');
        }

        tool('supabase', "echo 'API_URL=\"http://127.0.0.1:54321\"'; echo 'SERVICE_ROLE_KEY=\"key\"'");
        tool('docker', 'exit 0');
        tool('python3', 'echo "\$@" >> "${dir.path}/asked"; exit $code');
        final r = runSpawn('bash', ['scripts/ci/local_supabase.sh', 'delete'], why: 'the exit code is what the job reads',
            extraEnv: {'PATH': '${dir.path}:${Platform.environment['PATH']}', 'LOCAL_SUPABASE_DIR': dir.path});
        expect(r.exitCode, code, reason: '${r.stdout}${r.stderr}');
        expect(File('${dir.path}/asked').readAsStringSync().trim(),
            matches(r'^\S*/scripts/ci/delete_account_check\.py http://127\.0\.0\.1:54321/auth/v1 key postgresql://supabase_admin:postgres@127\.0\.0\.1:54322/postgres$'));
      });
    }
  });

  group('the live job keeps the old protection', () {
    test('it runs for a change of the backend contract, at night and by hand', () {
      for (final path in [
        'supabase/migrations/**',
        'supabase/functions/**',
        'backups/applied_migrations.json',
        'backups/live_schema_columns.json',
      ]) {
        expect(live, contains("      - '$path'\n"));
      }
      expect(live, contains('    paths: &contract\n'));
      expect(live, contains('  pull_request:\n    branches: [main, develop]\n    paths: *contract\n'));
      expect(live, contains('  schedule:\n    - cron: '));
      expect(live, contains('  workflow_dispatch:\n'));
    });
    test('one run at a time (one shared QA account), and a missing secret is red', () {
      final job = _job(live, 'live-tests');
      expect(
          job,
          contains("    needs: decide\n    if: \${{ !cancelled() && (github.event_name != 'pull_request' || "
              "(needs.decide.result == 'success' && needs.decide.outputs.run == 'true' && github.actor != 'dependabot[bot]' && "
              'github.event.pull_request.head.repo.full_name == github.repository)) }}\n'));
      expect(job, contains('      group: supabase-integration-shared-qa-account\n      cancel-in-progress: false\n      queue: max\n'));
      expect(job, contains('if [ -n "\$MISSING" ]; then'));
      expect(job, contains('exit 1'));
      expect(job, isNot(contains('continue-on-error')));
      expect(job, contains('flutter test test/supabase/ '));
      expect(job, contains('flutter test test/edge_functions/ '));
    });
    test('the job that decides about a pull request is as planned', () => expect(decideJobProblems(live), isEmpty));
    final broken = <String, (String, String)>{
      '[if]': ("    if: github.event_name == 'pull_request'\n    runs-on", '    runs-on'),
      '[secret]': ('          BASE: HEAD^1\n', '          BASE: HEAD^1\n          KEY: \${{ secrets.SUPABASE_ANON_KEY }}\n'),
      '[history]': ('          fetch-depth: 0\n', '          fetch-depth: 2\n'),
      '[inputs]': ('HEAD_SHA: \${{ github.event.pull_request.head.sha }}', 'HEAD_SHA: \${{ github.sha }}'),
      '[inputs] ': ('          BASE: HEAD^1\n', '          BASE: HEAD\n'),
      '[run]': ('run: bash scripts/ci/live_run_decision.sh\n', 'run: bash scripts/ci/live_run_decision.sh || true\n'),
      '[run] ': ('run: bash scripts/ci/live_run_decision.sh\n', 'run: BRANCH="\${{ github.head_ref }}" bash scripts/ci/live_run_decision.sh\n'),
      '[output]': ('      run: \${{ steps.decide.outputs.run }}\n', "      run: 'true'\n"),
      '[steps]': ('    timeout-minutes: 10\n', '    timeout-minutes: 10\n    permissions: write-all\n'),
      '[steps] ': ('      - uses: actions/checkout@v7\n        with:\n          fetch-depth: 0\n', '      - uses: someone/else@v1\n      - uses: actions/checkout@v7\n        with:\n          fetch-depth: 0\n'),
      '[soft]': ('        id: decide\n', '        id: decide\n        continue-on-error: true\n'),
    };
    broken.forEach((token, change) {
      test('a broken copy is caught: $token', () {
        expect(live, contains(change.$1), reason: 'the mutation must apply');
        expect(decideJobProblems(live.replaceFirst(change.$1, change.$2)), contains(token.trim()));
      });
    });
    test('no other workflow holds the live test account', () {
      for (final f in Directory('.github/workflows').listSync().whereType<File>()) {
        if (f.path.endsWith('live-integration.yml')) continue;
        expect(_noComments(f.readAsStringSync()), isNot(contains('SUPABASE_TEST_PASSWORD }}')), reason: f.path);
      }
    });
    test('a red night opens an issue', () {
      final job = _job(live, 'report');
      expect(job, contains("if: always() && github.event_name == 'schedule'"));
      expect(job, contains('issues: write'));
      expect(job, contains('gh issue create'));
      expect(job, contains('gh issue close'));
    });
  });

  test('no test holds the live address, so a local run cannot reach the live project', () {
    for (final dir in ['test/supabase', 'test/edge_functions']) {
      for (final f in Directory(dir).listSync().whereType<File>()) {
        expect(f.readAsStringSync(), isNot(contains('$_liveRef.supabase.co')), reason: f.path);
      }
    }
  });

  test('the local functions check the sign-in exactly as live does', () {
    final found = {
      for (final m in RegExp(r'\[functions\.([a-z-]+)\]\nverify_jwt = (true|false)').allMatches(_read('supabase/local/config.toml')))
        m.group(1)!: m.group(2) == 'true',
    };
    expect(found, expectedVerifyJwt);
  });

  test('the structure file holds no user rows and no key', () {
    final sql = _read('supabase/local/live_structure.sql');
    expect(sql, matches(RegExp(r'^-- includes migrations through: \d+$', multiLine: true)));
    final outside = sql.replaceAll(RegExp(r'\$(\w*)\$.*?\$\1\$', dotAll: true), '');
    final tables = {for (final m in RegExp(r'^INSERT INTO ([a-z_.]+)', multiLine: true).allMatches(outside)) m.group(1)};
    expect(tables, {'storage.buckets', 'public.rank_ladder'});
    expect(sql, isNot(matches(RegExp(r'eyJ[A-Za-z0-9_-]{15,}|sbp_[a-z0-9]{10,}|rzp_(live|test)_|AIza[0-9A-Za-z_-]{20,}'))));
  });
}
