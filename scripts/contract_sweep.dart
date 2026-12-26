// scripts/contract_sweep.dart
//
// Pre-push targeted SoT contract sweep (OI-220). NOT a check_* gate: the
// pre-commit + CI loops enumerate check_*.dart and would spawn flutter test
// at every commit. Wired ONLY in scripts/pre-push.sh, above the full suite,
// for every tier (pinned by test/contracts/contract_sweep_wired_test.dart).
// Mutation-proven per rule 21 (plan-review record docs/plan-reviews/
// gate-integrity.md) — rule 24's ledger enumerates check_* only
// (gate_test_ledger_lib.dart:135-139) and would reject this key.
//
// Usage:
//   dart run scripts/contract_sweep.dart [--warn-only] [--dry-run]
//       [--range <spec>] [--flutter-bin <path>]
//       [--pushed-branches=<names, space-separated>] [--gh-bin <path>] [--gh-timeout-ms <n>]
// Env guards (checked FIRST): CONTRACT_SWEEP_SKIP=1 -> exit 0 untouched;
//   CONTRACT_SWEEP_NESTED=1 -> exit 0 (set by this runner on the flutter it
//   spawns, so a test that runs the real pre-push hook cannot recurse).
// Open pull request (founder 2026-12-24): with a non-empty --pushed-branches the runner asks gh whether every branch has
//   an open PR into main/develop. If so it prints that and exits 0: the PR's CI runs the same files. No answer within
//   20 s in total, or any other doubt, runs the sweep. CONTRACT_SWEEP_ALWAYS=1 and --dry-run never ask.
// Exit: 0 when the selected tests pass (or --warn-only / --dry-run / nothing
// selected / flutter exit 79 "No tests ran"); otherwise flutter test's exit
// code. Any internal error selects the FULL test/contracts/ subset (fail-safe
// to more testing, never none).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'contract_sweep_lib.dart';
import 'regression_catalog_lib.dart' show applySuiteZone;

const _tag = '[contract-sweep]';
const _defaultRange = 'origin/main...HEAD';

Map<String, String> _spawnEnv() {
  final env = Map<String, String>.from(Platform.environment)
    ..removeWhere((k, _) => k.toUpperCase().startsWith('GIT_'))
    ..['CONTRACT_SWEEP_NESTED'] = '1';
  // India time off Windows; the machine's own zone on Windows (diagnose d0b7e4).
  applySuiteZone(env, isWindows: Platform.isWindows);
  return env;
}

String? _arg(List<String> args, String flag) {
  final i = args.indexOf(flag);
  return (i >= 0 && i + 1 < args.length) ? args[i + 1] : null;
}

/// null => git failed (fallback). `git grep` exit 1 means NO MATCH (it is also
/// what a nonexistent pathspec dir returns — harmless here: cwd is the repo root
/// and `test/` exists); exit >= 2 or 128 is a real failure.
List<String>? _gitLines(List<String> a, {bool noMatchIsEmpty = false}) {
  final r = Process.runSync('git', a, runInShell: true);
  if (r.exitCode == 0) {
    return (r.stdout as String).split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  }
  if (noMatchIsEmpty && r.exitCode == 1) return const [];
  return null;
}

int _spawn(List<String> files, String flutterBin) {
  final r = Process.runSync(flutterBin, ['test', ...files, '--exclude-tags', 'golden'],
      environment: _spawnEnv(), includeParentEnvironment: false, runInShell: true);
  stdout.write(r.stdout);
  stderr.write(r.stderr);
  if (r.exitCode == 79) {
    stdout.writeln('$_tag flutter reported "No tests ran" (exit 79) -- treated as nothing to run.');
    return 0;
  }
  return r.exitCode;
}

/// `--flag=<value>`; null when absent. The value may be empty, or start with a dash (a legal branch name).
String? _eqArg(List<String> args, String flag) {
  for (final a in args) {
    if (a.startsWith('$flag=')) return a.substring(flag.length + 1);
  }
  return null;
}

/// Asks gh for the open pull requests of each branch, one after another within ONE [limit] for all. A branch without a
/// usable answer maps to null. No shell: a branch name is one argument whatever it contains (a `.bat` test stub needs one).
/// gh is told the repository `origin` pushes to: on its own it would take GH_REPO, or a remote named `upstream`, and a pull
/// request with the same branch name THERE is no reason to skip.
/// At the limit the child is killed and its output is NOT awaited: a grandchild may keep the pipe open.
Future<Map<String, String?>> _openPrLists(
    List<String> branches, String ghBin, Duration limit, Map<String, String> parentEnv) async {
  final ghEnv = Map<String, String>.from(parentEnv)
    ..removeWhere((k, _) => k.toUpperCase().startsWith('GIT_'))
    ..addAll({'GH_PROMPT_DISABLED': '1'});
  final clock = Stopwatch()..start();
  final out = <String, String?>{for (final b in branches) b: null};
  final repo = _gitLines(['remote', 'get-url', '--push', 'origin'])?.firstOrNull;
  if (repo == null) return out;
  for (final b in branches) {
    final left = limit - clock.elapsed;
    if (left <= Duration.zero) break;
    try {
      final p = await Process.start(
          ghBin, ['pr', 'list', '--repo=$repo', '--head=$b', '--state=open', '--limit=20', '--json=number,baseRefName,isCrossRepository'],
          environment: ghEnv, includeParentEnvironment: false, runInShell: ghBin.toLowerCase().endsWith('.bat'));
      unawaited(p.stdin.close().catchError((_) {}));
      unawaited(p.stderr.drain<void>().catchError((_) {}));
      final text = p.stdout.transform(const Utf8Decoder(allowMalformed: true)).join();
      final answer = await Future.wait<Object>([text, p.exitCode]).timeout(left, onTimeout: () {
        p.kill(ProcessSignal.sigkill);
        return const <Object>[];
      });
      if (answer.length == 2 && answer[1] == 0) out[b] = answer[0] as String;
    } catch (_) {
      // gh is missing, or its output could not be read: no answer, so the sweep runs.
    }
  }
  return out;
}

Future<void> main(List<String> args) async {
  final env = Platform.environment;
  if (env['CONTRACT_SWEEP_SKIP'] == '1') {
    stdout.writeln('$_tag skipped (CONTRACT_SWEEP_SKIP=1).');
    exit(0);
  }
  if (env['CONTRACT_SWEEP_NESTED'] == '1') {
    stdout.writeln('$_tag skipped -- nested inside a sweep-spawned flutter test (recursion guard).');
    exit(0);
  }
  final warnOnly = args.contains('--warn-only');
  final flutterBin = _arg(args, '--flutter-bin') ?? 'flutter';
  final branches = (_eqArg(args, '--pushed-branches') ?? '').split(' ').where((b) => b.isNotEmpty).toList();
  if (branches.isNotEmpty && env['CONTRACT_SWEEP_ALWAYS'] != '1' && !args.contains('--dry-run')) {
    final limit = Duration(milliseconds: int.tryParse(_arg(args, '--gh-timeout-ms') ?? '') ?? 20000);
    final decision = decidePushSweep(await _openPrLists(branches, _arg(args, '--gh-bin') ?? 'gh', limit, env));
    if (decision.skip) {
      stdout.writeln('$_tag skipped -- ${decision.reason}: its CI on GitHub runs these files, and safe_pr_merge.sh '
          'needs it green. A pull request with a merge conflict gets no CI until it is synced with main.');
      exit(0);
    }
    stdout.writeln('$_tag running here -- ${decision.reason}.');
  }
  try {
    exit(_run(args, warnOnly: warnOnly, flutterBin: flutterBin));
  } catch (e, st) {
    stderr.writeln('$_tag internal error: $e\n$st');
    stderr.writeln('$_tag fallback: running ${SweepSelection.fallbackTarget} (fail-safe to MORE testing).');
    final code = _spawn(const [SweepSelection.fallbackTarget], flutterBin);
    exit(warnOnly ? 0 : code);
  }
}

int _run(List<String> args, {required bool warnOnly, required String flutterBin}) {
  final dryRun = args.contains('--dry-run');
  final range = _arg(args, '--range') ?? _defaultRange;

  final changed = _gitLines(['-c', 'core.quotePath=false', 'diff', '--no-renames', '--name-only', range]);
  final registryFile = File('docs/sot_registry.yaml');
  final registry = registryFile.existsSync() ? registryFile.readAsStringSync() : null;

  final SweepSelection sel;
  if (changed == null) {
    sel = buildSelection(changedPaths: const [], registryYaml: null, grepResults: const {}, exists: (_) => true);
    stdout.writeln('$_tag fallback: `git diff --name-only $range` failed (origin/main unresolvable?) -> ${SweepSelection.fallbackTarget}');
  } else {
    final keys = contentReferenceKeys(changed);
    final grep = <String, List<String>?>{
      for (final k in keys) k: _gitLines(['grep', '-l', '-F', k, '--', 'test/'], noMatchIsEmpty: true),
    };
    sel = buildSelection(changedPaths: changed, registryYaml: registry, grepResults: grep, exists: (p) => File(p).existsSync());
    if (sel.fallbackReason != null) stdout.writeln('$_tag fallback: ${sel.fallbackReason} -> ${SweepSelection.fallbackTarget}');
  }

  stdout.writeln('$_tag range=$range changed=${changed?.length ?? '?'} selected=${sel.tests.length}');
  for (final t in sel.tests) {
    stdout.writeln('$_tag   run  $t');
  }
  for (final s in sel.skipped) {
    stdout.writeln('$_tag   skip $s (not a dart test, or a golden)');
  }
  for (final d in sel.droppedMissing) {
    stdout.writeln('$_tag   dropped $d (selected but absent on disk)');
  }
  for (final u in sel.unmappedChanged) {
    stdout.writeln('$_tag   unmapped $u (no registry concept and no test references its basename)');
  }

  if (sel.tests.isEmpty) {
    stdout.writeln('$_tag nothing selected -- OK');
    return 0;
  }
  if (dryRun) {
    stdout.writeln('$_tag dry-run -- not spawning flutter');
    return 0;
  }
  final code = _spawn(sel.tests, flutterBin);
  if (code == 0) {
    stdout.writeln('$_tag OK -- ${sel.tests.length} file(s) green.');
    return 0;
  }
  stderr.writeln('$_tag ${warnOnly ? 'WARN' : 'FAIL'}: flutter test exit $code on ${sel.tests.length} selected file(s).');
  return warnOnly ? 0 : code;
}
