// test/scripts/review_binding_test.dart
//
// scripts/review_binding_lib.dart against REAL git histories (docs/plans/strict-tier-ci-first.md section 4): after the
// commit the two accepted reviews name, only records and clean merges may follow. Each refusal here is a way unreviewed
// strict code could reach `main`; each allowance is a normal flow that must not be refused.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/blast_radius_tier_lib.dart';
import '../../scripts/review_binding_lib.dart';
import '../helpers/merge_scope_repo.dart';
import '../helpers/spawn.dart';

const _registry = '''
default_tier: feature
paths:
  - { glob: "supabase/functions/verify-payment/**", tier: catastrophic }
  - { glob: "docs/blast_radius.yaml", tier: platform }
  - { glob: "docs/architecture/hooks.md", tier: platform }
  - { glob: "docs/**", tier: feature }
  - { glob: "lib/core/**", tier: account }
  - { glob: "supabase/**", tier: platform }
''';

const _bpass = 'docs/reviews/feat-review.md';
const _hermes = 'docs/audit/hermes-feat.md';
const _record = 'docs/plan-reviews/feat.md';

String _review(String? sha, {String verdict = 'accepted'}) =>
    '---\nverdict: $verdict\n${sha == null ? '' : 'reviewed_commit: $sha\n'}---\nText.\n';

String _lines(String mark, {String top = 'top', String bottom = 'bottom'}) =>
    [top, for (var i = 0; i < 12; i++) 'line $i', mark, for (var i = 12; i < 24; i++) 'line $i', bottom, ''].join('\n');

class _Fix {
  _Fix() : r = ScopeRepo.create(prefix: 'review_binding_') {
    r.write('docs/blast_radius.yaml', _registry);
    r.must(['add', '-f', 'docs/blast_radius.yaml']);
    r.write(kCatPath, _lines('middle'));
    r.write('lib/core/a.dart', 'a\n');
    r.write('docs/sot_registry.yaml', 'one\n');
    r.commitAll('base');
    r.checkoutNew('feat');
  }

  final ScopeRepo r;

  /// A strict change on `feat`; returns its commit.
  String strict([String content = 'reviewed']) {
    r.write(kCatPath, _lines(content));
    return r.commitAll('strict change');
  }

  void accept(String? bpassSha, {String? hermesSha, bool hermes = true, String hermesVerdict = 'accepted'}) {
    r.write(_record, '---\nbranch: feat\nreview_rounds: 2\nbpass: accepted\nbpass_review: $_bpass\n'
        '${hermes ? 'hermes: accepted\nhermes_report: $_hermes\n' : ''}---\n');
    r.write(_bpass, _review(bpassSha));
    if (hermes) r.write(_hermes, _review(hermesSha ?? bpassSha, verdict: hermesVerdict));
    r.commitAll('reviews accepted');
  }

  /// A commit on `main` made by [change], then back to `feat`.
  void onMain(void Function() change) {
    r.checkout('main');
    change();
    r.commitAll('main moves');
    r.checkout('feat');
  }

  BindingResult judge({String base = 'main', String head = 'feat', String branch = 'feat', String? landed}) =>
      checkReviewBinding(r.runner(), base: base, head: head, branch: branch, landed: landed);
}

void _expect(BindingResult r, BindingWord word, [String? reason]) {
  expect(r.word, word, reason: r.reasons.join('\n'));
  if (reason != null) expect(r.reasons.join('\n'), contains(reason));
}

void main() {
  late _Fix f;
  setUp(() => f = _Fix());

  group('the reviews', () {
    test('strict without a review record: refused', () {
      f.strict();
      _expect(f.judge(), BindingWord.refused, 'no review record');
    });
    test('both reviews name the strict commit: ok', () {
      f.accept(f.strict());
      _expect(f.judge(), BindingWord.ok);
    });
    test('the code review alone is not enough', () {
      f.accept(f.strict(), hermes: false);
      _expect(f.judge(), BindingWord.refused, 'the Hermes report is not accepted');
    });
    test('a Hermes report that is not accepted: refused', () {
      f.accept(f.strict(), hermesVerdict: 'pending');
      _expect(f.judge(), BindingWord.refused, 'has no `verdict: accepted`');
    });
    test('a review that names no commit, or a short one: refused', () {
      final sha = f.strict();
      f.accept(null, hermesSha: sha);
      _expect(f.judge(), BindingWord.refused, 'the code review $_bpass has no `reviewed_commit:`');
      f.accept(sha.substring(0, 12), hermesSha: sha);
      _expect(f.judge(), BindingWord.refused, 'the code review $_bpass has no `reviewed_commit:`');
    });
    test('a commit that does not exist, or was amended away: refused', () {
      final sha = f.strict();
      f.accept('a' * 40, hermesSha: sha);
      _expect(f.judge(), BindingWord.refused, 'which is not in this branch');
      f.r.must(['checkout', '-q', '-B', 'feat', 'main']);
      f.strict('rewritten');
      f.accept(sha);
      _expect(f.judge(), BindingWord.refused, 'which is not in this branch');
    });
    test('one file cannot be both reviews, and a review outside its folder does not count', () {
      final sha = f.strict();
      f.accept(sha);
      f.r.write(_record, '---\nbranch: feat\nbpass: accepted\nbpass_review: $_bpass\nhermes: accepted\nhermes_report: $_bpass\n---\n');
      f.r.commitAll('one file twice');
      _expect(f.judge(), BindingWord.refused, 'must name its own file under docs/audit/');
    });
    test('a folder named instead of a file does not count', () {
      final sha = f.strict();
      f.accept(sha);
      f.r.write(_record, File('${f.r.dir}/$_record').readAsStringSync().replaceFirst(_bpass, 'docs/reviews/'));
      f.r.commitAll('folder');
      _expect(f.judge(), BindingWord.refused, 'the code review docs/reviews/ is not in the branch');
    });
    test('the record of another branch does not count', () {
      f.accept(f.strict());
      f.r.write(_record, File('${f.r.dir}/$_record').readAsStringSync().replaceFirst('branch: feat', 'branch: other'));
      f.r.commitAll('wrong branch');
      _expect(f.judge(), BindingWord.refused, 'does not name the branch');
    });
  });

  group('what may follow the reviews', () {
    test('one more line of strict code: refused, naming the file', () {
      f.accept(f.strict());
      f.strict('sneaked in');
      _expect(f.judge(), BindingWord.refused, kCatPath);
    });
    test('a lower-tier code line or a test file: refused too', () {
      f.accept(f.strict());
      f.r.write('test/x_test.dart', 'x\n');
      f.r.commitAll('test only');
      _expect(f.judge(), BindingWord.refused, 'test/x_test.dart');
    });
    test('a change that is undone later is still seen', () {
      f.accept(f.strict());
      f.strict('in');
      f.strict();
      _expect(f.judge(), BindingWord.refused, kCatPath);
    });
    test('records: allowed', () {
      f.accept(f.strict());
      f.r.write('docs/sot_registry.yaml', 'two\n');
      f.r.write('backups/applied_migrations.json', '[]\n');
      f.r.write('lib/features/x/CLAUDE.md', 'prose\n');
      f.r.commitAll('records');
      _expect(f.judge(), BindingWord.ok);
    });
    test('protected texts and the tier list are code', () {
      for (final p in ['docs/architecture/hooks.md', 'docs/blast_radius.yaml', 'lib/core/CLAUDE.md']) {
        f = _Fix();
        f.accept(f.strict());
        f.r.write(p, p.endsWith('.yaml') ? '$_registry\n# more\n' : 'text\n');
        f.r.must(['add', '-f', p]);
        f.r.commitAll('edit');
        _expect(f.judge(), BindingWord.refused, p);
      }
    });
    test('a path the branch itself lowered to feature is still code', () {
      f.r.write('docs/blast_radius.yaml', _registry.replaceFirst('hooks.md", tier: platform', 'hooks.md", tier: feature'));
      f.r.commitAll('lower a tier');
      f.accept(f.strict());
      f.r.write('docs/architecture/hooks.md', 'text\n');
      f.r.commitAll('edit');
      _expect(f.judge(), BindingWord.refused, 'docs/architecture/hooks.md');
    });
    test('a record path that becomes a symlink: refused', () {
      f.accept(f.strict());
      Link('${f.r.dir}/docs/link.md').createSync('../$kCatPath');
      f.r.commitAll('symlink');
      _expect(f.judge(), BindingWord.refused, 'docs/link.md');
    }, skip: Platform.isWindows ? 'symlinks need rights on Windows' : false);
    test('a fix after the review: refused until BOTH reviews name it', () {
      final first = f.strict();
      f.accept(first);
      final fix = f.strict('fixed finding');
      f.accept(fix, hermesSha: first);
      _expect(f.judge(), BindingWord.refused, 'the Hermes report');
      f.accept(fix);
      _expect(f.judge(), BindingWord.ok);
    });
  });

  group('merges after the reviews', () {
    test('a clean merge of main, both sides in the same strict file: ok', () {
      f.accept(f.strict());
      f.onMain(() => f.r.write(kCatPath, _lines('middle', top: 'main changed this')));
      f.r.must(['merge', '-q', '--no-edit', 'main']);
      expect(File('${f.r.dir}/$kCatPath').readAsStringSync(), allOf(contains('main changed this'), contains('reviewed')));
      _expect(f.judge(), BindingWord.ok);
    });
    test('a conflict in strict code resolved by hand: refused', () {
      f.accept(f.strict());
      f.onMain(() => f.r.write(kCatPath, _lines('main says otherwise')));
      expect(f.r.git(['merge', '-q', '--no-edit', 'main']).exitCode, isNot(0));
      f.r.write(kCatPath, _lines('by hand'));
      f.r.commitAll('resolved');
      _expect(f.judge(), BindingWord.refused, 'differs from git\'s own in $kCatPath');
    });
    test('a conflict in a record resolved by hand: ok', () {
      f.accept(f.strict());
      f.r.write('docs/sot_registry.yaml', 'branch\n');
      f.r.commitAll('record');
      f.onMain(() => f.r.write('docs/sot_registry.yaml', 'main\n'));
      expect(f.r.git(['merge', '-q', '--no-edit', 'main']).exitCode, isNot(0));
      f.r.write('docs/sot_registry.yaml', 'both\n');
      f.r.commitAll('resolved');
      _expect(f.judge(), BindingWord.ok);
    });
    test('an edit slipped into a clean merge: refused', () {
      f.accept(f.strict());
      f.onMain(() => f.r.write('lib/core/b.dart', 'b\n'));
      f.r.must(['merge', '-q', '--no-commit', '--no-ff', 'main']);
      f.r.write(kCatPath, _lines('slipped in'));
      f.r.commitAll('merge main');
      _expect(f.judge(), BindingWord.refused, kCatPath);
    });
    test('`-s ours` drops what main did: refused', () {
      f.accept(f.strict());
      f.onMain(() => f.r.write('lib/core/a.dart', 'main fix\n'));
      f.r.must(['merge', '-q', '--no-edit', '-s', 'ours', 'main']);
      _expect(f.judge(), BindingWord.refused, 'lib/core/a.dart');
    });
    test('an unreviewed sibling branch merged in: refused', () {
      f.accept(f.strict());
      f.r.must(['checkout', '-q', '-b', 'sibling', 'main']);
      f.r.write('lib/core/c.dart', 'c\n');
      f.r.commitAll('sibling work');
      f.r.checkout('feat');
      f.r.must(['merge', '-q', '--no-edit', 'sibling']);
      _expect(f.judge(), BindingWord.refused, 'lib/core/c.dart');
    });
    test('an octopus merge: refused', () {
      f.accept(f.strict());
      for (final b in ['o1', 'o2']) {
        f.r.must(['checkout', '-q', '-b', b, 'main']);
        f.r.write('docs/$b.md', '$b\n');
        f.r.commitAll(b);
      }
      f.r.checkout('feat');
      f.r.must(['merge', '-q', '--no-edit', 'o1', 'o2']);
      _expect(f.judge(), BindingWord.refused, 'has 3 parents');
    });
    test('main reverted by hand after a clean merge: refused', () {
      f.accept(f.strict());
      f.onMain(() => f.r.write('lib/core/a.dart', 'main fix\n'));
      f.r.must(['merge', '-q', '--no-edit', 'main']);
      f.r.write('lib/core/a.dart', 'a\n');
      f.r.commitAll('undo');
      _expect(f.judge(), BindingWord.refused, 'lib/core/a.dart');
    });
  });

  group('is it strict?', () {
    test('account and platform changes: not-strict, no review asked', () {
      f.r.write('lib/core/a.dart', 'b\n');
      f.r.write('supabase/migrations/001_x.sql', 'select 1;\n');
      f.r.commitAll('platform');
      final r = f.judge();
      _expect(r, BindingWord.notStrict);
      expect(r.tier, 'platform');
    });
    test('SECURITY DEFINER in a plainly named migration is strict', () {
      f.r.write('supabase/migrations/001_x.sql', 'create function f() returns int\nsecurity\n  definer as \$\$ \$\$;\n');
      f.r.commitAll('sql');
      _expect(f.judge(), BindingWord.refused, 'no review record');
    });
    test('SECURITY DEFINER in the draft of a migration is strict; its deletion beside lower-tier code is not', () {
      f.r.write('supabase/local/drafts/x.sql', 'create function f() returns int security definer as \$\$ \$\$;\n');
      f.r.commitAll('draft');
      _expect(f.judge(), BindingWord.refused, 'no review record');
      f.r.must(['checkout', '-q', 'main']);
      f.r.must(['merge', '-q', '--ff-only', 'feat']);
      f.r.must(['checkout', '-q', 'feat']);
      f.r.remove('supabase/local/drafts/x.sql');
      f.r.commitAll('gone');
      _expect(f.judge(), BindingWord.notStrict);
    });
    test('a strict file moved out of its folder is still strict', () {
      f.r.must(['mv', kCatPath, 'docs/moved.md']);
      f.r.commitAll('move');
      _expect(f.judge(), BindingWord.refused, 'no review record');
    });
    test('a branch that deletes the strict rule is judged by the rule on main', () {
      f.r.write('docs/blast_radius.yaml', _registry.replaceFirst(RegExp(r'  - \{ glob: "supabase/functions/verify.*\n'), ''));
      f.strict();
      _expect(f.judge(), BindingWord.refused, 'no review record');
    });
    test('main moved a strict file, the branch is behind and lower tier: not-strict', () {
      f.r.write('lib/core/a.dart', 'b\n');
      f.r.commitAll('account');
      f.onMain(() => f.r.write(kCatPath, _lines('main')));
      _expect(f.judge(), BindingWord.notStrict);
    });
    test('a conflict on a lower tier is not refused here', () {
      f.r.write('lib/core/a.dart', 'b\n');
      f.r.commitAll('account');
      f.onMain(() => f.r.write('lib/core/a.dart', 'c\n'));
      _expect(f.judge(), BindingWord.notStrict);
    });
  });

  group('a merge commit that already exists', () {
    String land({bool dirty = false}) {
      f.r.checkout('main');
      f.r.must(['merge', '-q', '--no-ff', '--no-commit', 'feat']);
      if (dirty) f.r.write(kCatPath, _lines('added while landing'));
      return f.r.commitAll('land');
    }

    test('equal to the clean merge: ok', () {
      f.accept(f.strict());
      final sha = land();
      _expect(f.judge(base: '$sha^1', head: '$sha^2', landed: sha), BindingWord.ok);
    });
    test('with code of its own: refused', () {
      f.accept(f.strict());
      final sha = land(dirty: true);
      _expect(f.judge(base: '$sha^1', head: '$sha^2', landed: sha), BindingWord.refused, kCatPath);
    });
  });

  group('what cannot be read is refused', () {
    test('no tier list on either side', () {
      f.r.checkout('main');
      f.r.must(['rm', '-q', '--cached', 'docs/blast_radius.yaml']);
      f.r.remove('docs/blast_radius.yaml');
      f.r.commitAll('no registry');
      f.r.must(['checkout', '-q', '-B', 'feat']);
      f.r.write('x.txt', 'x\n');
      f.r.commitAll('x');
      _expect(f.judge(), BindingWord.unreadable, 'exists neither');
    });
    test('a tier name that does not exist', () {
      f.r.write('docs/blast_radius.yaml', _registry.replaceFirst('tier: account', 'tier: acount'));
      f.r.write('lib/core/a.dart', 'b\n');
      f.r.commitAll('typo');
      _expect(f.judge(), BindingWord.unreadable, 'unknown tier "acount"');
    });
    test('an unknown revision, and histories without a common start', () {
      _expect(f.judge(head: 'nope'), BindingWord.unreadable);
      f.r.must(['checkout', '-q', '--orphan', 'alone']);
      f.r.commitAll('alone');
      _expect(f.judge(head: 'alone', branch: 'alone'), BindingWord.unreadable, 'merge-tree');
    });
    test('git failing at ANY of its calls never allows the merge', () {
      f.accept(f.strict());
      f.onMain(() => f.r.write('lib/core/b.dart', 'b\n'));
      f.r.must(['merge', '-q', '--no-edit', 'main']);
      final real = f.r.runner();
      var calls = 0;
      checkReviewBinding((a) {
        calls++;
        return real(a);
      }, base: 'main', head: 'feat', branch: 'feat');
      expect(calls, greaterThan(15));
      for (var bad = 1; bad <= calls; bad++) {
        for (final broken in <({int exitCode, List<int> stdout})?>[null, (exitCode: 128, stdout: const <int>[])]) {
          var n = 0;
          final r = checkReviewBinding((a) => ++n == bad ? broken : real(a), base: 'main', head: 'feat', branch: 'feat');
          expect(r.allowsMerge, isFalse, reason: 'call $bad of $calls failed and the merge was allowed');
        }
      }
    });
  });

  test('the first matching rule decides, as in the real tier list', () {
    final real = parseBlastRegistry(File('docs/blast_radius.yaml').readAsStringSync());
    expect(blastTierFor('docs/architecture/hooks.md', real), 'platform');
    expect(blastTierFor('docs/sot_registry.yaml', real), 'feature');
    expect(blastTierFor('docs/blast_radius.yaml', real), 'platform');
    expect(blastTierFor('CLAUDE.md', real), 'platform');
    expect(blastTierFor(kCatPath, real), 'catastrophic');
    // The draft of a migration by its name (docs/plans/strict-tier-part2.md U2b), and two old scripts that are no drafts.
    for (final word in ['pseudonymize', 'rls', 'security_definer']) {
      expect(blastTierFor('supabase/local/drafts/a_${word}_b.sql', real), 'catastrophic', reason: word);
      expect(blastTierFor('test/sql/a_${word}_b_draft.sql', real), 'catastrophic', reason: word);
    }
    for (final p in ['supabase/local/drafts/plain.sql', 'supabase/local/drafts/README.md', 'test/sql/rls_initplan_ab_verify.sql',
        'test/sql/security_definer_anon_revoke.sql']) {
      expect(blastTierFor(p, real), isNot('catastrophic'), reason: p);
    }
  });

  test('the command: last line and exit code for each answer', () {
    final repo = Directory.current.path;
    ({int code, String last}) run(List<String> args) {
      final p = runSpawn(dartBin(), ['$repo/scripts/review_binding.dart', ...args],
          why: 'review_binding CLI', workingDirectory: f.r.dir, extraEnv: f.r.env, allowControl: ScopeRepo.allowControl);
      return (code: p.exitCode, last: (p.stdout as String).trim().split('\n').last);
    }

    const base = ['--base', 'main', '--head', 'feat', '--branch', 'feat'];
    expect(run(base), (code: 0, last: 'binding: not-strict'));
    final sha = f.strict();
    expect(run(base), (code: 1, last: 'binding: refused'));
    f.accept(sha);
    expect(run(base), (code: 0, last: 'binding: ok'));
    expect(run(['--base', 'main', '--head', 'nope', '--branch', 'feat']), (code: 2, last: 'binding: unreadable'));
    expect(run(['--base', 'main']), (code: 2, last: 'binding: unreadable'));
  });
}
