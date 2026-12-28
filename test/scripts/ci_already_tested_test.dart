@Timeout(Duration(minutes: 4))
library;

// test/scripts/ci_already_tested_test.dart
//
// scripts/ci_already_tested{,_lib}.dart (docs/plans/main-tested-once.md): may a push to `main` skip the unit tests because its
// pull request ran them green on the same content? A wrong "yes" leaves `main` green on tests nobody ran, so each condition
// is broken ALONE here, in the pure rule and in the command over a real git repository with a stub `gh`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/ci_already_tested_lib.dart';
import '../../scripts/land_pr_lib.dart' show sweepsRan, sweepsSkipped, sweepsUnknown;
import '../../scripts/safe_pr_merge_lib.dart' show requiredSuccessJobs;
import '../helpers/spawn.dart';

var _id = 0;
Map<String, dynamic> check(String name, {String status = 'completed', String? conclusion = 'success', int? id}) =>
    {'id': id ?? ++_id, 'name': name, 'status': status, 'conclusion': conclusion, 'app': {'slug': 'github-actions'}};
String leg(int n, [int of = 5]) => 'Unit Tests sweep shard $n/$of';
List<Map<String, dynamic>> green({Iterable<int> legs = const [1, 2, 3, 4, 5]}) =>
    [for (final j in requiredSuccessJobs) check(j), for (final n in legs) check(leg(n))];

PushedCommit commit({List<String> parents = const ['p1', 'p2'], String tree = 't', String? second = 't', bool ancestor = true}) =>
    PushedCommit(sha: 'm', parents: parents, tree: tree, secondParentTree: second, firstIsAncestorOfSecond: ancestor);

Map<String, Object?> pull(
        {Object? merged = '2026-12-24', String commit = 'm', String base = 'main', String head = 'p2', Object? repo = 'o/r'}) =>
    {
      'number': 7,
      'merged_at': merged,
      'merge_commit_sha': commit,
      'base': {'ref': base},
      'head': {'sha': head, 'repo': repo == null ? null : {'full_name': repo}},
    };

void main() {
  group('the content', () {
    test('a merge of a branch that held the latest main', () => expect(contentProblem(commit(), before: 'p1'), isNull));
    final bad = <String, (PushedCommit, String, String)>{
      'one parent (a squash, a commit by hand)': (commit(parents: ['p1'], second: null), 'p1', '1 parent(s)'),
      'three parents': (commit(parents: ['p1', 'p2', 'p3']), 'p1', '3 parent(s)'),
      'several commits in one push': (commit(), 'p0', 'more than one commit'),
      'main moved after the test': (commit(ancestor: false), 'p1', 'did not hold the latest main'),
      'a merge that adds something of its own': (commit(tree: 'x'), 'p1', 'not the pull request head'),
      'a tree that could not be read': (commit(tree: '', second: ''), 'p1', 'not the pull request head'),
    };
    bad.forEach((what, c) => test('no: $what', () => expect(contentProblem(c.$1, before: c.$2), contains(c.$3))));
  });

  group('the pull request', () {
    test('merged as this commit, into main', () => expect(pullProblem([pull()], commit(), repo: 'o/r'), isNull));
    final bad = <String, (Object?, String)>{
      'no list': ({'message': 'x'}, 'did not say'),
      'none': (<Object>[], '0 pull requests'),
      'two': ([pull(), pull()], '2 pull requests'),
      'garbage in the list': ([7], 'could not be read'),
      'not merged': ([pull(merged: null)], 'not merged as this commit'),
      'merged as another commit': ([pull(commit: 'z')], 'not merged as this commit'),
      'another base': ([pull(base: 'develop')], 'not into main'),
      'another head': ([pull(head: 'z')], 'another head'),
      'a fork': ([pull(repo: 'x/r')], 'another repository'),
      'a deleted fork': ([pull(repo: null)], 'another repository'),
    };
    bad.forEach((what, c) => test('no: $what', () => expect(pullProblem(c.$1, commit(), repo: 'o/r'), contains(c.$2))));
  });

  group('the checks', () {
    (bool, bool) decide(List<Map<String, dynamic>>? runs, String sweeps) {
      final t = decideTested(checkRuns: runs, sweeps: sweeps);
      expect(t.reason, isNotEmpty);
      return (t.core, t.sweeps);
    }

    test('green with the sweeps, green without them', () {
      expect(decide(green(), sweepsRan), (true, true));
      expect(decide(green(), sweepsSkipped), (true, false));
      expect(decide(green(), sweepsUnknown), (true, false));
    });
    test('no: unread, empty, a required check missing, red, or still running; the sweeps never alone', () {
      expect(decide(null, sweepsRan), (false, false));
      expect(decide([], sweepsRan), (false, false));
      for (final j in requiredSuccessJobs) {
        final others = green().where((r) => r['name'] != j).toList();
        expect(decide(others, sweepsRan), (false, false), reason: '$j missing');
        expect(decide([...others, check(j, conclusion: 'failure')], sweepsRan), (false, false), reason: '$j red');
        expect(decide([...others, check(j, status: 'in_progress', conclusion: null)], sweepsRan), (false, false), reason: '$j running');
      }
    });
    test('the sweeps count only when all legs of the matrix are there', () {
      expect(decide(green(legs: [1, 2, 3, 5]), sweepsRan), (true, false));
      expect(decide(green(legs: []), sweepsRan), (true, false));
      expect(decide([...green(), check(leg(1, 6))], sweepsRan), (true, false), reason: 'two matrix sizes');
      expect(decide([...green(), check('Unit Tests sweep shard')], sweepsRan), (true, true), reason: 'not a leg: no number after it');
      expect(decide([...green(), check(leg(2), id: 9999)], sweepsRan), (true, true), reason: 'a second attempt of a leg');
    });
  });

  group('the command', () {
    late Directory root;
    late String main_;
    late String head;
    String git(List<String> a) {
      final r = runSpawn('git', a, why: 'fixture: git ${a.join(' ')}', workingDirectory: '${root.path}/w');
      expect(r.exitCode, 0);
      return '${r.stdout}'.trim();
    }

    void write(String p, String t) => File('${root.path}/$p').writeAsStringSync(t);
    void answers({String? pulls, List<Map<String, dynamic>>? checks, String sweep = 'success'}) {
      final c = checks ?? green();
      write('pulls', pulls ?? jsonEncode([pull(commit: git(['rev-parse', 'HEAD']), head: head)]));
      write('checks', jsonEncode({'total_count': c.length, 'check_runs': c}));
      write('job', jsonEncode({'steps': [{'name': "Run this shard's whole sweep files", 'conclusion': sweep}]}));
    }

    setUp(() {
      root = Directory.systemTemp.createTempSync('ci_already_tested_');
      Directory('${root.path}/w').createSync();
      addTearDown(() => root.deleteSync(recursive: true));
      git(['init', '-q', '-b', 'main']);
      git(['config', 'user.email', 't@example.com']);
      git(['config', 'user.name', 'T']);
      write('w/a', '1');
      git(['add', '-A']);
      git(['commit', '-q', '-m', 'one']);
      main_ = git(['rev-parse', 'HEAD']);
      git(['checkout', '-q', '-b', 'feature']);
      write('w/a', '2');
      git(['commit', '-q', '-am', 'two']);
      head = git(['rev-parse', 'HEAD']);
      git(['checkout', '-q', 'main']);
      git(['merge', '-q', '--no-ff', '-m', 'merge', 'feature']);
      write('gh', r'''
#!/bin/sh
d="$(dirname "$0")"
echo "$*" >> "$d/log"
case "$*" in
  *pulls*) [ -f "$d/late" ] && { rm "$d/late"; echo '[]'; exit 0; }; cat "$d/pulls" ;;
  *check-runs*) cat "$d/checks" ;;
  *actions/jobs*) cat "$d/job" ;;
esac
'''.trimLeft());
      runSpawn('chmod', ['+x', '${root.path}/gh'], why: 'fixture: chmod');
      answers();
    });

    (String, String) run({Map<String, String> env = const {}, List<String> flags = const []}) {
      final e = {'GITHUB_REPOSITORY': 'o/r', 'GITHUB_SHA': git(['rev-parse', 'HEAD']), 'PUSH_BEFORE': main_,
        'GITHUB_STEP_SUMMARY': '${root.path}/summary', ...env};
      final retries = lostStatusRetriesSeen;
      final r = runSpawn(dartBin(), [File('scripts/ci_already_tested.dart').absolute.path, '--gh', '${root.path}/gh', '--retry-ms', '10', ...flags],
          why: 'ci_already_tested', workingDirectory: '${root.path}/w', extraEnv: e, allowControl: e.keys.toSet());
      expect(r.exitCode, 0, reason: 'it never fails the job');
      final summary = File('${root.path}/summary');
      // The runner sometimes loses the exit status, and the helper runs the command again: each run writes its line.
      expect(summary.readAsStringSync().trim().split('\n'), List.filled(1 + lostStatusRetriesSeen - retries, '${r.stderr}'.trim()),
          reason: 'the reason is in the job summary on every path');
      summary.deleteSync();
      return ('${r.stdout}', '${r.stderr}');
    }

    const yes = 'core=true\nsweeps=true\n', no = 'core=false\nsweeps=false\n';

    test('yes for a green, synced merge; without the sweeps when they were out of scope', () {
      expect(run().$1, yes);
      expect(File('${root.path}/log').readAsStringSync(), contains('repos/o/r/commits/$head/check-runs --paginate'));
      answers(sweep: 'skipped');
      expect(run().$1, 'core=true\nsweeps=false\n');
    });
    test('asks once more when GitHub does not know the pull request yet', () {
      write('late', '');
      expect(run().$1, yes);
    });
    test('no, with the reason, when anything is off', () {
      void expectNo(String reason, {Map<String, String> env = const {}, List<String> flags = const []}) {
        final r = run(env: env, flags: flags);
        expect(r.$1, no, reason: reason);
        expect(r.$2, contains(reason));
      }

      expectNo('CI_ALWAYS_TEST_MAIN', env: {'CI_ALWAYS_TEST_MAIN': '1'});
      expectNo('event could not be read', env: {'PUSH_BEFORE': ''});
      expectNo('more than one commit', env: {'PUSH_BEFORE': head});
      expectNo('git rev-list', env: {'GITHUB_SHA': 'f' * 40});
      answers(pulls: '[]');
      expectNo('0 pull requests');
      answers(pulls: '<html>');
      expectNo('FormatException');
      answers(checks: green().where((r) => r['name'] != 'Unit Tests').toList());
      expectNo('not green');
      write('checks', '{"total_count":99,"check_runs":[]}');
      expectNo('total_count');
      answers();
      write('gh', '#!/bin/sh\nexit 1\n');
      expectNo('gh api');
      write('gh', '#!/bin/sh\nexec sleep 20\n');
      final clock = Stopwatch()..start();
      expectNo('no answer in time', flags: ['--limit-ms', '1500']);
      expect(clock.elapsed, lessThan(const Duration(seconds: 15)), reason: 'it does not wait for the hanging child');
      File('${root.path}/gh').deleteSync();
      expectNo('ProcessException');
    });
    test('no when git cannot answer the ancestor question (status 128 is not "yes")', () {
      Directory('${root.path}/bin').createSync();
      final real = '${runSpawn('which', ['git'], why: 'fixture: where git is').stdout}'.trim();
      write('bin/git', '#!/bin/sh\n[ "\$1" = merge-base ] && exit 128\nexec $real "\$@"\n');
      runSpawn('chmod', ['+x', '${root.path}/bin/git'], why: 'fixture: chmod');
      final r = run(env: {'PATH': '${root.path}/bin:${Platform.environment['PATH']}'});
      expect(r.$1, no);
      expect(r.$2, contains('did not hold the latest main'));
    });
    test('the time limit of the real call is one minute, inside the five of the job', () {
      expect(File('scripts/ci_already_tested.dart').readAsStringSync(), contains("_ms(args, '--limit-ms', 60000)"));
    });
    test('no for a merge onto a main that moved, and for a merge that adds something', () {
      git(['checkout', '-q', '-b', 'late', main_]);
      write('w/b', '1');
      git(['add', '-A']);
      git(['commit', '-q', '-m', 'late']);
      git(['checkout', '-q', 'main']);
      final before = git(['rev-parse', 'HEAD']);
      git(['merge', '-q', '--no-ff', '-m', 'm2', 'late']);
      expect(run(env: {'PUSH_BEFORE': before}).$2, contains('did not hold the latest main'));
      git(['reset', '-q', '--hard', main_]);
      git(['merge', '-q', '--no-ff', '--no-commit', 'feature']);
      write('w/evil', '1');
      git(['add', '-A']);
      git(['commit', '-q', '-m', 'evil']);
      expect(run().$2, contains("not the pull request head's content"));
    });
  });
}
