// scripts/run_mutants_lib.dart
//
// Pure core of scripts/run_mutants.dart: the mutant spec, the shard plan, reading flutter's JSON test report, and the
// verdict for one mutant (docs/plans/remote-tests.md). No I/O and no clock.
//
// The one mistake this file exists to prevent is a false `caught`: calling a deliberate break "noticed by a test" when the
// code did not compile, when the test fails for any edit of the tree, when it failed by chance, or when it fails because
// it has run before. So `caught` needs a COUNTED test (it passed on the unbroken code and under a mere comment, in the same
// job) that failed twice on the broken code and then PASSED on the restored code.

import 'dart:convert';

const int maxMutants = 90;
const int maxSpecBytes = 60000;
const int mutantsPerShard = 15;
const int maxShards = 6;

/// File ending -> line comment token. The control run appends a comment, so only files with a known token are allowed. No
/// `.ts` or `.js`: a Flutter test cannot run them, so a test that fails there has only read their text.
const Map<String, String> commentTokens = {'.dart': '//', '.sh': '#', '.py': '#'};
const List<String> mutableRoots = ['lib/', 'scripts/'];

final RegExp _testPath = RegExp(r'^test/[A-Za-z0-9_./+-]+_test\.dart$');
final RegExp _filePath = RegExp(r'^[A-Za-z0-9_./+-]+$');

class Mutant {
  final String name;
  final String file;
  final String from;
  final String to;
  const Mutant(this.name, this.file, this.from, this.to);
}

class MutantSpec {
  final List<String> tests;
  final List<Mutant> mutants;
  const MutantSpec(this.tests, this.mutants);
}

/// Thrown with a reason a person can act on; the whole spec is refused.
class SpecError implements Exception {
  final String message;
  const SpecError(this.message);
  @override
  String toString() => message;
}

String? _extension(String path) {
  final dot = path.lastIndexOf('.');
  return dot < 0 ? null : path.substring(dot);
}

MutantSpec parseSpec(String text) {
  if (utf8.encode(text).length > maxSpecBytes) throw const SpecError('the spec is larger than $maxSpecBytes bytes');
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException catch (e) {
    throw SpecError('the spec is not JSON: ${e.message}');
  }
  if (json is! Map) throw const SpecError('the spec is not a JSON object');
  final extra = json.keys.toSet().difference({'tests', 'mutants'});
  if (extra.isNotEmpty) throw SpecError('unknown key in the spec: ${extra.join(', ')}');
  final tests = json['tests'];
  if (tests is! List || tests.isEmpty) throw const SpecError('"tests" must be a list with at least one test file');
  for (final t in tests) {
    if (t is! String || !_testPath.hasMatch(t) || t.contains('..')) throw SpecError('not a test file path: $t');
  }
  if (tests.toSet().length != tests.length) throw const SpecError('a test file is listed twice');
  final raw = json['mutants'];
  if (raw is! List || raw.isEmpty) throw const SpecError('"mutants" must be a list with at least one entry');
  if (raw.length > maxMutants) throw SpecError('${raw.length} mutants; at most $maxMutants in one run');
  final mutants = <Mutant>[];
  final names = <String>{};
  for (final m in raw) {
    if (m is! Map) throw const SpecError('a mutant is not a JSON object');
    final bad = m.keys.toSet().difference({'name', 'file', 'from', 'to'});
    if (bad.isNotEmpty) throw SpecError('unknown key in a mutant: ${bad.join(', ')}');
    final name = m['name'], file = m['file'], from = m['from'], to = m['to'];
    if (name is! String || name.trim().isEmpty || name.contains(RegExp(r'[\r\n]'))) throw const SpecError('a mutant has no one-line name');
    if (!names.add(name)) throw SpecError('two mutants are named "$name"');
    if (file is! String || !_filePath.hasMatch(file) || file.contains('..') || !mutableRoots.any(file.startsWith)) {
      throw SpecError('"$name": the file must be under ${mutableRoots.join(', ')}');
    }
    if (!commentTokens.containsKey(_extension(file))) {
      throw SpecError('"$name": only ${commentTokens.keys.join(' ')} files can be broken');
    }
    if (file.startsWith('scripts/run_mutants')) throw SpecError('"$name": the runner cannot break itself');
    if (from is! String || from.isEmpty || to is! String) throw SpecError('"$name": "from" and "to" must be text');
    if (from == to) throw SpecError('"$name": "from" equals "to"');
    mutants.add(Mutant(name, file, from, to));
  }
  return MutantSpec(List<String>.from(tests), mutants);
}

int shardCount(int mutants) {
  final n = (mutants / mutantsPerShard).ceil();
  return n < 1 ? 1 : (n > maxShards ? maxShards : n);
}

/// The mutants of 1-based [shard] of [total]: entry i goes to shard (i % total) + 1.
List<Mutant> shardMutants(List<Mutant> all, int shard, int total) =>
    [for (var i = 0; i < all.length; i++) if (i % total == shard - 1) all[i]];

/// [text] with [m] applied, or null when `from` does not occur exactly once.
String? applyMutant(String text, Mutant m) {
  final at = text.indexOf(m.from);
  if (at < 0 || text.indexOf(m.from, at + 1) >= 0) return null;
  return text.replaceRange(at, at + m.from.length, m.to);
}

/// [text] with one comment line at its end, in the file's own comment token and line ending.
String applyControl(String text, String file) {
  final eol = text.contains('\r\n') ? '\r\n' : '\n';
  final gap = text.isEmpty || text.endsWith('\n') ? '' : eol;
  return '$text$gap${commentTokens[_extension(file)]} mutation control: a comment, nothing else$eol';
}

enum TestResult { passed, failed, skipped }

/// One flutter `--file-reporter json:` report.
class TestReport {
  /// `<suite path>|<test name>|<index among equal names>` -> result. Hidden entries are kept: a passing `(setUpAll)` is
  /// hidden, a failing one is not, and the tests behind a failing one appear nowhere.
  final Map<String, TestResult> tests;

  /// Suites whose own `loading <path>` entry failed.
  final Set<String> notLoaded;

  /// The `done` event was seen. Without it the run was cut off.
  final bool complete;
  const TestReport(this.tests, this.notLoaded, this.complete);

  Set<String> withResult(TestResult r) => {for (final e in tests.entries) if (e.value == r) e.key};
}

/// The suite path of a test key.
String suiteOf(String key) => key.substring(0, key.indexOf('|'));

/// [root]: the checkout, removed from the absolute suite paths flutter prints.
TestReport parseReport(String text, {String root = ''}) {
  String rel(String p) {
    final n = p.replaceAll(r'\', '/');
    final r = root.replaceAll(r'\', '/');
    return r.isNotEmpty && n.startsWith('$r/') ? n.substring(r.length + 1) : n;
  }

  final suites = <Object, String>{};
  final names = <Object, (String suite, String raw, String name)>{};
  final seen = <String, int>{};
  final keys = <Object, String>{};
  final tests = <String, TestResult>{};
  final notLoaded = <String>{};
  var complete = false;
  for (final line in const LineSplitter().convert(text)) {
    if (!line.startsWith('{')) continue;
    final Object? e;
    try {
      e = jsonDecode(line);
    } on FormatException {
      continue;
    }
    if (e is! Map) continue;
    switch (e['type']) {
      case 'suite':
        final s = e['suite'] as Map;
        suites[s['id'] as Object] = s['path'] as String? ?? '?';
      case 'testStart':
        final t = e['test'] as Map;
        final id = t['id'] as Object;
        final raw = suites[t['suiteID']] ?? '?';
        final suite = rel(raw);
        final name = t['name'] as String;
        names[id] = (suite, raw, name);
        final base = '$suite|$name';
        final n = seen[base] = (seen[base] ?? 0) + 1;
        keys[id] = '$base|$n';
      case 'testDone':
        final id = e['testID'] as Object;
        final n = names[id];
        if (n == null) continue;
        final ok = e['result'] == 'success';
        if (n.$3 == 'loading ${n.$2}' || n.$3 == 'loading ${n.$1}') {
          if (!ok) notLoaded.add(n.$1);
          continue;
        }
        tests[keys[id]!] = e['skipped'] == true ? TestResult.skipped : (ok ? TestResult.passed : TestResult.failed);
      case 'done':
        complete = true;
    }
  }
  return TestReport(tests, notLoaded, complete);
}

/// Why the unbroken code cannot serve as a baseline, or null.
String? baselineProblem(TestReport r) {
  if (!r.complete) return 'the test run on the unbroken code did not finish';
  if (r.notLoaded.isNotEmpty) return 'on the unbroken code these files do not load: ${r.notLoaded.join(', ')}';
  final failed = r.withResult(TestResult.failed);
  if (failed.isNotEmpty) return 'on the unbroken code these tests fail: ${failed.join('; ')}';
  if (_real(r.withResult(TestResult.passed)).isEmpty) return 'on the unbroken code no test ran';
  return null;
}

/// Without the set-up and tear-down entries, which are not tests.
Set<String> _real(Set<String> keys) =>
    {for (final k in keys) if (!k.contains('(setUpAll)|') && !k.contains('(tearDownAll)|')) k};

/// The tests whose failure proves something: passed on the unbroken code AND under the control comment.
Set<String> countedTests(TestReport baseline, TestReport control) =>
    baseline.withResult(TestResult.passed).intersection(control.withResult(TestResult.passed));

/// Why the control run makes the whole shard useless, or null.
String? controlProblem(TestReport baseline, TestReport control) {
  if (!control.complete) return 'the control run (a comment added) did not finish';
  if (control.notLoaded.isNotEmpty) return 'with a comment added these files do not load: ${control.notLoaded.join(', ')}';
  if (_real(countedTests(baseline, control)).isEmpty) return 'every test fails when a mere comment is added';
  return null;
}

enum Verdict { caught, survived, didNotCompile, timedOut, notRun, noTestRan, notApplied }

class MutantResult {
  final String name;
  final Verdict verdict;
  final List<String> notes;
  const MutantResult(this.name, this.verdict, [this.notes = const []]);

  Map<String, Object> toJson() => {'name': name, 'verdict': verdict.name, 'notes': notes};
  static MutantResult fromJson(Map<String, dynamic> j) =>
      MutantResult(j['name'] as String, Verdict.values.byName(j['verdict'] as String), List<String>.from(j['notes'] as List));
}

/// The counted tests that failed in [r].
Set<String> countedFailures(TestReport r, Set<String> counted) => r.withResult(TestResult.failed).intersection(counted);

/// The verdict from the first run, from the [second] run of the files that failed, and from the run of those files on the
/// [restored] code (both null when nothing failed). A test that is red there too did not notice the break: it fails by
/// chance, or because it has run before.
/// A run that was killed is decided by the caller; an incomplete report here is never a proof.
MutantResult judgeMutant(String name, {required TestReport first, required Set<String> counted, TestReport? second, TestReport? restored}) {
  if (first.notLoaded.isNotEmpty) {
    return MutantResult(name, Verdict.didNotCompile, ['does not load: ${first.notLoaded.join(', ')}']);
  }
  if (!first.complete) return MutantResult(name, Verdict.notRun, ['the test run was cut off']);
  final notes = <String>[];
  final failed = countedFailures(first, counted);
  final uncounted = first.withResult(TestResult.failed).difference(counted);
  if (uncounted.isNotEmpty) notes.add('failed but not counted: ${uncounted.join('; ')}');
  if (failed.isNotEmpty) {
    if (second == null || !second.complete || second.notLoaded.isNotEmpty) {
      return MutantResult(name, Verdict.notRun, [...notes, 'the second run gave no usable report']);
    }
    final twice = failed.intersection(second.withResult(TestResult.failed));
    if (twice.isEmpty) {
      notes.add('failed only once: ${failed.join('; ')}');
    } else {
      if (restored == null || !restored.complete || restored.notLoaded.isNotEmpty) {
        return MutantResult(name, Verdict.notRun, [...notes, 'the run on the restored code gave no usable report']);
      }
      final proof = twice.intersection(restored.withResult(TestResult.passed));
      if (proof.isNotEmpty) return MutantResult(name, Verdict.caught, [...proof, ...notes]);
      notes.add('fails on the restored code too: ${twice.join('; ')}');
    }
  }
  if (_real({...first.withResult(TestResult.passed), ...first.withResult(TestResult.failed)}).isEmpty) {
    return MutantResult(name, Verdict.noTestRan, notes);
  }
  final missing = _real(counted).difference(first.tests.keys.toSet());
  if (missing.isNotEmpty) notes.add('${missing.length} tests of the unbroken run did not appear');
  return MutantResult(name, Verdict.survived, notes);
}

/// One shard's report file.
class ShardReport {
  final int shard;
  final int total;
  final String? error;
  final List<String> reactsToAnyEdit;
  final List<MutantResult> results;
  const ShardReport(this.shard, this.total, this.results, {this.error, this.reactsToAnyEdit = const []});

  String encode() => const JsonEncoder.withIndent(' ').convert({
        'shard': shard, 'total': total, 'error': error, 'reactsToAnyEdit': reactsToAnyEdit,
        'results': [for (final r in results) r.toJson()],
      });
  static ShardReport decode(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    return ShardReport(j['shard'] as int, j['total'] as int,
        [for (final r in j['results'] as List) MutantResult.fromJson(r as Map<String, dynamic>)],
        error: j['error'] as String?, reactsToAnyEdit: List<String>.from(j['reactsToAnyEdit'] as List));
  }
}

/// Why the shard reports do not answer for the whole spec, or null.
String? runProblem(MutantSpec spec, List<ShardReport> reports) {
  final total = shardCount(spec.mutants.length);
  final got = [for (final r in reports) r.shard]..sort();
  final want = [for (var i = 1; i <= total; i++) i];
  if (got.join(',') != want.join(',')) return 'shard reports ${got.join(',')} instead of ${want.join(',')}';
  for (final r in reports) {
    if (r.error != null) return 'shard ${r.shard}: ${r.error}';
  }
  final names = [for (final r in reports) for (final m in r.results) m.name]..sort();
  final asked = [for (final m in spec.mutants) m.name]..sort();
  if (jsonEncode(names) != jsonEncode(asked)) return 'the reports do not name exactly the mutants of the spec';
  return null;
}

bool allCaught(MutantSpec spec, List<ShardReport> reports) =>
    runProblem(spec, reports) == null && reports.every((r) => r.results.every((m) => m.verdict == Verdict.caught));

/// What a person reads: one line per mutant with its notes, and the tests that react to any edit.
List<String> reportLines(List<ShardReport> reports) => [
      for (final r in reports) ...[
        for (final t in r.reactsToAnyEdit) 'reacts to any edit, not counted: $t',
        for (final m in r.results) ...[
          '${m.verdict.name.padRight(14)} ${m.name}',
          for (final n in m.notes) '               ${n.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' | ')}',
        ],
      ],
    ];

/// The report files of one run. An unreadable one is left out, and [runProblem] then names the missing shard.
List<ShardReport> decodeReports(Iterable<String> texts, void Function(String) say) {
  final out = <ShardReport>[];
  for (final t in texts) {
    try {
      out.add(ShardReport.decode(t));
    } catch (e) {
      say('unreadable report: $e');
    }
  }
  return out;
}
