// scripts/ci_already_tested.dart
//
// Used by the job `Already tested?` of .github/workflows/test.yml, on a push to `main` only. Prints EXACTLY two lines:
//   core=true|false     the unit-test matrix need not run again
//   sweeps=true|false   nor the plan-generator sweeps
// The reason goes to stderr and into the job summary. The rule: scripts/ci_already_tested_lib.dart.
//
// It ALWAYS exits 0 and ALWAYS prints both lines; whatever goes wrong, or takes over a minute, prints `false` twice, and
// `main` is tested as if this file did not exist. The repository variable CI_ALWAYS_TEST_MAIN=1 asks for that on purpose.
// Run it with plain `dart`, NOT `dart run` (a "Running build hooks..." line on stdout).
//
// Reads GITHUB_REPOSITORY, GITHUB_SHA, PUSH_BEFORE (github.event.before), CI_ALWAYS_TEST_MAIN, GITHUB_STEP_SUMMARY; `gh` reads
// GH_TOKEN. Test seams: --gh <bin>, --limit-ms <n>, --retry-ms <n>.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'ci_already_tested_lib.dart';
import 'land_pr_lib.dart' show sweepLegJobIds, sweepsWord;
import 'safe_pr_merge_lib.dart' show parseCheckRuns;

int _ms(List<String> args, String flag, int fallback) {
  final i = args.indexOf(flag);
  return i >= 0 && i + 1 < args.length ? int.parse(args[i + 1]) : fallback;
}

Future<String> _out(String exe, List<String> args) async {
  final r = await Process.run(exe, args, stdoutEncoding: utf8, stderrEncoding: utf8);
  if (r.exitCode != 0) throw StateError('$exe ${args.join(' ')}: ${'${r.stderr}'.trim()}');
  return '${r.stdout}'.trim();
}

Future<Tested> _decide(List<String> args) async {
  if (Platform.environment['CI_ALWAYS_TEST_MAIN'] == '1') return const Tested.no('the variable CI_ALWAYS_TEST_MAIN is 1');
  final repo = Platform.environment['GITHUB_REPOSITORY'] ?? '';
  final sha = Platform.environment['GITHUB_SHA'] ?? '';
  final before = Platform.environment['PUSH_BEFORE'] ?? '';
  if (repo.isEmpty || sha.isEmpty || before.isEmpty) return const Tested.no('the event could not be read');
  final g = args.indexOf('--gh');
  final gh = g >= 0 ? args[g + 1] : 'gh';

  final parents = (await _out('git', ['rev-list', '--parents', '-n', '1', sha])).split(' ').skip(1).toList();
  final two = parents.length == 2;
  final commit = PushedCommit(
    sha: sha,
    parents: parents,
    tree: await _out('git', ['rev-parse', '$sha^{tree}']),
    secondParentTree: two ? await _out('git', ['rev-parse', '${parents[1]}^{tree}']) : null,
    firstIsAncestorOfSecond:
        two && (await Process.run('git', ['merge-base', '--is-ancestor', parents[0], parents[1]])).exitCode == 0,
  );
  final content = contentProblem(commit, before: before);
  if (content != null) return Tested.no(content);

  Future<Object?> pulls() async => jsonDecode(await _out(gh, ['api', 'repos/$repo/commits/$sha/pulls']));
  var list = await pulls();
  if (list is List && list.isEmpty) {
    // GitHub can need a moment after the merge.
    await Future<void>.delayed(Duration(milliseconds: _ms(args, '--retry-ms', 10000)));
    list = await pulls();
  }
  final pull = pullProblem(list, commit, repo: repo);
  if (pull != null) return Tested.no(pull);

  final checks = parseCheckRuns(await _out(gh, ['api', 'repos/$repo/commits/${parents[1]}/check-runs', '--paginate']));
  final legs = <Map<String, dynamic>?>[
    for (final id in sweepLegJobIds(checks))
      Map<String, dynamic>.from(jsonDecode(await _out(gh, ['api', 'repos/$repo/actions/jobs/$id'])) as Map),
  ];
  return decideTested(checkRuns: checks, sweeps: sweepsWord(legs));
}

Future<void> main(List<String> args) async {
  Tested t;
  try {
    t = await _decide(args).timeout(Duration(milliseconds: _ms(args, '--limit-ms', 60000)));
  } on TimeoutException {
    t = const Tested.no('no answer in time');
  } catch (e) {
    t = Tested.no('$e'.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' | '));
  }
  final line = 'Unit tests ${t.core ? 'not repeated' : 'run here'}, sweeps ${t.sweeps ? 'not repeated' : 'run here'}: ${t.reason}';
  stderr.writeln(line);
  try {
    final summary = Platform.environment['GITHUB_STEP_SUMMARY'];
    if (summary != null && summary.isNotEmpty) File(summary).writeAsStringSync('$line\n', mode: FileMode.append);
  } on FileSystemException {
    // The summary is information only.
  }
  stdout.writeln('core=${t.core}\nsweeps=${t.sweeps}');
  await stdout.flush();
  exit(0);
}
