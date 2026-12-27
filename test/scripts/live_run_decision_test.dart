// test/scripts/live_run_decision_test.dart
//
// scripts/ci/live_run_decision.sh (docs/plans/strict-tier-part2.md U3): the live project must not see a catastrophic draft
// before its review. The job around it is pinned in test/contracts/ci_integration_job_on_pr_test.dart.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/merge_scope_repo.dart';
import '../helpers/script_closure_fixture.dart';
import '../helpers/spawn.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('live_decision_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  /// Runs the script in [cwd] with [dart] as the `dart` on the PATH; [output] is what it wrote for the workflow.
  ({int code, String output, String log}) decide(String dart, {String? cwd, String base = 'main', String head = 'feat', String branch = 'feat'}) {
    final bin = Directory('${tmp.path}/bin')..createSync();
    File('${bin.path}/dart').writeAsStringSync('#!/bin/sh\n$dart\n');
    expect(runSpawn('chmod', ['+x', '${bin.path}/dart'], why: 'live_run_decision: fake dart').exitCode, 0);
    final out = File('${tmp.path}/out')..writeAsStringSync('');
    final p = runSpawn('bash', ['${Directory.current.path}/scripts/ci/live_run_decision.sh'],
        why: 'live_run_decision', workingDirectory: cwd ?? tmp.path, extraEnv: {
          'PATH': '${bin.path}:${Platform.environment['PATH']}',
          'BASE': base,
          'HEAD_SHA': head,
          'BRANCH': branch,
          'GITHUB_OUTPUT': out.path,
          'GIT_CONFIG_NOSYSTEM': '1',
        }, allowControl: const {'GIT_CONFIG_NOSYSTEM', 'GITHUB_OUTPUT'});
    return (code: p.exitCode, output: out.readAsStringSync(), log: '${p.stdout}${p.stderr}');
  }

  test('one answer per word, and only when the exit code agrees', () {
    String fake(String last, int code) => "echo 'tier: x'; echo '$last'; exit $code";
    expect(decide(fake('binding: not-strict', 0)).output, 'run=true\n');
    expect(decide(fake('binding: ok', 0)).output, 'run=true\n');
    final refused = decide(fake('binding: refused', 1));
    expect((refused.code, refused.output), (0, 'run=false\n'));
    for (final broken in [
      fake('binding: unreadable', 2), fake('binding: refused', 0), fake('binding: ok', 1), fake('binding: not-strict', 255),
      fake('binding: okay', 0), fake('something else', 0), 'exit 0', 'exit 1', 'echo "binding: ok" >&2; exit 0',
      "echo 'binding: ok'; echo 'more'; exit 0",
    ]) {
      final r = decide(broken);
      expect(r.code, isNot(0), reason: broken);
      expect(r.output, isEmpty, reason: broken);
    }
  });

  test('it passes the three values on unchanged, and never through `dart run`', () {
    final r = decide(r'printf "[%s]" "$@" > "$(dirname "$0")/args"; echo "binding: ok"', base: 'HEAD^1', head: 'abc', branch: r'x $(y) z');
    expect(r.output, 'run=true\n');
    expect(File('${tmp.path}/bin/args').readAsStringSync(), r'[scripts/review_binding.dart][--base][HEAD^1][--head][abc][--branch][x $(y) z]');
  });

  test('text from the pull request cannot become a command of the runner', () {
    final r = decide(r'printf "::error::x\n  - a\r::set-output name=run::true\nbinding: refused\n"; exit 1');
    expect(r.output, 'run=false\n');
    void harmless(String log) => expect(log.split(RegExp(r'[\r\n]')).where((l) => l.trimLeft().startsWith('::')), isEmpty);
    harmless(r.log);
    final crash = decide(r'printf "Unhandled exception:\n::error::x\n" >&2; exit 255');
    expect((crash.code, crash.output), (1, ''));
    expect(crash.log, contains('| ::error::x'), reason: 'the reason of a crash stays readable');
    harmless(crash.log);
  });

  test('with the real check: a strict draft waits, its accepted reviews start the run, later code stops it again', () {
    final r = ScopeRepo.create(prefix: 'live_decision_repo_');
    r.write('docs/blast_radius.yaml', File('docs/blast_radius.yaml').readAsStringSync());
    r.must(['add', '-f', 'docs/blast_radius.yaml']);
    r.commitAll('base');
    r.checkoutNew('feat');
    copyScriptClosure(Directory.current.path, r.dir, const ['scripts/review_binding.dart']);
    String run() {
      final d = decide('exec ${dartBin()} "\$@"', cwd: r.dir);
      expect(d.code, 0, reason: d.log);
      return d.output;
    }

    r.write('lib/core/services/x.dart', 'x\n');
    r.commitAll('account');
    expect(run(), 'run=true\n');
    // A SECURITY DEFINER draft beside code that starts the live workflow: the case a path rule alone would miss.
    r.write('supabase/local/drafts/plain.sql', 'create function f() returns int security definer as \$\$ \$\$;\n');
    r.write('supabase/functions/other/index.ts', 'x\n');
    String sha = r.commitAll('draft');
    expect(run(), 'run=false\n');
    void accept() {
      r.write('docs/plan-reviews/feat.md',
          '---\nbranch: feat\nbpass: accepted\nbpass_review: docs/reviews/a.md\nhermes: accepted\nhermes_report: docs/audit/h.md\n---\n');
      for (final f in ['docs/reviews/a.md', 'docs/audit/h.md']) {
        r.write(f, '---\nverdict: accepted\nreviewed_commit: $sha\n---\n');
      }
      r.commitAll('records');
    }

    accept();
    expect(run(), 'run=true\n');
    // The apply commit is code after the reviews: it waits until both files name it.
    r.remove('supabase/local/drafts/plain.sql');
    r.write('supabase/migrations/900_plain.sql', 'create function f() returns int security definer as \$\$ \$\$;\n');
    sha = r.commitAll('apply');
    expect(run(), 'run=false\n');
    accept();
    expect(run(), 'run=true\n');
  });
}
