@Timeout(Duration(minutes: 8))
library;

// test/scripts/remote_mutants_e2e_test.dart
//
// scripts/remote_mutants.sh and .dart against a real git repository with a stub `gh`. What is held: nothing starts unless
// GitHub would test exactly this commit, and `all-caught` is said only when the reports answer for the whole spec.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/run_mutants_lib.dart';
import '../helpers/spawn.dart';

class Fx {
  Fx() {
    addTearDown(() => root.deleteSync(recursive: true));
    Directory(work).createSync();
    git(['init', '-q', '--bare', '../origin.git']);
    git(['init', '-q', '-b', 'main']);
    git(['config', 'user.email', 't@example.com']);
    git(['config', 'user.name', 'T']);
    git(['remote', 'add', 'origin', '../origin.git']);
    write('work/lib/a.dart', "const a = 'one';\n");
    write('work/test/a_test.dart', 'void main() {}\n');
    git(['add', '-A']);
    git(['commit', '-q', '-m', 'first']);
    git(['checkout', '-q', '-b', 'feature']);
    git(['push', '-q', 'origin', 'feature']);
    spec();
    answer('view', '{"nameWithOwner":"o/r","visibility":"PUBLIC"}');
    answer('runs_1', runs([]));
    answer('start', '{"workflow_run_id":77}');
    answer('run', runState());
    report(ShardReport(1, 1, const [MutantResult('m', Verdict.caught, ['t'])]));
    write('gh', r'''
#!/bin/sh
d="$(dirname "$0")"
echo "$*" >> "$d/log"
case "$*" in
  'repo view'*) a=view ;;
  *dispatches*) a=start; cp "$(printf '%s' "$*" | sed 's/.*--input //')" "$d/body.json" ;;
  *workflows/mutants.yml/runs*) n=$(($(cat "$d/n" 2>/dev/null || echo 0) + 1)); echo $n > "$d/n"; a=runs_$n; [ -f "$d/ans_$a" ] || a=runs_last ;;
  *actions/runs/*) a=run ;;
  'run download'*) dir="$(printf '%s' "$*" | sed 's/.*--dir \([^ ]*\).*/\1/')"; [ -d "$d/reports" ] || { echo 'no artifact' >&2; exit 1; }; cp -r "$d/reports/." "$dir/"; exit 0 ;;
esac
[ -f "$d/ans_$a" ] || { echo "HTTP 404 ($a)" >&2; exit 1; }
cat "$d/ans_$a"
'''.trimLeft());
    runSpawn('chmod', ['+x', '${root.path}/gh'], why: 'fixture: chmod');
  }

  final root = Directory(Directory.systemTemp.createTempSync('remote_mutants_e2e_').resolveSymbolicLinksSync());
  String get work => '${root.path}/work';
  void write(String p, String text) =>
      File('${root.path}/$p')..parent.createSync(recursive: true)..writeAsStringSync(text);
  String git(List<String> args) {
    final r = runSpawn('git', args, why: 'fixture: git ${args.join(' ')}', workingDirectory: work);
    expect(r.exitCode, 0);
    return '${r.stdout}'.trim();
  }

  late final head = git(['rev-parse', 'HEAD']);
  void answer(String name, String text) => write('ans_$name', text);
  void drop(String name) => File('${root.path}/ans_$name').deleteSync();
  String runs(List<int> ids) => jsonEncode({'workflow_runs': [for (final i in ids) {'id': i}]});
  String runState({String status = 'completed', String? conclusion = 'success', String? sha}) =>
      jsonEncode({'status': status, 'conclusion': conclusion, 'head_sha': sha ?? head});
  void spec({String file = 'lib/a.dart', String from = 'one', String test = 'test/a_test.dart'}) => write(
      'spec.json',
      jsonEncode({
        'tests': [test],
        'mutants': [{'name': 'm', 'file': file, 'from': from, 'to': 'two'}],
      }));
  void report(ShardReport r) => write('reports/mutants-report-1/shard-1.json', r.encode());

  List<String> get log =>
      File('${root.path}/log').existsSync() ? File('${root.path}/log').readAsLinesSync() : const [];
  bool get started => log.any((l) => l.contains('dispatches'));

  ProcessResult run({List<String> flags = const []}) => runSpawn(
      dartBin(),
      [File('scripts/remote_mutants.dart').absolute.path, '../spec.json', '--gh', '${root.path}/gh', '--poll-ms', '20',
        '--find-ms', '400', '--wait-ms', '3000', ...flags],
      why: 'remote_mutants', workingDirectory: work, stdoutEncoding: utf8);
}

void expectEnd(ProcessResult r, int code, String word, [String? says]) {
  final lines = '${r.stdout}'.trimRight().split('\n');
  expect(lines.last, 'result: $word');
  expect(lines.where((l) => l.startsWith('result:')), hasLength(1));
  expect(r.exitCode, code);
  if (says != null) expect('${r.stdout}', contains(says));
}

void main() {
  test('starts a run on the branch with the spec, waits for it and prints the verdicts', () {
    final fx = Fx();
    final r = fx.run();
    expectEnd(r, 0, 'all-caught', 'https://github.com/o/r/actions/runs/77');
    expect('${r.stdout}', contains('caught         m'));
    final body = jsonDecode(File('${fx.root.path}/body.json').readAsStringSync()) as Map;
    expect(body['ref'], 'feature');
    expect(body['return_run_details'], isTrue);
    final sent = parseSpec((body['inputs'] as Map)['spec'] as String);
    expect((sent.tests.single, sent.mutants.single.from), ('test/a_test.dart', 'one'));
    expect(fx.log.last, contains('run download 77 -R o/r'));
  });

  group('refused before anything starts:', () {
    final cases = <String, (void Function(Fx), String)>{
      'an uncommitted change': ((fx) => fx.write('work/lib/a.dart', "const a = 'one'; //\n"), 'uncommitted'),
      'a new file that is not committed': ((fx) => fx.write('work/new.txt', 'x'), 'uncommitted'),
      'a commit that is not pushed': ((fx) => fx.git(['commit', '-q', '--allow-empty', '-m', 'x']), 'not the pushed tip'),
      'a branch that was never pushed': ((fx) => fx.git(['checkout', '-q', '-b', 'other']), 'not the pushed tip'),
      'main': ((fx) => fx.git(['checkout', '-q', 'main']), 'feature branch'),
      'no branch': ((fx) => fx.git(['checkout', '-q', '--detach']), 'on no branch'),
      'a private repository': ((fx) => fx.answer('view', '{"nameWithOwner":"o/r","visibility":"PRIVATE"}'), 'not public'),
      'a workflow that is not on main yet': ((fx) => fx.drop('runs_1'), 'is it on main yet'),
      'a spec that is not there': ((fx) => File('${fx.root.path}/spec.json').deleteSync(), 'cannot read'),
      'a spec with a fault': ((fx) => fx.spec(file: 'README.md'), 'must be under'),
      'a code file that is not there': ((fx) => fx.spec(file: 'lib/b.dart'), 'no such file'),
      'a test file that is not there': ((fx) => fx.spec(test: 'test/b_test.dart'), 'no such test file'),
      'a text that is not in the code': ((fx) => fx.spec(from: 'three'), 'exactly once'),
    };
    cases.forEach((what, c) => test(what, () {
          final fx = Fx();
          c.$1(fx);
          expectEnd(fx.run(), 2, 'refused', c.$2);
          expect(fx.started, isFalse);
        }));
  });

  group('without a run id', () {
    test('it takes the one run that is new, not an older one on the same commit', () {
      final fx = Fx();
      fx
        ..answer('start', '')
        ..answer('runs_1', fx.runs([5]))
        ..answer('runs_2', fx.runs([5]))
        ..answer('runs_last', fx.runs([78, 5]));
      expectEnd(fx.run(), 0, 'all-caught', 'actions/runs/78');
    });
    test('none, or two, is an error', () {
      for (final ids in [[5], [78, 79, 5]]) {
        final fx = Fx();
        fx
          ..answer('start', '')
          ..answer('runs_1', fx.runs([5]))
          ..answer('runs_last', fx.runs(ids));
        expectEnd(fx.run(), 4, 'error', '${ids.length - 1} new runs');
      }
    });
  });

  group('never all-caught:', () {
    final cases = <String, (void Function(Fx), int, String, String?)>{
      'a survivor': ((fx) => fx.report(ShardReport(1, 1, const [MutantResult('m', Verdict.survived)])), 1, 'not-all-caught', 'survived       m'),
      'no report': ((fx) => Directory('${fx.root.path}/reports').deleteSync(recursive: true), 4, 'error', 'shard reports'),
      'a report without the mutant': ((fx) => fx.report(ShardReport(1, 1, const [])), 4, 'error', 'exactly the mutants'),
      'a report that cannot be read': ((fx) => fx.write('reports/mutants-report-1/shard-1.json', '{'), 4, 'error', 'unreadable report'),
      'a shard that could not work': ((fx) => fx.report(ShardReport(1, 1, const [], error: 'boom')), 4, 'error', 'shard 1: boom'),
      'a run that failed': ((fx) => fx.answer('run', fx.runState(conclusion: 'failure')), 4, 'error', 'ended with "failure"'),
      'a run on another commit': ((fx) => fx.answer('run', fx.runState(sha: 'abc')), 4, 'error', 'tested abc'),
      'a run that does not end': ((fx) => fx.answer('run', fx.runState(status: 'in_progress', conclusion: null)), 4, 'error', 'still in_progress'),
      'a run that cannot be read': ((fx) => fx.drop('run'), 4, 'error', '10 times in a row'),
      'a start GitHub refuses': ((fx) => fx.drop('start'), 4, 'error', 'did not start the run'),
    };
    cases.forEach((what, c) => test(what, () {
          final fx = Fx();
          c.$1(fx);
          expectEnd(fx.run(), c.$2, c.$3, c.$4);
        }));
  });

  group('the wrapper', () {
    ProcessResult sh(List<String> args, {String? script}) =>
        runSpawn('sh', [script ?? 'scripts/remote_mutants.sh', ...args], why: 'remote_mutants.sh', stdoutEncoding: utf8);

    test('takes one file and none of the test flags', () {
      for (final a in [<String>[], [''], ['--gh'], ['a.json', '--gh', 'x']]) {
        expectEnd(sh(a), 2, 'refused', 'usage:');
      }
    });
    test('passes the result through, and calls any other end an error', () {
      final fx = Fx();
      Directory('${fx.root.path}/s').createSync();
      for (final f in ['remote_mutants.sh', '_dart_bin.sh']) {
        File('scripts/$f').copySync('${fx.root.path}/s/$f');
      }
      for (final (code, want) in [(0, 0), (1, 1), (2, 2), (4, 4)]) {
        fx.write('s/remote_mutants.dart', "import 'dart:io';\nvoid main() { print('result: x'); exit($code); }\n");
        expectEnd(sh(['a.json'], script: '${fx.root.path}/s/remote_mutants.sh'), want, 'x');
      }
      fx.write('s/remote_mutants.dart', 'void main() { nope }\n');
      expectEnd(sh(['a.json'], script: '${fx.root.path}/s/remote_mutants.sh'), 4, 'error');
    });
  });
}
