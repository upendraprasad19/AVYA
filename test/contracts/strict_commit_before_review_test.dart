// test/contracts/strict_commit_before_review_test.dart
//
// docs/plans/strict-tier-part2.md U4, U5, U2b: catastrophic code may be committed before its review only on a feature
// branch that said `reviewFirst false`. The REAL scripts/check_code_review_pass_exists.dart in throwaway repositories.
// That such code cannot be merged is test/scripts/review_binding_test.dart and the tests of the merge scripts.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/check_code_review_pass_exists.dart' show featureBranchOf, mayCommitBeforeReview;
import '../helpers/merge_scope_repo.dart';
import '../helpers/spawn.dart';

const _definer = 'create function f() returns int language sql security definer as \$\$ select 1 \$\$;\n';
const _later = 'not reviewed yet, on a feature branch with reviewFirst=false';
const _refused = 'requires a STAGED review file';

ScopeRepo _repo({String branch = 'feat'}) {
  final r = ScopeRepo.create(prefix: 'strict_commit_');
  r.write(kDocPath, 'a\n');
  r.commitAll('base');
  r.checkoutNew(branch);
  r.installGate();
  return r;
}

void _choose(ScopeRepo r, String branch, String value) => r.must(['config', '--add', 'branch.$branch.reviewFirst', value]);

void _stage(ScopeRepo r, String path, String text) {
  r.write(path, text);
  r.stage([path]);
}

String _all(ProcessResult p) => '${p.stdout}${p.stderr}';

void _passes(ProcessResult p) {
  expect(p.exitCode, 0, reason: _all(p));
  expect(p.stdout, contains(_later), reason: _all(p));
}

void _refuses(ProcessResult p, [String why = _refused]) {
  expect(p.exitCode, 1, reason: _all(p));
  expect(p.stderr, contains(why), reason: _all(p));
  expect(p.stdout, isNot(contains(_later)));
}

void main() {
  test('the decision: a named feature branch and exactly one `false`', () {
    bool may(String? ref, List<String> v) => mayCommitBeforeReview(headRef: ref, reviewFirst: v);
    expect(may('refs/heads/feat', ['false']), isTrue);
    for (final ref in [null, '', 'refs/heads/', 'refs/heads/main', 'refs/heads/develop', 'refs/heads/Main', 'refs/heads/DEVELOP', 'refs/tags/a-longer-name', 'refs/remotes/origin/feat',
        'feat', 'HEAD']) {
      expect(may(ref, ['false']), isFalse, reason: '$ref');
    }
    for (final v in [<String>[], [''], ['true'], ['False'], ['no'], ['0'], [' false'], ['false', 'false'], ['true', 'false']]) {
      expect(may('refs/heads/feat', v), isFalse, reason: '$v');
    }
    expect(featureBranchOf('refs/heads/x/main'), 'x/main');
  });

  test('strict by path, by content, and a draft: passes with `false`, refused with both commands when nothing was chosen', () {
    for (final (path, text) in const [
      (kCatPath, 'pay\n'),
      ('supabase/migrations/001_plain.sql', _definer),
      ('supabase/local/drafts/plain.sql', _definer),
      ('test/sql/plain_draft.sql', _definer),
      ('supabase/local/drafts/x_rls_y.sql', 'select 1;\n'),
    ]) {
      final r = _repo();
      _stage(r, path, text);
      final before = r.gate();
      _refuses(before);
      expect(before.stderr, contains("git config 'branch.feat.reviewFirst' false"), reason: path);
      expect(before.stderr, contains("git config 'branch.feat.reviewFirst' true"), reason: path);
      _choose(r, 'feat', 'false');
      _passes(r.gate());
    }
  });

  test('the printed command works for a branch name the shell would read', () {
    const branch = "it's\$(x)&y";
    final r = _repo(branch: branch);
    _stage(r, kCatPath, 'pay\n');
    final line = (r.gate().stderr as String).split('\n').firstWhere((l) => l.contains(' false '));
    final command = line.trim().split('    ').first;
    final p = runSpawn('sh', ['-c', command],
        why: 'strict_commit: the printed command', workingDirectory: r.dir, extraEnv: r.env, allowControl: ScopeRepo.allowControl);
    expect(p.exitCode, 0, reason: '$command: ${p.stderr}');
    _passes(r.gate());
  });

  test('main, develop and a detached HEAD stay blocked, also with the choice stored for them', () {
    final r = _repo(branch: 'develop');
    for (final b in ['main', 'develop', 'HEAD']) {
      _choose(r, b, 'false');
    }
    _stage(r, kCatPath, 'pay\n');
    _refuses(r.gate());
    r.must(['symbolic-ref', 'HEAD', 'refs/heads/main']);
    final onMain = r.gate();
    _refuses(onMain);
    expect(onMain.stderr, isNot(contains('git config')), reason: 'no way out is offered on main');
    r.must(['checkout', '-q', '--detach']);
    _refuses(r.gate());
  });

  test('`true`, two values, a global value and the choice of another branch: blocked', () {
    final r = _repo();
    _stage(r, kCatPath, 'pay\n');
    _choose(r, 'other', 'false');
    _refuses(r.gate());
    final global = File(r.configFile);
    global.writeAsStringSync('[branch "feat"]\n\treviewFirst = false\n');
    _refuses(r.gate());
    global.writeAsStringSync('');
    _choose(r, 'feat', 'true');
    _refuses(r.gate());
    _choose(r, 'feat', 'false');
    _refuses(r.gate());
  });

  test('a branch with slash and dots, and a linked worktree', () {
    final r = _repo();
    r.must(['branch', 'x/v1.2/main']);
    final w = r.linkedWorktree('linked', 'x/v1.2/main');
    w.installGate();
    _stage(w, kCatPath, 'pay\n');
    _refuses(w.gate());
    _choose(r, 'x/v1.2/main', 'false');
    _passes(w.gate());
  });

  test('a review that is staged but not accepted follows the same choice', () {
    final r = _repo();
    _stage(r, kCatPath, 'pay\n');
    final name = RegExp(r'docs/reviews/[0-9a-f]{12}-review\.md').firstMatch(r.gate().stderr as String)!.group(0)!;
    _stage(r, name, '---\nverdict: pending\n---\n');
    _refuses(r.gate(), 'verdict is not "accepted"');
    _choose(r, 'feat', 'false');
    _passes(r.gate());
  });

  test('an unreadable index is refused, whatever the branch chose', () {
    final r = _repo();
    _choose(r, 'feat', 'false');
    _stage(r, kCatPath, 'pay\n');
    r.write('.git/index', 'garbage');
    _refuses(r.gate(), 'could not read the staged paths');
  });

  test('lower tiers: as before, nothing is asked', () {
    final r = _repo();
    for (final (path, tier) in const [
      ('lib/core/services/x.dart', 'account'),
      ('supabase/migrations/001_plain.sql', 'platform'),
      ('supabase/local/drafts/plain.sql', 'platform'),
      ('supabase/local/drafts/README.md', 'platform'),
      ('test/sql/plain.sql', 'platform'),
    ]) {
      _stage(r, path, path == 'test/sql/plain.sql' || path.endsWith('.md') ? _definer : 'select 1;\n');
      final p = r.gate();
      expect(p.exitCode, 0, reason: '$path: ${_all(p)}');
      expect(p.stdout, contains('PASS: max blast-radius = $tier'), reason: path);
      expect(_all(p), isNot(contains('reviewFirst')), reason: path);
    }
  });

  test('the draft deleted in the apply commit is not read; the migration beside it is strict', () {
    final r = _repo();
    _stage(r, 'supabase/local/drafts/plain.sql', _definer);
    r.must(['commit', '-q', '-m', 'draft']);
    r.must(['rm', '-q', 'supabase/local/drafts/plain.sql']);
    final deleted = r.gate();
    expect(deleted.exitCode, 0, reason: _all(deleted));
    _stage(r, 'supabase/migrations/001_plain.sql', _definer);
    _refuses(r.gate());
  });

  test('a sync of main with strict code resolved by hand follows the choice', () {
    final sc = SyncScenario.build(installGate: true, featureFiles: {'own.txt': 'mine\n'}, mainFiles: {kCatPath: 'v2\n'});
    _stage(sc.repo, kCatPath, 'v2 by hand\n');
    _refuses(sc.repo.gate());
    _choose(sc.repo, 'feature', 'false');
    _passes(sc.repo.gate());
  });

  group('safe_commit.sh reminds of the merge rule', () {
    ProcessResult commit(ScopeRepo r, String message) => runSpawn('sh', ['scripts/safe_commit.sh', message],
        why: 'strict_commit: the commit wrapper', workingDirectory: r.dir, extraEnv: r.env, allowControl: ScopeRepo.allowControl);
    ScopeRepo wrapped() {
      final r = _repo();
      for (final f in ['safe_commit.sh', '_git_lock.sh']) {
        File('scripts/$f').copySync('${r.dir}/scripts/$f');
      }
      return r;
    }

    const note = '[safe_commit] NOTE: catastrophic.';

    test('after a strict commit only; the exit code stays', () {
      final r = wrapped();
      _stage(r, kDocPath, 'b\n');
      final strict = commit(r, 'x\n\nBlast-radius: catastrophic');
      expect(strict.exitCode, 0, reason: _all(strict));
      expect(strict.stdout, contains(note));
      for (final m in ['x\n\nBlast-radius: platform', 'no trailer, says catastrophic']) {
        _stage(r, kDocPath, '$m\n');
        final p = commit(r, m);
        expect(p.exitCode, 0, reason: _all(p));
        expect(p.stdout, isNot(contains(note)), reason: m);
      }
      final nothing = commit(r, 'x\n\nBlast-radius: catastrophic');
      expect(nothing.exitCode, isNot(0));
      expect(nothing.stdout, isNot(contains(note)));
    });
  });
}
