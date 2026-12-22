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
  ].map(job.indexOf).toList();
  for (var i = 0; i < order.length; i++) {
    if (order[i] < 0 || (i > 0 && order[i] < order[i - 1])) {
      problems.add('[order]');
      break;
    }
  }
  if ('REQUIRE_SUPABASE_TESTS=true'.allMatches(job).length != 2) problems.add('[require]');
  if ('--concurrency=1'.allMatches(job).length != 2) problems.add('[concurrency]');
  return problems;
}

/// Runs the report check; null when this machine has no Python.
Future<ProcessResult?> _report(Directory dir, List<String> lines, int least) async {
  final file = File('${dir.path}/r.json')..writeAsStringSync(lines.join('\n'));
  for (final python in ['python3', 'python']) {
    try {
      final r = await runSpawnAsync(python, ['scripts/ci/check_test_report.py', file.path, '$least'],
          why: 'the report check is a Python script', runInShell: Platform.isWindows, report: (_) {})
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
      '[order]': ('        run: bash scripts/ci/local_supabase.sh compare\n', '        run: echo no\n'),
      '[require]': ('            --dart-define=REQUIRE_SUPABASE_TESTS=true \\\n            --dart-define=SUPABASE_URL="\$SUPABASE_URL" \\\n', '            --dart-define=SUPABASE_URL="\$SUPABASE_URL" \\\n'),
      '[concurrency]': ('--concurrency=1 --reporter expanded --file-reporter json:/tmp/supabase.json', '--reporter expanded --file-reporter json:/tmp/supabase.json'),
    };
    mutants.forEach((token, change) {
      test('a broken copy is caught: $token', () {
        expect(workflow, contains(change.$1), reason: 'the mutation must apply');
        expect(localJobProblems(workflow.replaceFirst(change.$1, change.$2)), contains(token));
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
      expect(job, contains('      group: supabase-integration-shared-qa-account\n      cancel-in-progress: false\n      queue: max\n'));
      expect(job, contains('if [ -n "\$MISSING" ]; then'));
      expect(job, contains('exit 1'));
      expect(job, isNot(contains('continue-on-error')));
      expect(job, contains('flutter test test/supabase/ '));
      expect(job, contains('flutter test test/edge_functions/ '));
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
    expect(found.keys, unorderedEquals(['ai-proxy', 'razorpay-webhook', 'redeem-referral']));
    found.forEach((name, value) => expect(value, expectedVerifyJwt[name], reason: name));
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
