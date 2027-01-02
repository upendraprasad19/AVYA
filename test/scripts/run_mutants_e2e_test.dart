@Timeout(Duration(minutes: 8))
library;

// test/scripts/run_mutants_e2e_test.dart
//
// scripts/run_mutants.dart in a throwaway checkout, with a stub `flutter` that reads the (broken) code and writes the JSON
// report flutter would write. `dart analyze`, `sh -n`, setsid and kill are real. What the REAL flutter does with the
// self-test spec is proved on GitHub by .github/workflows/mutants.yml itself.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/spawn.dart';

const bom = [0xEF, 0xBB, 0xBF];

/// What the stub does is decided by words in the code: `BREAK` fails test t1 of a_test, `ONCE` fails it the first time only,
/// `HANG` starts a grandchild and never ends. A control comment fails test z of b_test.
class Fx {
  Fx() {
    addTearDown(() => root.deleteSync(recursive: true));
    write('lib/a.dart', "import 'b.dart';\n// é\nint a() => b(1);\nconst w = 'ok';\n");
    // CRLF, a byte order mark and no line end at the end of the file.
    file('lib/b.dart').writeAsBytesSync([...bom, ...utf8.encode('int b(int x) => x;\r\nconst v = \'ü\';')]);
    write('scripts/s.sh', 'echo hi\n');
    write('test/a_test.dart', "import '../lib/a.dart';\nvoid main() => a(); // not s.sh\nconst script = 'scripts/s.sh';\n");
    write('test/b_test.dart', 'void main() {}\n');
    write('stub/flutter', r'''
#!/bin/sh
cd "$(dirname "$0")/.."
files=""; out=""
for a in "$@"; do case "$a" in test/*) files="$files $a" ;; json:*) out="${a#json:}" ;; esac; done
code="$(cat lib/a.dart lib/b.dart scripts/s.sh)"
control=""
for f in lib/a.dart lib/b.dart scripts/s.sh; do grep -q 'mutation control' $f && control="$control $f"; done
case "$code" in *HANG*) sleep 300 & echo "hang $!" >> stub/log; wait ;; esac
echo "run$files |$control" >> stub/log
t1=success; z=success
case "$code" in *BREAK*) t1=failure ;; esac
case "$code" in *ONCE*) [ -f stub/once ] || t1=failure; : > stub/once ;; esac
[ -f stub/red ] && t1=failure
[ -f stub/after ] && [ "$(grep -c '^run ' stub/log)" -gt "$(cat stub/after)" ] && t1=failure
[ -n "$control" ] && z=failure
id=0
{
  echo 'Resolving dependencies...'
  for f in $files; do
    id=$((id + 10))
    echo "{\"type\":\"suite\",\"suite\":{\"id\":$id,\"path\":\"$PWD/$f\"}}"
    n=t1; r=$t1; [ "$f" = test/b_test.dart ] && { n=z; r=$z; }
    echo "{\"type\":\"testStart\",\"test\":{\"id\":$((id + 1)),\"suiteID\":$id,\"name\":\"$n\"}}"
    echo "{\"type\":\"testDone\",\"testID\":$((id + 1)),\"result\":\"$r\",\"skipped\":false}"
    echo "{\"type\":\"testStart\",\"test\":{\"id\":$((id + 2)),\"suiteID\":$id,\"name\":\"other\"}}"
    echo "{\"type\":\"testDone\",\"testID\":$((id + 2)),\"result\":\"success\",\"skipped\":false}"
  done
  echo '{"type":"done"}'
} > "$out"
'''.trimLeft());
    tool('chmod', ['+x', '${root.path}/stub/flutter']);
    before = {for (final f in code) f: file(f).readAsBytesSync()};
  }

  static const code = ['lib/a.dart', 'lib/b.dart', 'scripts/s.sh'];
  final root = Directory(Directory.systemTemp.createTempSync('run_mutants_e2e_').resolveSymbolicLinksSync());
  late final Map<String, List<int>> before;

  File file(String p) => File('${root.path}/$p')..parent.createSync(recursive: true);
  void write(String p, String text) => file(p).writeAsStringSync(text);
  List<String> get log => file('stub/log').existsSync() ? file('stub/log').readAsLinesSync() : const [];

  void tool(String exe, List<String> args) => runSpawn(exe, args, why: 'fixture: $exe');

  void spec(List<(String name, String file, String from, String to)> mutants) => write(
      'spec.json',
      jsonEncode({
        'tests': ['test/a_test.dart', 'test/b_test.dart'],
        'mutants': [for (final m in mutants) {'name': m.$1, 'file': m.$2, 'from': m.$3, 'to': m.$4}],
      }));

  List<String> get cli => [File('scripts/run_mutants.dart').absolute.path];

  ProcessResult run({List<String> flags = const ['--allow-here'], Map<String, String> env = const {}}) => runSpawn(
        dartBin(),
        [...cli, 'run', '--spec', 'spec.json', '--shard', '1', '--out', 'out/shard-1.json', '--flutter', '${root.path}/stub/flutter', ...flags],
        why: 'run_mutants run',
        workingDirectory: root.path,
        extraEnv: env,
        allowControl: env.keys.toSet(),
        stdoutEncoding: utf8,
      );

  ProcessResult check([List<String> more = const []]) => runSpawn(
      dartBin(), [...cli, 'check', '--spec', 'spec.json', '--reports', 'out', ...more],
      why: 'run_mutants check', workingDirectory: root.path, stdoutEncoding: utf8);

  Map<String, dynamic> get report => jsonDecode(file('out/shard-1.json').readAsStringSync()) as Map<String, dynamic>;
  Map<String, String> get verdicts =>
      {for (final r in report['results'] as List) (r as Map)['name'] as String: r['verdict'] as String};

  void expectRestored() {
    for (final f in code) {
      expect(file(f).readAsBytesSync(), before[f], reason: '$f is not what it was, byte for byte');
    }
  }
}

String last(ProcessResult r) => '${r.stdout}'.trimRight().split('\n').last;

void main() {
  test('every kind of verdict, in order, and every byte back', () async {
    final fx = Fx()
      ..spec([
        ('caught', 'lib/a.dart', "'ok'", "'BREAK'"),
        ('caught in the file with a mark and CRLF', 'lib/b.dart', "'ü'", "'BREAK ü'"),
        ('survived', 'lib/a.dart', "'ok'", "'fine'"),
        ('failed once', 'lib/a.dart', "'ok'", "'ONCE'"),
        ('does not compile', 'lib/a.dart', "'ok'", "BREAK"),
        ('an importer does not compile', 'lib/b.dart', 'int b(int x)', 'int b(String BREAK, int x)'),
        ('a script that cannot be read', 'scripts/s.sh', 'echo hi', 'if BREAK'),
        ('a script that can', 'scripts/s.sh', 'echo hi', 'echo BREAK'),
        ('not there', 'lib/a.dart', 'nothing', 'x'),
        ('hangs', 'lib/a.dart', "'ok'", "'HANG'"),
      ]);
    final r = fx.run(flags: ['--allow-here', '--run-ms', '15000']);
    expect(r.exitCode, 0);
    expect(fx.verdicts, {
      'caught': 'caught',
      'caught in the file with a mark and CRLF': 'caught',
      'survived': 'survived',
      'failed once': 'survived',
      'does not compile': 'didNotCompile',
      'an importer does not compile': 'didNotCompile',
      'a script that cannot be read': 'didNotCompile',
      'a script that can': 'caught',
      'not there': 'notApplied',
      'hangs': 'timedOut',
    });
    expect(fx.report['error'], isNull);
    expect(fx.report['reactsToAnyEdit'], ['test/b_test.dart|z|1']);
    fx.expectRestored();

    const both = 'run test/a_test.dart test/b_test.dart |';
    expect(fx.log.take(6), [
      both,
      '$both lib/a.dart lib/b.dart scripts/s.sh',
      both,
      'run test/a_test.dart |',
      'run test/a_test.dart |',
      both,
    ], reason: 'unbroken, one control in EVERY file to be broken, the first mutant, then only the file that failed: again, and on the restored code');
    final notes = {for (final r in fx.report['results'] as List) (r as Map)['name']: (r['notes'] as List).join('\n')};
    expect(notes['a script that can'], contains('test/a_test.dart names s.sh: it runs that file, or only reads its text'));
    expect(notes['caught'], isNot(contains('names')), reason: 'an import is no text');

    final hung = fx.log.lastWhere((l) => l.startsWith('hang ')).split(' ').last;
    // A killed process ends a moment after the signal, later on a busy machine.
    bool alive() => runSpawn('ps', ['-o', 'stat=', '-p', hung], why: 'the grandchild').stdout.toString().contains(RegExp('[^Z\\s]'));
    for (var i = 0; i < 50 && alive(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    expect(alive(), isFalse,
        reason: 'the process flutter had started must die with it');

    final c = fx.check();
    expect(c.exitCode, 0);
    expect(last(c), 'result: not-all-caught');
    expect('${c.stdout}', contains('reacts to any edit, not counted: test/b_test.dart|z|1'));
  });

  test('all caught, and a check against expected verdicts', () {
    final fx = Fx()..spec([('m', 'lib/a.dart', "'ok'", "'BREAK'")]);
    expect(fx.run(flags: ['--allow-here']).exitCode, 0);
    expect(last(fx.check()), 'result: all-caught');
    fx.write('want.json', '{"m":"caught"}');
    final good = fx.check(['--expect', 'want.json']);
    expect((good.exitCode, last(good)), (0, 'result: as-expected'));
    fx.write('want.json', '{"m":"survived"}');
    final bad = fx.check(['--expect', 'want.json']);
    expect((bad.exitCode, last(bad)), (1, 'result: error (expected {m: survived}, got {m: caught})'));
  });

  test('refuses outside GitHub and touches nothing; on GitHub it runs', () {
    final fx = Fx()..spec([('m', 'lib/a.dart', "'ok'", "'BREAK'")]);
    final r = fx.run(flags: const []);
    expect(r.exitCode, 2);
    expect('${r.stderr}', contains('it runs on GitHub only'));
    expect(fx.log, isEmpty);
    expect(fx.run(flags: const [], env: {'GITHUB_ACTIONS': 'true'}).exitCode, 0);
    expect(fx.verdicts, {'m': 'caught'});
  });

  test('a test that starts to fail after some runs is no proof (code review, finding 2)', () {
    final fx = Fx()
      ..spec([('harmless', 'lib/a.dart', "'ok'", "'fine'")])
      ..write('stub/after', '2');
    expect(fx.run(flags: ['--allow-here']).exitCode, 0);
    expect(fx.verdicts, {'harmless': 'survived'});
    expect('${fx.check().stdout}', contains('fails on the restored code too: test/a_test.dart|t1|1'));
  });

  test('the shell of a script is the one its first line names', () {
    final fx = Fx();
    fx.write('scripts/s.sh', '#!/usr/bin/env bash\necho hi\n');
    fx.spec([('no bash', 'scripts/s.sh', 'echo hi', '( ) BREAK'), ('bash only', 'scripts/s.sh', 'echo hi', 'a=(1 2) # BREAK')]);
    expect(fx.run(flags: ['--allow-here']).exitCode, 0);
    expect(fx.verdicts, {'no bash': 'didNotCompile', 'bash only': 'caught'});
  });

  test('the time the job spent before the runner counts', () {
    final fx = Fx()..spec([('m', 'lib/a.dart', "'ok'", "'BREAK'")]);
    final started = DateTime.now().subtract(const Duration(minutes: 54)).millisecondsSinceEpoch ~/ 1000;
    expect(fx.run(flags: ['--allow-here', '--run-ms', '4000', '--started', '$started']).exitCode, 0);
    expect(fx.verdicts, {'m': 'notRun'});
  });

  test('without the time for three more runs a mutant is not started', () {
    final fx = Fx()..spec([('m', 'lib/a.dart', "'ok'", "'BREAK'")]);
    expect(fx.run(flags: ['--allow-here', '--run-ms', '4000', '--job-ms', '180000']).exitCode, 0);
    expect(fx.verdicts, {'m': 'notRun'});
    expect(fx.log, hasLength(2), reason: 'the unbroken run and the control only');
    expect(last(fx.check()), 'result: not-all-caught');
  });

  test('a red unbroken run ends the shard with an error, and the check says error', () {
    final fx = Fx()
      ..spec([('m', 'lib/a.dart', "'ok'", "'BREAK'")])
      ..write('stub/red', '');
    expect(fx.run().exitCode, 0, reason: 'a red job would hold a merge back; the report says what is wrong');
    expect(fx.report['error'], contains('on the unbroken code these tests fail: test/a_test.dart|t1|1'));
    expect(fx.log, hasLength(1));
    final c = fx.check();
    expect((c.exitCode, last(c)), (0, 'result: error'));
    fx.write('want.json', '{}');
    expect(fx.check(['--expect', 'want.json']).exitCode, 1, reason: 'the self-test must be red on an error');
  });

  test('a file or test that is not there is an error, not a verdict', () {
    final fx = Fx()..spec([('m', 'lib/none.dart', 'a', 'b')]);
    expect(fx.run().exitCode, 0);
    expect(fx.report['error'], contains('no such file: lib/none.dart'));
    fx
      ..spec([('m', 'lib/a.dart', "'ok'", "'BREAK'")])
      ..file('test/b_test.dart').deleteSync();
    expect(fx.run().exitCode, 0);
    expect(fx.report['error'], contains('no such test file: test/b_test.dart'));
    expect(fx.log, isEmpty);
  });

  test('a job that dies keeps the verdicts it already had', () async {
    final fx = Fx()..spec([('first', 'lib/a.dart', "'ok'", "'BREAK'"), ('second', 'lib/a.dart', "'ok'", "'HANG'")]);
    final p = await startSpawn(
        dartBin(),
        [...fx.cli, 'run', '--spec', 'spec.json', '--shard', '1', '--out', 'out/shard-1.json', '--flutter',
          '${fx.root.path}/stub/flutter', '--allow-here'],
        workingDirectory: fx.root.path);
    final out = p.stdout.transform(utf8.decoder).join();
    final err = p.stderr.transform(utf8.decoder).join();
    final clock = Stopwatch()..start();
    while (!fx.log.any((l) => l.startsWith('hang ')) && clock.elapsed < const Duration(minutes: 3)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    p.kill(ProcessSignal.sigkill);
    final code = await p.exitCode;
    fx.tool('kill', [fx.log.last.split(' ').last]);
    reportSpawn(code, await out, await err, 'a runner that is killed');
    expect(fx.verdicts, {'first': 'caught'});
    final c = fx.check();
    expect((c.exitCode, last(c)), (0, 'result: error'));
    expect('${c.stdout}', contains('exactly the mutants'));
  });
}
