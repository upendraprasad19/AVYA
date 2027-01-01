// scripts/review_binding_lib.dart
//
// Do the accepted reviews of a STRICT (blast-radius `catastrophic`) landing cover the exact code that lands?
// Plan and reasons: docs/plans/strict-tier-ci-first.md section 2.
//
// The code review (`bpass_review:`) and the Hermes report (`hermes_report:`) cited by docs/plan-reviews/<branch>.md each
// carry `reviewed_commit: <40 hex>` in their frontmatter. After that commit only two things may follow: RECORD files (see
// [isRecordChange]) and merges that equal what git makes of their two parents. Everything else is unreviewed code.
//
// Callers: scripts/safe_pr_merge.dart (before the merge), scripts/check_plan_review_record_exists.dart (on `main`, and in
// land_pr's replay), scripts/safe_merge.sh through scripts/review_binding.dart. FAIL CLOSED: whatever git cannot answer is
// [BindingWord.unreadable], which every caller treats as a refusal. Nothing here writes a ref, the index or a work tree
// (`merge-tree --write-tree` adds loose objects only). Needs git 2.38 or newer; an older one is `unreadable`.
library;

import 'dart:convert';
import 'dart:io';

import 'blast_radius_content_rules_lib.dart';
import 'blast_radius_tier_lib.dart';
import 'merge_scope_lib.dart' show GitRun, escapeForNote, isFullHexObjectName, parseNulPaths;
import 'plan_review_record_lib.dart';

enum BindingWord {
  /// Below the strict tier: this check asks nothing.
  notStrict('not-strict'),
  ok('ok'),
  refused('refused'),

  /// git, the registry or a path could not be read.
  unreadable('unreadable');

  const BindingWord(this.word);

  final String word;
}

class BindingResult {
  const BindingResult(this.word, {this.tier, this.reasons = const <String>[], this.paths = const <String>[]});

  final BindingWord word;
  final String? tier;
  final List<String> reasons;

  /// The changed paths of the landing (for callers with a rule of their own about them).
  final List<String> paths;

  bool get allowsMerge => word == BindingWord.notStrict || word == BindingWord.ok;
}

/// The production git runner: raw bytes, and no `refs/replace` (a local replacement must not rewrite the walk).
GitRun reviewBindingGit({String? workingDirectory}) => (List<String> args) {
      try {
        final r = Process.runSync('git', args,
            stdoutEncoding: null,
            stderrEncoding: null,
            workingDirectory: workingDirectory,
            environment: const {'GIT_NO_REPLACE_OBJECTS': '1'});
        return (exitCode: r.exitCode, stdout: r.stdout as List<int>);
      } on ProcessException {
        return null;
      }
    };

/// Is the merge [sha] nothing but a sync: its second parent already part of [base], and its tree what git makes of its two
/// parents (records aside)? The commit SUBJECT, which the author writes, is not consulted. False when git cannot answer.
bool isPlainSyncMerge(GitRun gitRun, {required String sha, required String base}) {
  final git = _Git(gitRun);
  try {
    if (!git.isAncestor(git.commit('$sha^2'), git.commit(base))) return false;
    final registries = <BlastRegistry>[
      for (final t in [base, sha])
        if (git.file(t, blastRegistryPath) case final String text) parseBlastRegistry(text),
    ];
    final clean = git.mergeTree('$sha^1', '$sha^2').tree;
    return git.changes(clean, '$sha^{tree}').every((c) => isRecordChange(c, registries));
  } catch (_) {
    return false;
  }
}

const String blastRegistryPath = 'docs/blast_radius.yaml';
const String strictTier = 'catastrophic';

class _Unreadable implements Exception {
  _Unreadable(this.why);

  final String why;
}

/// One changed path between two trees, with both modes (`000000` = absent on that side).
typedef TreeChange = ({String path, String oldMode, String newMode});

const Set<String> _regularOrAbsent = <String>{'000000', '100644', '100755'};

/// May [c] change after the review? A regular file under `docs/` or `backups/`, or a `.md`, that EVERY registry grades
/// `feature`: a file that can land on `main` on its own without any review.
bool isRecordChange(TreeChange c, List<BlastRegistry> registries) {
  if (!_regularOrAbsent.contains(c.oldMode) || !_regularOrAbsent.contains(c.newMode)) return false;
  final p = c.path;
  if (!p.startsWith('docs/') && !p.startsWith('backups/') && !p.endsWith('.md')) return false;
  return registries.isNotEmpty && registries.every((r) => blastTierFor(p, r) == 'feature');
}

class _Git {
  _Git(this.run);

  final GitRun run;

  List<int> bytes(List<String> args, String what) {
    final r = run(args);
    if (r == null) throw _Unreadable('git could not run ($what)');
    if (r.exitCode != 0) throw _Unreadable('git failed: $what (exit ${r.exitCode})');
    return r.stdout;
  }

  String text(List<String> args, String what) => utf8.decode(bytes(args, what), allowMalformed: true).trim();

  /// The full sha of [rev] as a commit.
  String commit(String rev) {
    final s = text(['rev-parse', '--verify', '--quiet', '--end-of-options', '$rev^{commit}'], '"$rev" is not a commit here');
    if (!isFullHexObjectName(s)) throw _Unreadable('"$rev" did not resolve to a full commit name');
    return s;
  }

  bool isCommit(String sha) {
    final r = run(['cat-file', '-e', '$sha^{commit}']);
    if (r == null) throw _Unreadable('git could not run (cat-file)');
    return r.exitCode == 0;
  }

  bool isAncestor(String a, String b) {
    final r = run(['merge-base', '--is-ancestor', a, b]);
    if (r == null || r.exitCode > 1 || r.exitCode < 0) throw _Unreadable('git merge-base --is-ancestor failed');
    return r.exitCode == 0;
  }

  /// The tree git makes of merging [b] into [a]. A conflict (exit 1) still has a tree, with markers in the conflicted
  /// files, so a path a person resolved differs from it.
  ({String tree, bool conflicted}) mergeTree(String a, String b) {
    final r = run(['-c', 'merge.renames=true', '-c', 'merge.directoryRenames=conflict', 'merge-tree', '--write-tree', a, b]);
    if (r == null) throw _Unreadable('git could not run (merge-tree)');
    if (r.exitCode != 0 && r.exitCode != 1) {
      throw _Unreadable('git merge-tree --write-tree failed (exit ${r.exitCode}; it needs git 2.38 or newer)');
    }
    final tree = utf8.decode(r.stdout, allowMalformed: true).split('\n').first.trim();
    if (!isFullHexObjectName(tree)) throw _Unreadable('git named no tree for the merge');
    return (tree: tree, conflicted: r.exitCode == 1);
  }

  /// Every path that differs between two trees. No rename detection (a move lists both ends), no hidden gitlinks.
  List<TreeChange> changes(String from, String to) {
    final out = bytes(
        ['diff-tree', '-r', '-z', '--raw', '--no-renames', '--no-ext-diff', '--ignore-submodules=none', from, to],
        'diff-tree');
    final parts = parseNulPaths(out);
    if (parts == null) throw _Unreadable('a changed path is not valid UTF-8');
    final res = <TreeChange>[];
    for (var i = 0; i < parts.length; i += 2) {
      final m = RegExp(r'^:(\d{6}) (\d{6}) [0-9a-f]+ [0-9a-f]+ [A-Z]\d*$').firstMatch(parts[i]);
      if (m == null || i + 1 >= parts.length) throw _Unreadable('diff-tree output not understood');
      res.add((path: parts[i + 1], oldMode: m.group(1)!, newMode: m.group(2)!));
    }
    return res;
  }

  /// The text of the regular file [path] at [treeish]; null when it is absent or not a regular file.
  String? file(String treeish, String path) {
    final ls = utf8.decode(bytes(['ls-tree', '-z', '--full-tree', treeish, '--', path], 'ls-tree $path'), allowMalformed: true);
    // The name must come back unchanged: `docs/reviews/` would list the folder and answer with its first file.
    final m = RegExp(r'^(\d{6}) blob ([0-9a-f]+)\t([^\u0000]*)\u0000$').firstMatch(ls);
    if (m == null || m.group(3) != path || !_regularOrAbsent.contains(m.group(1))) return null;
    return utf8.decode(bytes(['cat-file', 'blob', m.group(2)!], 'reading $path'), allowMalformed: true);
  }
}

String _short(String sha) => sha.length > 9 ? sha.substring(0, 9) : sha;

String _list(Iterable<String> paths) {
  final all = paths.map(escapeForNote).toList();
  return all.length <= 8 ? all.join(', ') : '${all.take(8).join(', ')} and ${all.length - 8} more';
}

/// Judges the landing of [head] (the tip of branch [branch]) on [base] (the tip it lands on).
///
/// [landed] is the merge commit when it already exists: its own tree is then graded, and it must itself equal git's merge
/// of its parents outside RECORD files. Without it the merge git would make is graded.
BindingResult checkReviewBinding(GitRun gitRun, {required String base, required String head, required String branch, String? landed}) {
  final git = _Git(gitRun);
  try {
    final m = git.commit(base);
    final h = git.commit(head);
    final l = landed == null ? null : git.commit(landed);
    final target = l ?? git.mergeTree(m, h).tree;

    final registries = <BlastRegistry>[
      for (final t in [m, target])
        if (git.file(t, blastRegistryPath) case final String text) parseBlastRegistry(text),
    ];
    if (registries.isEmpty) throw _Unreadable('$blastRegistryPath exists neither on the base nor in the merge');

    // 1. the tier of what lands
    final changed = git.changes('$m^{tree}', '$target^{tree}');
    final paths = [for (final c in changed) c.path];
    var tier = 'feature';
    for (final c in changed) {
      for (final reg in registries) {
        final t = blastTierFor(c.path, reg);
        if (blastTierRank(t) < 0) throw _Unreadable('unknown tier "$t" for ${escapeForNote(c.path)} in $blastRegistryPath');
        tier = maxBlastTier(tier, t);
      }
      if (tier != strictTier && isMigrationSqlPath(c.path) && c.newMode != '000000') {
        // Read first, decide after: contentForcesCatastrophic swallows a throwing reader as "not strict".
        final sql = git.file(target, c.path);
        if (sql == null) throw _Unreadable('${escapeForNote(c.path)} is not a readable regular file');
        if (contentForcesCatastrophic(c.path, fileExists: (_) => true, readFile: (_) => sql)) tier = strictTier;
      }
    }
    if (tier != strictTier) return BindingResult(BindingWord.notStrict, tier: tier, paths: paths);

    // 2. the record and its two reviews; 3. the binding of each
    final reasons = <String>[];
    final recordPath = 'docs/plan-reviews/${recordSlug(branch)}.md';
    final record = git.file(h, recordPath);
    if (record == null) {
      reasons.add('no review record at $recordPath');
    } else if (!recordBranchFieldMatches(record, branch)) {
      reasons.add('$recordPath does not name the branch "$branch"');
    } else {
      for (final (field, ref, dir, label) in const [
        ('bpass', 'bpass_review', 'docs/reviews/', 'code review'),
        ('hermes', 'hermes_report', 'docs/audit/', 'Hermes report'),
      ]) {
        final accepted = _field(record, field);
        final path = _field(record, ref);
        if (accepted != 'accepted') {
          reasons.add('the $label is not accepted in $recordPath (`$field: accepted` is missing)');
        } else if (path == null || !path.startsWith(dir) || path.contains('..')) {
          // Two folders, so one file can never be both reviews.
          reasons.add('$recordPath: `$ref:` must name its own file under $dir');
        } else {
          reasons.addAll(_judgeReview(git, path: path, label: label, m: m, h: h, landed: l, registries: registries));
        }
      }
    }
    return BindingResult(reasons.isEmpty ? BindingWord.ok : BindingWord.refused, tier: tier, reasons: reasons, paths: paths);
  } on _Unreadable catch (e) {
    return BindingResult(BindingWord.unreadable, reasons: [e.why]);
  } catch (e) {
    return BindingResult(BindingWord.unreadable, reasons: ['internal error: ${e.runtimeType}']);
  }
}

/// The value of [key] in the frontmatter of [content]; null when there is no frontmatter, or not exactly one such line.
String? _field(String content, String key) {
  final fm = recordFrontmatter(content);
  if (fm == null) return null;
  final all = RegExp('^${RegExp.escape(key)}:[ \\t]*(.*)\$', multiLine: true).allMatches(fm).toList();
  if (all.length != 1) return null;
  final v = all.single.group(1)!.trim();
  return v.isEmpty ? null : v;
}

List<String> _judgeReview(_Git git,
    {required String path, required String label, required String m, required String h, required String? landed, required List<BlastRegistry> registries}) {
  final text = git.file(h, path);
  if (text == null) return ['the $label $path is not in the branch'];
  if (_field(text, 'verdict') != 'accepted') return ['the $label $path has no `verdict: accepted` in its frontmatter'];
  final r = _field(text, 'reviewed_commit');
  if (r == null || !isFullHexObjectName(r)) {
    return ['the $label $path has no `reviewed_commit:` with a full commit name: which code did it approve?'];
  }
  if (!git.isCommit(r) || !git.isAncestor(r, h)) {
    return ['the $label $path approves ${_short(r)}, which is not in this branch (rebased or amended after the review?)'];
  }
  final after = <String>[];
  final walk = git.text(['rev-list', '--parents', h, '^$r', '^$m'], 'rev-list');
  final commits = [
    for (final line in walk.split('\n'))
      if (line.trim().isNotEmpty) line.trim().split(' '),
    if (landed != null) git.text(['rev-list', '--parents', '-n', '1', landed], 'rev-list').split(' '),
  ];
  for (final c in commits) {
    final sha = c.first;
    final parents = c.skip(1).toList();
    if (parents.isEmpty || parents.length > 2) {
      after.add('${_short(sha)} has ${parents.length} parents');
      continue;
    }
    final from = parents.length == 1 ? '${parents.single}^{tree}' : git.mergeTree(parents[0], parents[1]).tree;
    final code = [
      for (final d in git.changes(from, '$sha^{tree}'))
        if (!isRecordChange(d, registries)) d.path,
    ];
    if (code.isNotEmpty) {
      after.add('${_short(sha)} ${parents.length == 1 ? 'changes' : 'is a merge that differs from git\'s own in'} ${_list(code)}');
    }
  }
  if (after.isEmpty) return const [];
  return [
    'the $label $path approves ${_short(r)}; code changed after it: ${after.join('; ')}. Have the change reviewed, then set '
        '`reviewed_commit:` to the new commit',
  ];
}
