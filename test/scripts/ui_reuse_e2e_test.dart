@Timeout(Duration(minutes: 4))
library;

// The reuse gate as a process, in a git repository of its own: which code it compares with, and what
// it answers.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/script_closure_fixture.dart';
import '../helpers/spawn.dart';

const _raw = 'void f(c, b) => showDialog(context: c, builder: b);\n';

void main() {
  late String repoRoot, repo, tools;
  late Directory tmp;
  var n = 0;

  String git(List<String> args) {
    final r = runSpawn('git', ['-c', 'user.name=t', '-c', 'user.email=t@t', ...args],
        why: 'ui_reuse fixture: git ${args.join(' ')}',
        workingDirectory: repo, stdoutEncoding: utf8, stderrEncoding: utf8);
    expect(r.exitCode, 0, reason: 'git $args\n${r.stdout}\n${r.stderr}');
    return (r.stdout as String).trim();
  }

  void file(String path, String text) => File('$repo/lib/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  String commit(String message) {
    git(['add', '-A']);
    git(['commit', '-q', '--allow-empty', '-m', message]);
    return git(['rev-parse', 'HEAD']);
  }

  /// What `git fetch` leaves behind.
  void origin(String commit) => git(['update-ref', 'refs/remotes/origin/main', commit]);

  String script() {
    if (!Directory(tools).existsSync()) { // file-only: the folder of a copied script
      Directory(tools).createSync(recursive: true);
      copyScriptClosure(repoRoot, tools, ['scripts/check_ui_reuse.dart']);
    }
    return '$tools/scripts/check_ui_reuse.dart';
  }

  ({int exitCode, String out}) gate({bool ci = false, String? before, String? event, String? approved, bool stage = true}) {
    if (stage) git(['add', '-A']);
    if (event != null) File('${tmp.path}/event.json').writeAsStringSync(event);
    final r = runSpawn(dartBin(), [script()],
        why: 'the reuse gate',
        workingDirectory: repo,
        extraEnv: {
          if (ci) 'GITHUB_ACTIONS': 'true',
          if (before != null) 'PUSH_BEFORE': before,
          if (approved != null) 'REUSE_GATE_APPROVED': approved,
          if (event != null) ...{
            'GITHUB_EVENT_NAME': 'push',
            'GITHUB_EVENT_PATH': '${tmp.path}/event.json',
          },
        },
        allowControl: const {'GITHUB_ACTIONS', 'PUSH_BEFORE', 'REUSE_GATE_APPROVED', 'GITHUB_EVENT_NAME', 'GITHUB_EVENT_PATH'},
        stdoutEncoding: utf8,
        stderrEncoding: utf8);
    return (exitCode: r.exitCode, out: '${r.stdout}\n${r.stderr}');
  }

  void passes(({int exitCode, String out}) r) {
    expect(r.exitCode, 0, reason: r.out);
    expect(r.out, contains('PASS'), reason: r.out);
  }

  void refuses(({int exitCode, String out}) r, String what) {
    expect(r.exitCode, 1, reason: r.out);
    expect(r.out, contains(what), reason: r.out);
  }

  setUpAll(() {
    repoRoot = Directory.current.path;
    tmp = Directory.systemTemp.createTempSync('ui_reuse_');
    tools = '${tmp.path}/tools';
  });
  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } on FileSystemException {
      // deliberately ignored: cleanup must not mask the real failure
    }
  });

  /// main with two raw dialogs, both reachable, and a branch on it.
  setUp(() {
    repo = '${tmp.path}/r${n++}';
    Directory(repo).createSync(recursive: true);
    git(['init', '-q', '-b', 'main', '.']);
    file('main.dart', "import 'a.dart';\nimport 'b.dart';\n");
    file('a.dart', _raw);
    file('b.dart', _raw);
    origin(commit('start'));
    git(['checkout', '-q', '-b', 'work']);
  });

  test('local: one more is refused, and the answer names the file and the shared piece', () {
    passes(gate());
    file('a.dart', '$_raw$_raw');
    final r = gate();
    refuses(r, 'raw dialog: 2 -> 3');
    expect(r.out, allOf(contains('+1  lib/a.dart'), contains('wardConfirm')));
    commit('it is the same once committed');
    refuses(gate(), 'raw dialog: 2 -> 3');
  });

  test('local: what is staged is judged, not the unfinished work beside it', () {
    file('a.dart', '$_raw$_raw');
    passes(gate(stage: false));
    git(['add', '-A']);
    file('a.dart', '');
    final r = gate(stage: false);
    refuses(r, 'raw dialog: 2 -> 3');
    expect(r.out, contains('what is staged'));
  });

  test('local: a merge with open conflicts is judged on the files as they are', () {
    file('a.dart', '$_raw// ours\n');
    commit('ours');
    git(['checkout', '-q', 'main']);
    file('a.dart', '$_raw// theirs\n');
    origin(commit('theirs'));
    git(['checkout', '-q', 'work']);
    final m = runSpawn('git', ['-c', 'user.name=t', '-c', 'user.email=t@t', 'merge', 'main'],
        why: 'a merge that conflicts', workingDirectory: repo);
    expect(m.exitCode, isNot(0));
    file('a.dart', '$_raw$_raw');
    final r = gate(stage: false);
    refuses(r, 'raw dialog: 2 -> 3');
    expect(r.out, allOf(contains('NOTE: what is staged cannot be read'), contains('the files on disk)')));
  });

  test('local: a moved one passes and is named, a removed one passes', () {
    File('$repo/lib/b.dart').writeAsStringSync('');
    file('c.dart', _raw);
    final r = gate();
    passes(r);
    expect(r.out, contains('NOTE: raw dialog, same total, other place: lib/c.dart'));
    File('$repo/lib/c.dart').deleteSync();
    passes(gate());
  });

  test('local, main coming in: the branch answers for its own rise only', () {
    git(['checkout', '-q', 'main']);
    file('b.dart', '$_raw$_raw'); // main rose while the gate only warned
    origin(commit('main rose'));
    git(['checkout', '-q', 'work']);
    file('main.dart', "import 'a.dart';\nimport 'b.dart';\n\n");
    commit('work');
    git(['merge', '-q', '--no-commit', '--no-ff', 'main']);
    passes(gate());
    file('a.dart', '$_raw$_raw');
    refuses(gate(), 'raw dialog: 3 -> 4');
  });

  test('local, main coming in lower: it does not hide the branch\'s rise', () {
    git(['checkout', '-q', 'main']);
    file('b.dart', '');
    origin(commit('main fell'));
    git(['checkout', '-q', 'work']);
    file('a.dart', '$_raw$_raw');
    commit('work rose');
    git(['merge', '-q', '--no-commit', '--no-ff', 'main']);
    refuses(gate(), 'raw dialog: 1 -> 2');
  });

  test('CI, a merge commit: compared with main, whatever origin/main says', () {
    final start = git(['rev-parse', 'HEAD']);
    file('a.dart', '$_raw$_raw');
    commit('work rose');
    git(['checkout', '-q', 'main']);
    git(['merge', '-q', '--no-ff', '-m', 'PR', 'work']);
    origin(git(['rev-parse', 'HEAD']));
    refuses(gate(ci: true), 'raw dialog: 2 -> 3');
    git(['reset', '-q', '--hard', start]);
    git(['checkout', '-q', '-B', 'work2']);
    file('a.dart', '');
    commit('work fell');
    git(['checkout', '-q', 'main']);
    git(['merge', '-q', '--no-ff', '-m', 'PR', 'work2']);
    passes(gate(ci: true));
  });

  test('CI, commits pushed straight to main: compared with where the push began', () {
    final start = git(['rev-parse', 'HEAD']);
    file('a.dart', '$_raw$_raw');
    commit('rose');
    final tip = commit('and one more commit');
    origin(tip);
    refuses(gate(ci: true, before: start), 'raw dialog: 2 -> 3');
    passes(gate(ci: true)); // nobody says where it began: the parent
    final lost = gate(ci: true, before: 'a' * 40);
    refuses(lost, 'could not be read');
  });

  test('CI, a push as GitHub describes it: every commit of it counts', () {
    final start = git(['rev-parse', 'HEAD']);
    file('a.dart', '$_raw$_raw');
    commit('rose');
    commit('and one more commit');
    refuses(gate(ci: true, event: '{"before":"$start"}'), 'raw dialog: 2 -> 3');
    for (final silent in ['{"before":"${'0' * 40}"}', '{"ref":"refs/heads/main"}', '{"before":7}', '[]', 'not json']) {
      passes(gate(ci: true, event: silent)); // the parent
    }
    // The last commit of the push is itself a merge: the ones before it count too.
    git(['checkout', '-q', '-b', 'side', start]);
    commit('side');
    git(['checkout', '-q', 'work']);
    git(['merge', '-q', '--no-ff', '-m', 'side in', 'side']);
    refuses(gate(ci: true, event: '{"before":"$start"}'), 'raw dialog: 2 -> 3');
  });

  test('a path with other letters is the same path on both sides', () {
    git(['checkout', '-q', 'main']);
    file('ü/é.dart', _raw);
    origin(commit('letters'));
    git(['checkout', '-q', '-B', 'work']);
    final r = gate();
    passes(r);
    expect(r.out, isNot(contains('NOTE')));
  });

  test('an unused file is refused in CI and only counted here', () {
    file('dead.dart', '');
    commit('a file nobody uses');
    final here = gate();
    passes(here);
    expect(here.out, contains('unusedFile 1'));
    git(['checkout', '-q', 'main']);
    git(['merge', '-q', '--no-ff', '-m', 'PR', 'work']);
    refuses(gate(ci: true), 'file the app cannot reach: 0 -> 1');
  });

  test('nothing to compare with: skipped here, refused in CI', () {
    git(['update-ref', '-d', 'refs/remotes/origin/main']);
    final here = gate();
    expect(here.exitCode, 0, reason: here.out);
    expect(here.out, contains('SKIP'));
    git(['checkout', '-q', '--orphan', 'alone']);
    commit('no parent');
    refuses(gate(ci: true), 'could not be read');
  });

  test('a tree without lib/main.dart is refused, never passed', () {
    File('$repo/lib/main.dart').deleteSync();
    refuses(gate(), 'no lib/main*.dart');
  });

  test('an approved rise passes with its reason, for that many of that kind, in that PR alone', () {
    file('a.dart', '$_raw$_raw');
    for (final no in ['', 'dialog', 'dialog +1:', 'sheet +1: another kind', 'dialog +0: none']) {
      refuses(gate(approved: no), 'raw dialog: 2 -> 3');
    }
    final here = gate(approved: 'dialog +1: old one back');
    passes(here);
    expect(here.out, contains('APPROVED: raw dialog: 2 -> 3. old one back'));
    commit('back\n\nreuse-gate-approved: dialog +1: old one back');
    passes(gate()); // the next commit of the branch needs nothing
    file('b.dart', '$_raw$_raw');
    refuses(gate(), 'raw dialog: 2 -> 4'); // and gets nothing for free
    git(['reset', '-q', '--hard']);
    git(['checkout', '-q', 'main']);
    git(['merge', '-q', '--no-ff', '-m', 'PR', 'work']);
    final r = gate(ci: true);
    passes(r);
    expect(r.out, contains('::warning::[ui-reuse] APPROVED: raw dialog: 2 -> 3. old one back'));
    // The next PR starts from there: the line is not in it.
    origin(git(['rev-parse', 'HEAD']));
    git(['checkout', '-q', '-b', 'next']);
    file('b.dart', '$_raw$_raw');
    refuses(gate(), 'raw dialog: 3 -> 4');
    commit('more');
    git(['checkout', '-q', 'main']);
    git(['merge', '-q', '--no-ff', '-m', 'PR', 'next']);
    refuses(gate(ci: true, approved: 'dialog +1: means nothing in CI'), 'raw dialog: 3 -> 4');
  });

  test('a path too long for a tar field is read, staged and at the base', () {
    final long = '${'a' * 110}.dart';
    file(long, _raw);
    git(['add', '-A']);
    File('$repo/lib/$long').deleteSync();
    final r = gate(stage: false);
    refuses(r, 'raw dialog: 2 -> 3');
    expect(r.out, allOf(contains('lib/$long'), isNot(contains('NOTE'))));
    origin(commit('only the staged deletion is new'));
    file(long, _raw);
    file('short.dart', '');
    origin(commit('main has it'));
    passes(gate());
    file('short.dart', _raw);
    final s = gate();
    refuses(s, 'raw dialog: 3 -> 4');
    expect(s.out, contains('+1  lib/short.dart'));
  });

  test('a worktree without lib/ on disk is judged on what is staged', () {
    Directory('$repo/lib').deleteSync(recursive: true);
    passes(gate(stage: false));
  });
}
