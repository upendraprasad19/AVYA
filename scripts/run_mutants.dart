// scripts/run_mutants.dart
//
// Runs deliberate breaks ("mutants") against chosen test files and says which ones a test noticed. Runs on GitHub's
// machines only (.github/workflows/mutants.yml); start it with `sh scripts/remote_mutants.sh <spec.json>`.
// Plan and verdict table: docs/plans/remote-tests.md. The decisions are pure: scripts/run_mutants_lib.dart.
//
// Usage:
//   dart scripts/run_mutants.dart plan  --spec <file>                          prints {"shard":[1,..],"total":[n]}
//   dart scripts/run_mutants.dart run   --spec <file> --shard <i> --out <file> [--flutter <bin>] [--dart <bin>]
//                                                                              [--started <epoch s>] [--job-ms <n>] [--run-ms <n>] (tests)
//   dart scripts/run_mutants.dart check --spec <file> --reports <dir> [--expect <file>]
//
// `run` EDITS the checkout it is started in, so it refuses unless GITHUB_ACTIONS=true; a test passes --allow-here in its
// own throwaway repository. Never use --allow-here in a session's worktree.
//
// Exit: 0 the command did its work, whatever the verdicts and also when `run` could not work: the report then carries the
// reason, and `check` prints `result: error`. 1 `check --expect` found another answer than expected. 2 refused. A red job
// would hold a merge back (safe_pr_merge judges every check on the commit), and a report is what a person reads.
//
// Run it with plain `dart`, not `dart run`: the latter prints a build-hooks line on stdout (see ci_test_partition.dart).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'run_mutants_lib.dart';

const _jobMinutes = 55; // of the workflow's 60
const _maxRun = Duration(minutes: 10);
const _baselineLimit = Duration(minutes: 20);

Never _refuse(String why) {
  stderr.writeln('run_mutants: refused: $why');
  exit(2);
}

String? _value(List<String> args, String flag) {
  final i = args.indexOf(flag);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
}

String _need(List<String> args, String flag) => _value(args, flag) ?? _refuse('$flag is missing');

Future<void> main(List<String> args) async {
  if (args.isEmpty) _refuse('usage: plan | run | check');
  final MutantSpec spec;
  try {
    spec = parseSpec(File(_need(args, '--spec')).readAsStringSync());
  } on SpecError catch (e) {
    _refuse(e.message);
  } on FileSystemException catch (e) {
    _refuse('cannot read the spec: ${e.message}');
  }
  final total = shardCount(spec.mutants.length);
  switch (args.first) {
    case 'plan':
      stdout.writeln(jsonEncode({'shard': [for (var i = 1; i <= total; i++) i], 'total': [total]}));
    case 'run':
      final shard = int.tryParse(_need(args, '--shard')) ?? 0;
      if (shard < 1 || shard > total) _refuse('--shard must be 1 to $total');
      if (Platform.environment['GITHUB_ACTIONS'] != 'true' && !args.contains('--allow-here')) {
        _refuse('this breaks files in the current checkout; it runs on GitHub only (sh scripts/remote_mutants.sh)');
      }
      final started = int.tryParse(_value(args, '--started') ?? '');
      final run = _Run(spec, shard, total, _need(args, '--out'), _value(args, '--flutter') ?? 'flutter',
          _value(args, '--dart') ?? Platform.resolvedExecutable,
          Duration(milliseconds: int.tryParse(_value(args, '--job-ms') ?? '') ?? _jobMinutes * 60000),
          Duration(milliseconds: int.tryParse(_value(args, '--run-ms') ?? '') ?? _maxRun.inMilliseconds),
          started == null ? Duration.zero : DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(started * 1000)));
      await run.go();
      exit(0);
    case 'check':
      final want = _value(args, '--expect');
      exit(_check(spec, _need(args, '--reports'), want) || want == null ? 0 : 1);
    default:
      _refuse('usage: plan | run | check');
  }
}

/// Prints one line per mutant and the result; with [expectPath] (`{"name": "verdict"}`) compares instead of judging.
bool _check(MutantSpec spec, String dir, String? expectPath) {
  final reports = decodeReports([
    for (final f in Directory(dir).listSync(recursive: true).whereType<File>())
      if (f.path.endsWith('.json')) f.readAsStringSync(),
  ], stdout.writeln);
  reportLines(reports).forEach(stdout.writeln);
  final problem = runProblem(spec, reports);
  if (problem != null) {
    stdout.writeln('problem: $problem');
    stdout.writeln('result: error');
    return false;
  }
  if (expectPath != null) {
    final expected = Map<String, dynamic>.from(jsonDecode(File(expectPath).readAsStringSync()) as Map);
    final got = {for (final r in reports) for (final m in r.results) m.name: m.verdict.name};
    final same = expected.length == got.length && expected.entries.every((e) => got[e.key] == e.value);
    stdout.writeln(same ? 'result: as-expected' : 'result: error (expected $expected, got $got)');
    return same;
  }
  stdout.writeln('result: ${allCaught(spec, reports) ? 'all-caught' : 'not-all-caught'}');
  return true;
}

class _TestRun {
  final TestReport? report; // null when the run was killed
  final Duration took;
  const _TestRun(this.report, this.took);
}

class _Run {
  _Run(this.spec, this.shard, this.total, this.outPath, this.flutter, this.dart, this.jobLimit, this.maxRun, this.before);
  final MutantSpec spec;
  final int shard;
  final int total;
  final String outPath;
  final String flutter;
  final String dart;
  final Duration jobLimit;
  final Duration maxRun;

  /// Job time already spent before this process started: checkout, Flutter, packages.
  final Duration before;

  final clock = Stopwatch()..start();
  final results = <MutantResult>[];
  final originals = <String, List<int>>{};
  List<String> reacts = const [];
  late final Directory tmp = Directory.systemTemp.createTempSync('mutants_');
  var _seq = 0;

  void _write({String? error}) {
    final out = File(outPath)..parent.createSync(recursive: true);
    out.writeAsStringSync(ShardReport(shard, total, results, error: error, reactsToAnyEdit: reacts).encode());
  }

  bool _fail(String why) {
    stdout.writeln('run_mutants: $why');
    _write(error: why);
    return false;
  }

  void _restore(String file) {
    File(file).writeAsBytesSync(originals[file]!, flush: true);
    final now = File(file).readAsBytesSync();
    final want = originals[file]!;
    if (now.length != want.length || Iterable<int>.generate(want.length).any((i) => now[i] != want[i])) {
      throw StateError('$file could not be restored');
    }
  }

  /// Starts [exe] as the leader of its own process group, so a kill reaches flutter's test processes too. Null = killed.
  Future<int?> _spawn(String exe, List<String> args, Duration limit) async {
    final p = await Process.start('setsid', [exe, ...args], mode: ProcessStartMode.normal);
    unawaited(p.stdin.close().catchError((_) {}));
    final tail = <String>[];
    void keep(String l) {
      tail.add(l);
      if (tail.length > 40) tail.removeAt(0);
    }

    for (final s in [p.stdout, p.stderr]) {
      s.transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()).listen(keep, onError: (_) {});
    }
    var killed = false;
    final code = await p.exitCode.timeout(limit, onTimeout: () {
      killed = true;
      Process.runSync('kill', ['-KILL', '--', '-${p.pid}']);
      return -1;
    });
    if (killed) return null;
    if (code != 0) stdout.writeln(tail.map((l) => '    | $l').join('\n'));
    return code;
  }

  Future<_TestRun> _test(List<String> files, Duration limit) async {
    final json = File('${tmp.path}/report_${_seq++}.json');
    final from = clock.elapsed;
    final code = await _spawn(
        flutter, ['test', ...files, '--exclude-tags', 'golden', '--reporter', 'compact', '--file-reporter', 'json:${json.path}'], limit);
    final took = clock.elapsed - from;
    if (code == null) return _TestRun(null, took);
    final root = Directory.current.path;
    return _TestRun(parseReport(json.existsSync() ? json.readAsStringSync() : '', root: root), took);
  }

  /// Null when [file] (now broken) compiles, else why not. A broken script that a test only SPAWNS fails that test like
  /// any other, so the test report cannot tell; the direct importers are read too, for a changed signature.
  Future<String?> _compiles(String file) async {
    if (file.endsWith('.sh')) {
      final first = File(file).readAsStringSync().split('\n').first;
      final shell = first.startsWith('#!') && first.contains('bash') ? 'bash' : 'sh';
      return Process.runSync(shell, ['-n', file]).exitCode == 0 ? null : '$shell cannot read it';
    }
    if (file.endsWith('.py')) {
      final r = Process.runSync('python3', ['-c', 'import ast,sys; ast.parse(open(sys.argv[1], encoding="utf-8").read())', file]);
      return r.exitCode == 0 ? null : 'python cannot read it';
    }
    final base = RegExp.escape(file.split('/').last);
    final names = RegExp('''^\\s*(?:import|export|part)\\b[^;]*['"/]$base['"]''', multiLine: true);
    final files = [
      file,
      for (final d in const ['lib', 'scripts', 'test'])
        if (Directory(d).existsSync())
          for (final f in Directory(d).listSync(recursive: true).whereType<File>())
            if (f.path.endsWith('.dart') && f.path != file && names.hasMatch(f.readAsStringSync())) f.path,
    ];
    final r = Process.runSync(dart, ['analyze', '--format=machine', '--no-fatal-warnings', ...files]);
    final errors = const LineSplitter().convert('${r.stdout}\n${r.stderr}').where((l) => l.startsWith('ERROR|')).toList();
    if (errors.isNotEmpty) return 'does not compile: ${errors.first}';
    return r.exitCode == 0 ? null : 'dart analyze ended with ${r.exitCode}';
  }

  Future<bool> go() async {
    try {
      return await _go();
    } catch (e) {
      return _fail('$e');
    } finally {
      for (final f in originals.keys) {
        _restore(f);
      }
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    }
  }

  Future<bool> _go() async {
    final mine = shardMutants(spec.mutants, shard, total);
    _write();
    for (final t in spec.tests) {
      if (!File(t).existsSync()) return _fail('no such test file: $t');
    }
    for (final m in mine) {
      if (!File(m.file).existsSync()) return _fail('"${m.name}": no such file: ${m.file}');
      originals[m.file] ??= File(m.file).readAsBytesSync();
    }
    final base = await _test(spec.tests, _baselineLimit);
    if (base.report == null) return _fail('the tests take over ${_baselineLimit.inMinutes} minutes on the unbroken code');
    final baseProblem = baselineProblem(base.report!);
    if (baseProblem != null) return _fail(baseProblem);
    final byBaseline = base.took * 3 + const Duration(minutes: 1);
    final limit = byBaseline < maxRun ? byBaseline : maxRun;

    // One control for the shard, with a comment in EVERY file it will break: a test that merely reacts to an edit of any
    // of them must not count as proof against a mutant in it.
    for (final e in originals.entries) {
      File(e.key).writeAsBytesSync(utf8.encode(applyControl(utf8.decode(e.value), e.key)), flush: true);
    }
    final control = await _test(spec.tests, limit);
    originals.keys.forEach(_restore);
    if (control.report == null) return _fail('the control run (a comment added) took over ${limit.inSeconds} s');
    final ctlProblem = controlProblem(base.report!, control.report!);
    if (ctlProblem != null) return _fail(ctlProblem);
    final counted = countedTests(base.report!, control.report!);
    reacts = (base.report!.withResult(TestResult.passed).difference(counted)).toList()..sort();
    _write();

    for (final m in mine) {
      if (before + clock.elapsed + limit * 3 + const Duration(minutes: 3) > jobLimit) {
        results.add(MutantResult(m.name, Verdict.notRun, const ['no time left in this job']));
        _write();
        continue;
      }
      results.add(await _one(m, counted, limit));
      stdout.writeln('${results.last.verdict.name}: ${m.name}');
      _write();
    }
    return true;
  }

  Future<MutantResult> _one(Mutant m, Set<String> counted, Duration limit) async {
    final broken = applyMutant(utf8.decode(originals[m.file]!), m);
    if (broken == null) return MutantResult(m.name, Verdict.notApplied, const ['"from" is not in the file exactly once']);
    final notes = <String>[];
    try {
      File(m.file).writeAsBytesSync(utf8.encode(broken), flush: true);
      final bad = await _compiles(m.file);
      if (bad != null) return MutantResult(m.name, Verdict.didNotCompile, [bad]);
      final first = await _test(spec.tests, limit);
      if (first.report == null) return MutantResult(m.name, Verdict.timedOut, notes);
      TestReport? second, restored;
      final suites = {for (final k in countedFailures(first.report!, counted)) suiteOf(k)}.toList()..sort();
      if (suites.isNotEmpty) {
        second = (await _test(suites, limit)).report;
        _restore(m.file);
        restored = (await _test(suites, limit)).report;
      }
      final r = judgeMutant(m.name, first: first.report!, counted: counted, second: second, restored: restored);
      final base = m.file.split('/').last;
      for (final s in suites) {
        final naming = File(s).readAsLinesSync().any((l) => l.contains(base) && !RegExp(r'^\s*(import|export|part|//)').hasMatch(l));
        if (r.verdict == Verdict.caught && naming) notes.add('$s names $base: it runs that file, or only reads its text');
      }
      return MutantResult(r.name, r.verdict, [...r.notes, ...notes]);
    } finally {
      _restore(m.file);
    }
  }
}
