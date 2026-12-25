// scripts/remote_mutants.dart -- `sh scripts/remote_mutants.sh <spec.json>`
//
// Starts .github/workflows/mutants.yml on the current branch's pushed tip, waits, downloads the shard reports and prints
// the verdicts (docs/plans/remote-tests.md). It changes nothing in the work tree and pushes nothing.
//
// The last stdout line is `result: all-caught|not-all-caught|refused|error`; exit 0 / 1 / 2 / 4. `all-caught` needs a
// `caught` for every name in the spec, from a run on exactly this commit that GitHub calls a success.
//
// Test seams, never forwarded by the wrapper: --gh <bin>, --poll-ms, --find-ms, --wait-ms.
import 'dart:convert';
import 'dart:io';

import 'run_mutants_lib.dart';

const _workflow = 'mutants.yml';
const _maxPayload = 65535; // GitHub's limit for the inputs of a dispatch

class _Stop implements Exception {
  const _Stop(this.refused, this.why);
  final bool refused;
  final String why;
}

Never _refuse(String why) => throw _Stop(true, why);
Never _fail(String why) => throw _Stop(false, why);

String _oneLine(String s) => s.replaceAll(RegExp(r'\s*[\r\n]+\s*'), ' | ').trim();

late final String _gh;

String _seam(List<String> args, String flag, String fallback) {
  final i = args.indexOf(flag);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : fallback;
}

String _git(List<String> args, String what) {
  final r = Process.runSync('git', args);
  if (r.exitCode != 0) _refuse('$what (git: ${_oneLine('${r.stderr}')})');
  return '${r.stdout}'.trim();
}

/// gh's JSON answer, or null with [onError] told why.
Object? _ghJson(List<String> args, void Function(String) onError) {
  final ProcessResult r;
  try {
    r = Process.runSync(_gh, args, stdoutEncoding: utf8, stderrEncoding: utf8);
  } on ProcessException catch (e) {
    onError('gh could not start: ${e.message}');
    return null;
  }
  if (r.exitCode != 0) {
    onError(_oneLine('${r.stderr}'));
    return null;
  }
  try {
    return '${r.stdout}'.trim().isEmpty ? const <String, dynamic>{} : jsonDecode('${r.stdout}');
  } on FormatException {
    onError('gh answered with something that is not JSON');
    return null;
  }
}

Set<int>? _runIds(String repo, String branch, String sha, void Function(String) onError) {
  final path = 'repos/$repo/actions/workflows/$_workflow/runs'
      '?event=workflow_dispatch&per_page=100&branch=${Uri.encodeQueryComponent(branch)}&head_sha=$sha';
  final j = _ghJson(['api', path], onError);
  return j == null ? null : {for (final r in (j as Map)['workflow_runs'] as List) (r as Map)['id'] as int};
}

Future<bool> _run(List<String> args) async {
  _gh = _seam(args, '--gh', 'gh');
  final poll = Duration(milliseconds: int.parse(_seam(args, '--poll-ms', '20000')));
  final find = Duration(milliseconds: int.parse(_seam(args, '--find-ms', '120000')));
  final wait = Duration(milliseconds: int.parse(_seam(args, '--wait-ms', '${100 * 60000}')));

  if (args.isEmpty) _refuse('no spec file');
  final String text;
  try {
    text = File(args.first).readAsStringSync();
  } on FileSystemException catch (e) {
    _refuse('cannot read ${args.first}: ${e.message}');
  }
  final MutantSpec spec;
  try {
    spec = parseSpec(text);
  } on SpecError catch (e) {
    _refuse(e.message);
  }

  final top = _git(['rev-parse', '--show-toplevel'], 'not in a git repository');
  final branch = _git(['symbolic-ref', '--short', 'HEAD'], 'HEAD is on no branch');
  if (branch == 'main' || branch == 'develop') _refuse('this is $branch; run it from a feature branch');
  if (_git(['status', '--porcelain'], 'cannot read the work tree').isNotEmpty) {
    _refuse('the work tree has uncommitted changes, and GitHub would not see them: commit and push first');
  }
  final head = _git(['rev-parse', 'HEAD'], 'cannot read HEAD');
  final remote = _git(['ls-remote', 'origin', 'refs/heads/$branch'], 'cannot ask origin for $branch');
  if (remote.split(RegExp(r'\s')).first != head) _refuse('HEAD is not the pushed tip of $branch: push first');
  for (final t in spec.tests) {
    if (!File('$top/$t').existsSync()) _refuse('no such test file: $t');
  }
  for (final m in spec.mutants) {
    final f = File('$top/${m.file}');
    if (!f.existsSync()) _refuse('"${m.name}": no such file: ${m.file}');
    if (applyMutant(f.readAsStringSync(), m) == null) _refuse('"${m.name}": "from" is not in ${m.file} exactly once');
  }

  final view = _ghJson(['repo', 'view', '--json', 'nameWithOwner,visibility'], _refuse)! as Map;
  if (view['visibility'] != 'PUBLIC') {
    _refuse('the repository is not public, so every minute on GitHub costs money');
  }
  final repo = view['nameWithOwner'] as String;
  final before = _runIds(repo, branch, head, (e) => _refuse('cannot list the runs of $_workflow (is it on main yet?): $e'))!;

  final compact = jsonEncode(jsonDecode(text));
  if (jsonEncode({'spec': compact}).length > _maxPayload) _refuse('the spec is too large for a dispatch: split it');
  final tmp = Directory.systemTemp.createTempSync('remote_mutants_');
  try {
    final body = File('${tmp.path}/body.json')
      ..writeAsStringSync(jsonEncode({'ref': branch, 'inputs': {'spec': compact}, 'return_run_details': true}));
    final started = _ghJson(['api', '-X', 'POST', 'repos/$repo/actions/workflows/$_workflow/dispatches', '--input', body.path],
        (e) => _fail('GitHub did not start the run: $e'))! as Map;
    var id = started['workflow_run_id'] as int?;
    if (id == null) {
      final clock = Stopwatch()..start();
      var fresh = <int>{};
      while (fresh.isEmpty && clock.elapsed < find) {
        await Future<void>.delayed(poll < const Duration(seconds: 5) ? poll : const Duration(seconds: 5));
        fresh = (_runIds(repo, branch, head, (_) {}) ?? const <int>{}).difference(before);
      }
      if (fresh.length != 1) _fail('${fresh.length} new runs on this commit instead of 1; cannot tell which is mine');
      id = fresh.single;
    }
    stdout.writeln('remote_mutants: ${spec.mutants.length} mutants on ${head.substring(0, 9)}: '
        'https://github.com/$repo/actions/runs/$id');

    final clock = Stopwatch()..start();
    var misses = 0;
    Map? run;
    while (true) {
      String? why;
      final j = _ghJson(['api', 'repos/$repo/actions/runs/$id'], (e) => why = e);
      if (j is Map && j['status'] != null) {
        misses = 0;
        run = j;
        if (run['status'] == 'completed') break;
      } else if (++misses >= 10) {
        _fail('run $id could not be read 10 times in a row: $why');
      }
      if (clock.elapsed > wait) _fail('run $id is still ${run?['status']} after ${wait.inMinutes} minutes');
      await Future<void>.delayed(poll);
    }
    if (run['head_sha'] != head) _fail('run $id tested ${run['head_sha']}, not $head');

    final dir = Directory('${tmp.path}/reports')..createSync();
    final dl = Process.runSync(_gh, ['run', 'download', '$id', '-R', repo, '--dir', dir.path, '--pattern', 'mutants-report-*']);
    if (dl.exitCode != 0) stdout.writeln('remote_mutants: download: ${_oneLine('${dl.stderr}')}');
    final reports = decodeReports([
      for (final f in dir.listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.json')) f.readAsStringSync(),
    ], stdout.writeln);
    reportLines(reports).forEach(stdout.writeln);
    final problem = runProblem(spec, reports);
    if (problem != null) _fail(problem);
    if (run['conclusion'] != 'success') _fail('run $id ended with "${run['conclusion']}"');
    return allCaught(spec, reports);
  } finally {
    tmp.deleteSync(recursive: true);
  }
}

Future<void> main(List<String> args) async {
  var code = 4;
  var word = 'error';
  try {
    final all = await _run(args);
    code = all ? 0 : 1;
    word = all ? 'all-caught' : 'not-all-caught';
  } on _Stop catch (e) {
    stdout.writeln('remote_mutants: ${e.refused ? 'refused: ' : ''}${e.why}');
    if (e.refused) (code, word) = (2, 'refused');
  } catch (e) {
    stdout.writeln('remote_mutants: ${_oneLine('$e')}');
  }
  stdout.writeln('result: $word');
  await stdout.flush();
  exit(code);
}
