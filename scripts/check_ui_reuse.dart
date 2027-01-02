// scripts/check_ui_reuse.dart
//
// Look for an existing piece before writing a new one (CLAUDE.md §4.4 rule 26). Fails when a commit
// or a PR holds MORE hand-built messages, sheets, dialogs, handles, cards, gold buttons, month or
// weekday lists, or files nothing uses, than the code it starts from. There is no stored number to
// keep: the baseline is `main` itself, so a total can only go down.
//
// What is judged: in CI the checked-out code; locally what is staged, so that unfinished work beside
// the commit neither blocks it nor hides a rise.
//
// A revert that has to bring old ones back, with the founder's yes: a line
// `reuse-gate-approved: message +23: <why>` (kind, how many, why; one line per kind) in a commit message
// of that PR. It pays for that many of that kind, in that PR alone. The first commit has no message yet
// when this runs: REUSE_GATE_APPROVED="message +23: <why>" before that one command, on this machine only.
// No machine checks the yes: the line stays in the history and CI prints it as a warning.
//
// What to use instead: the catalogue in lib/shared/widgets/wardroom/CLAUDE.md. When the shared piece
// cannot do what a screen needs, extend the shared piece in the same PR (its file is not counted).
//
// The base: CI on a push = where the push began; CI on a PR check = the first parent of its merge commit; a local merge of main = main; else the merge base with origin/main.
// Unused files are judged in CI only: a commit may add a file before the one that uses it.
//
// Usage: dart run scripts/check_ui_reuse.dart
// Plan: docs/plans/ui-reuse.md. Pure part: scripts/ui_reuse_lib.dart.

import 'dart:convert';
import 'dart:io';

import 'ui_reuse_lib.dart';

const _tag = '[ui-reuse]';

Never _fail(String why) {
  stderr.writeln('$_tag FAIL: $why');
  exit(1);
}

String? _git(List<String> args) {
  final r = Process.runSync('git', args, stdoutEncoding: utf8, stderrEncoding: utf8);
  final out = (r.stdout as String).trim();
  return r.exitCode == 0 && out.isNotEmpty ? out : null;
}

bool _isAncestor(String a, String b) =>
    Process.runSync('git', ['merge-base', '--is-ancestor', a, b]).exitCode == 0;

/// The commit a push started from, as GitHub tells it; the parent when it does not.
String? _pushStart() {
  var before = Platform.environment['PUSH_BEFORE'] ?? '';
  final event = Platform.environment['GITHUB_EVENT_PATH'] ?? '';
  if (before.trim().isEmpty && event.isNotEmpty && File(event).existsSync()) { // file-only: an event is a file
    try {
      final payload = jsonDecode(File(event).readAsStringSync());
      if (payload is Map && payload['before'] is String) before = payload['before'] as String;
    } on FormatException {
      before = '';
    }
  }
  before = before.trim();
  if (before.isEmpty || RegExp(r'^0+$').hasMatch(before)) return _git(['rev-parse', '--verify', '--quiet', 'HEAD^']);
  return _git(['rev-parse', '--verify', '--quiet', '$before^{commit}']);
}

/// The approvals that count here (see the top of this file).
List<Approval> _approvals(bool ci, String base) {
  final here = ci ? '' : Platform.environment['REUSE_GATE_APPROVED'] ?? '';
  return approvalsIn('${_git(['log', '--format=%B', '$base..HEAD']) ?? ''}\nreuse-gate-approved: $here');
}

/// Every `lib/**.dart` of [commit], read from `git archive` (a tar). Null when it cannot be read.
Map<String, String>? _sourcesAt(String commit) {
  final r = Process.runSync('git', ['archive', '--format=tar', commit, 'lib'], stdoutEncoding: null);
  if (r.exitCode != 0) return null;
  final tar = r.stdout as List<int>;
  String field(int at, int length) {
    final end = tar.indexOf(0, at);
    return utf8.decode(tar.sublist(at, end < 0 || end > at + length ? at + length : end), allowMalformed: true);
  }

  final sources = <String, String>{};
  String? long; // a path too long for its field comes in a record of its own, before the file
  for (var at = 0; at + 512 <= tar.length && tar[at] != 0;) {
    final size = int.parse(field(at + 124, 12).trim(), radix: 8);
    final type = String.fromCharCode(tar[at + 156]);
    if (type == 'x') long = RegExp(r'\d+ path=(.*)\n').firstMatch(field(at + 512, size))?.group(1);
    final prefix = field(at + 345, 155), name = field(at, 100);
    final path = long ?? (prefix.isEmpty ? name : '$prefix/$name');
    if (type == '0' && path.endsWith('.dart')) {
      sources[path] = utf8.decode(tar.sublist(at + 512, at + 512 + size), allowMalformed: true);
    }
    if (type != 'x') long = null;
    at += 512 + ((size + 511) ~/ 512) * 512;
  }
  return sources;
}

void main() {
  final ci = Platform.environment['GITHUB_ACTIONS'] == 'true';
  final tree = ci ? null : _git(['write-tree']); // null too while a merge has open conflicts
  final staged = tree == null ? null : _sourcesAt(tree);
  if (!ci && staged == null) stdout.writeln('$_tag NOTE: what is staged cannot be read (open conflicts?); counting the files on disk.');
  final lib = Directory('lib');
  final sources = staged ?? <String, String>{
    if (lib.existsSync())
      for (final f in lib.listSync(recursive: true).whereType<File>())
        if (f.path.endsWith('.dart')) f.path.replaceAll(r'\', '/'): f.readAsStringSync(),
  };
  final roots = rootsOf(sources.keys);
  if (roots.isEmpty) _fail('no lib/main*.dart: this scan would judge nothing');

  final merging = _git(['rev-parse', '--verify', '--quiet', 'MERGE_HEAD']);
  final parents = (_git(['rev-list', '--parents', '-n', '1', 'HEAD']) ?? '').split(' ').length - 1;
  final base = switch (chooseBase(
    ci: ci,
    push: Platform.environment['GITHUB_EVENT_NAME'] == 'push',
    parents: parents,
    mergingMain: merging != null && _isAncestor(merging, 'refs/remotes/origin/main'),
  )) {
    Base.firstParent => _git(['rev-parse', '--verify', '--quiet', 'HEAD^1']),
    Base.pushStart => _pushStart(),
    Base.mergeHead => merging,
    Base.mergeBase => _git(['merge-base', 'HEAD', 'refs/remotes/origin/main']),
  };
  final before = base == null ? null : _sourcesAt(base);

  Counts count(Map<String, String> tree) => scan(tree)
    ..[ReuseKind.unusedFile] = {for (final p in unreachable(tree, roots: rootsOf(tree.keys))) p: 1};
  final now = count(sources);
  stdout.writeln('$_tag ${[for (final k in ReuseKind.values) '${k.name} ${total(now, k)}'].join(', ')}');
  if (before == null || before.isEmpty) {
    final why = 'the code to compare with could not be read (base: ${base ?? 'none'}). '
        'It is the start of the push, or the first parent of the merge of a PR. After a forced push or in '
        'a clone without history there is none: fetch the full history and run again, or open a PR.';
    if (ci) _fail(why);
    stdout.writeln('$_tag SKIP: nothing to compare with (base: ${base ?? 'no origin/main'}); CI compares.');
    return;
  }
  final then = count(before);
  if (!ci) {
    now.remove(ReuseKind.unusedFile);
    then.remove(ReuseKind.unusedFile);
  }

  final more = raised(now, then);
  final approvals = more.isEmpty ? const <Approval>[] : _approvals(ci, base!);
  more.removeWhere((r) {
    final mine = approvals.where((a) => a.kind == r.kind);
    if (r.after - r.before > mine.fold(0, (n, a) => n + a.count)) return false;
    stdout.writeln('${ci ? '::warning::' : ''}$_tag APPROVED: ${r.kind.what}: ${r.before} -> ${r.after}. ${mine.map((a) => a.why).join('; ')}');
    return true;
  });
  for (final k in ReuseKind.values) {
    final files = risen(now, then, k);
    if (files.isNotEmpty && total(now, k) <= total(then, k)) {
      stdout.writeln('$_tag NOTE: ${k.what}, same total, other place: ${files.keys.join(', ')}');
    }
  }
  if (more.isEmpty) {
    stdout.writeln('$_tag PASS: no total is higher than at ${base!.substring(0, 9)}${approvals.isEmpty ? '' : ', but for what is approved'}.');
    return;
  }
  final lines = [
    'more than at ${base!.substring(0, 9)}${ci ? '' : ' (counted: ${staged == null ? 'the files on disk' : 'what is staged; stage a fix, then run again'})'}.',
    for (final r in more) ...[
      '${r.kind.what}: ${r.before} -> ${r.after}. Use ${r.kind.instead}.',
      for (final f in r.files.entries) '    +${f.value}  ${f.key}',
    ],
    'Rule 26 and the catalogue: lib/shared/widgets/wardroom/CLAUDE.md. If the shared piece cannot do '
        'what you need, extend it in this PR: its own file is not counted.',
  ];
  _fail(lines.join('\n'));
}
