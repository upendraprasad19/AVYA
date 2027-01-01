// test/scripts/safe_merge_test.dart
//
// END-TO-END coverage for scripts/safe_merge.sh (Unit 3c, discipline-tooling
// hardening batch, 2026-08-03). Builds a real bare "remote" + a real
// "primary" clone in throwaway directories and runs the actual script
// against them, asserting exit codes and HEAD movement -- not a mocked git.
//
// WHY THIS EXISTS: before this unit, the merge-into-main step had no wrapper
// at all -- just a raw `git merge --no-ff <branch>`, exempted by
// git_safety_hook.dart as an integration op. That is exactly the moment
// "is local main caught up with origin/main" matters most. This test proves
// the new wrapper actually refuses onto a stale base rather than merging
// silently, mirroring the seeded-stale-origin scenario the plan called for.
//
// ENV SCRUBBING IS LOAD-BEARING -- see plan_review_record_gate_e2e_test.dart's
// header for why (feedback_mistake_git_hook_env_leak): a surrounding git hook
// exports GIT_DIR/GIT_WORK_TREE, which override BOTH `workingDirectory:` and
// `-C <path>`, so an unscrubbed child git would operate on the REAL repo.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/script_closure_fixture.dart';
import '../helpers/spawn.dart';

ProcessResult _run(String exe, List<String> args, String cwd,
    {Map<String, String>? extra}) {
  return runSpawn(exe, args,
      why: 'safe_merge e2e: $exe ${args.join(' ')} (in $cwd)',
      workingDirectory: cwd,
      extraEnv: extra ?? const <String, String>{},
      runInShell: true);
}

String _fileUri(String path) => 'file:///${path.replaceAll('\\', '/')}';

void main() {
  final srcRoot = Directory.current.path;
  late Directory tmp;
  late String remote; // bare "origin"
  late String primary; // clone acting as the primary worktree

  void copyScripts(String repoPath) {
    Directory('$repoPath/scripts').createSync(recursive: true);
    for (final f in const ['safe_merge.sh', '_git_lock.sh']) {
      File('$srcRoot/scripts/$f').copySync('$repoPath/scripts/$f');
    }
    // The strict check blocks what it cannot judge, so every fixture has it and a tier list.
    copyScriptClosure(srcRoot, repoPath, const ['scripts/review_binding.dart']);
    Directory('$repoPath/docs').createSync(recursive: true);
    File('$srcRoot/docs/blast_radius.yaml').copySync('$repoPath/docs/blast_radius.yaml');
  }

  void build() {
    tmp = Directory.systemTemp.createTempSync('safe_merge_e2e_');
    remote = '${tmp.path}/remote.git';
    primary = '${tmp.path}/primary';

    Directory(remote).createSync(recursive: true);
    expect(_run('git', ['init', '-q', '--bare', '-b', 'main', '.'], remote)
        .exitCode, 0);

    Directory(primary).createSync(recursive: true);
    expect(
        _run('git', ['clone', '-q', _fileUri(remote), '.'], primary).exitCode,
        0,
        reason: 'setup: cloning the empty bare remote must succeed');
    _run('git', ['config', 'user.email', 'test@example.invalid'], primary);
    _run('git', ['config', 'user.name', 'Test'], primary);

    // Verify isolation actually took before trusting any assertion below.
    final top = _run('git', ['rev-parse', '--show-toplevel'], primary);
    final resolved = (top.stdout as String).trim();
    if (!resolved.toLowerCase().contains('safe_merge_e2e_')) {
      throw StateError(
          'ENV LEAK: throwaway primary resolved to "$resolved", not the temp '
          'dir. GIT_* scrubbing failed -- aborting rather than running '
          'assertions against the real repository.');
    }

    copyScripts(primary);
    File('$primary/seed.txt').writeAsStringSync('seed\n');
    _run('git', ['add', '-A'], primary);
    _run('git', ['commit', '-qm', 'seed'], primary);
    expect(_run('git', ['push', '-q', '-u', 'origin', 'main'], primary)
        .exitCode, 0,
        reason: 'setup: seeding the bare remote must succeed');
  }

  // Built a second time, in a new folder, when a child's exit status was lost
  // while it was built: a repeated `git clone` finds its folder filled (OI-528).
  setUpAll(() => rebuildOnLostStatus(build, what: 'safe_merge setUpAll'));

  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {/* best effort on Windows file locks */}
  });

  /// Creates a feature branch in [repo] off its current `main`, with one
  /// commit, then returns to `main`. Returns the branch name.
  String makeFeatureBranch(String repo, String name) {
    _run('git', ['checkout', '-q', '-B', name, 'main'], repo);
    File('$repo/$name.txt').writeAsStringSync('$name\n');
    _run('git', ['add', '-A'], repo);
    _run('git', ['commit', '-qm', 'work on $name'], repo);
    _run('git', ['checkout', '-q', 'main'], repo);
    return name;
  }

  test('refuses to merge when local main is BEHIND origin/main', () {
    // Simulate someone else pushing directly to the shared remote: a THIRD
    // clone, independent of `primary`, commits and pushes -- advancing the
    // bare repo without primary's local main or its cached
    // refs/remotes/origin/main moving at all.
    final otherDir = '${tmp.path}/other_pusher';
    Directory(otherDir).createSync(recursive: true);
    expect(_run('git', ['clone', '-q', _fileUri(remote), '.'], otherDir)
        .exitCode, 0);
    _run('git', ['config', 'user.email', 'other@example.invalid'], otherDir);
    _run('git', ['config', 'user.name', 'Other'], otherDir);
    File('$otherDir/other.txt').writeAsStringSync('other push\n');
    _run('git', ['add', '-A'], otherDir);
    _run('git', ['commit', '-qm', 'a push primary has not seen'], otherDir);
    expect(_run('git', ['push', '-q', 'origin', 'main'], otherDir).exitCode,
        0,
        reason: 'setup: the "other pusher" must land on the shared remote');

    final branch = makeFeatureBranch(primary, 'stale-base-feature');
    final beforeHead = (_run('git', ['rev-parse', 'HEAD'], primary).stdout
            as String)
        .trim();

    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);

    expect(r.exitCode, 1,
        reason: 'local main is behind origin/main -- this must refuse, not '
            'merge onto a stale base.\n${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', contains('behind origin/main'));

    final afterHead = (_run('git', ['rev-parse', 'HEAD'], primary).stdout
            as String)
        .trim();
    expect(afterHead, beforeHead,
        reason: 'a refused merge must not move HEAD at all');
  });

  test('merges cleanly once local main is caught up with origin/main', () {
    // Catch primary up for real (the previous test's failure left it
    // deliberately behind).
    expect(_run('git', ['fetch', '-q', 'origin', 'main'], primary).exitCode,
        0);
    expect(
        _run('git', ['merge', '-q', '--ff-only', 'origin/main'], primary)
            .exitCode,
        0,
        reason: 'setup: primary must genuinely catch up before this test');

    final branch = makeFeatureBranch(primary, 'caught-up-feature');
    final beforeHead = (_run('git', ['rev-parse', 'HEAD'], primary).stdout
            as String)
        .trim();

    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);

    expect(r.exitCode, 0,
        reason: 'local main matches origin/main -- this must succeed.\n'
            '${r.stdout}${r.stderr}');
    final afterHead = (_run('git', ['rev-parse', 'HEAD'], primary).stdout
            as String)
        .trim();
    expect(afterHead, isNot(beforeHead),
        reason: 'a successful merge must advance HEAD');

    final log = _run('git', ['log', '-1', '--format=%P'], primary).stdout
        as String;
    expect(log.trim().split(RegExp(r'\s+')).length, 2,
        reason: 'must be a real merge commit (two parents), i.e. --no-ff');
  });

  test(
      'passes a multi-word -m message through as ONE argument, not '
      'word-split (round-2 review blocking #2)', () {
    // Re-sync defensively rather than assume prior test ordering left
    // primary caught up.
    expect(
        _run('git', ['fetch', '-q', 'origin', 'main'], primary).exitCode, 0);
    _run('git', ['merge', '-q', '--ff-only', 'origin/main'], primary);

    final branch = makeFeatureBranch(primary, 'extra-args-feature');
    // ASCII-only deliberately: Dart's Process API on Windows does not
    // reliably preserve a non-ASCII argument (e.g. an em-dash, this repo's
    // actual merge-message convention) through to the child process's
    // command line -- confirmed separately by invoking safe_merge.sh
    // directly from a real shell, where the SAME em-dash round-trips as
    // correct UTF-8 bytes. That is a Dart/Windows test-harness limitation
    // unconnected to safe_merge.sh itself (which is only ever invoked from
    // a real shell in actual use, never via Dart's Process API), so it is
    // avoided here rather than "fixed" -- this test's job is to pin the
    // word-splitting bug (round-2 blocking #2), not Windows Unicode
    // argv handling.
    final subject = "Merge branch 'extra-args-feature' "
        '- regression test for the round-2 word-splitting bug';

    final r =
        _run('sh', ['scripts/safe_merge.sh', branch, '-m', subject], primary);

    expect(r.exitCode, 0,
        reason: 'a multi-word -m message must be accepted, not shredded '
            'into unresolvable extra merge-target arguments. The FIRST '
            'shipped version of this passthrough failed here with '
            '"branch - not something we can merge".\n${r.stdout}${r.stderr}');

    final actualSubject =
        (_run('git', ['log', '-1', '--format=%s'], primary).stdout as String)
            .trim();
    expect(actualSubject, subject,
        reason: 'the commit subject must be the EXACT string passed to -m, '
            'proving it survived as one argument rather than being '
            'word-split and partially consumed by git as separate '
            'extra merge-target arguments.');
  });

  test('refuses when the current branch is not main', () {
    final branch = makeFeatureBranch(primary, 'off-main-feature');
    _run('git', ['checkout', '-q', branch], primary);
    addTearDown(() => _run('git', ['checkout', '-q', 'main'], primary));

    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
    expect(r.exitCode, 1);
    expect('${r.stdout}${r.stderr}', contains('not \'main\''));
  });

  test('refuses when run from a LINKED worktree, not primary', () {
    final worktreeDir = '${tmp.path}/linked_wt';
    final wtBranch = 'linked-wt-probe';
    _run('git', ['branch', wtBranch, 'main'], primary);
    final add = _run(
        'git', ['worktree', 'add', '-q', worktreeDir, wtBranch], primary);
    expect(add.exitCode, 0, reason: 'setup: worktree add must succeed');
    copyScripts(worktreeDir);
    addTearDown(() {
      _run('git', ['worktree', 'remove', '--force', worktreeDir], primary);
    });

    final r = _run('sh', ['scripts/safe_merge.sh', 'main'], worktreeDir);
    expect(r.exitCode, 1);
    expect('${r.stdout}${r.stderr}', contains('LINKED worktree'));
  });

  // ─────────────────────────────────────────────────────────────────────────
  // PRE-MERGE bpass-verdict PRECHECK (2026-08-30).
  //
  // check_plan_review_record_exists.dart reads the record's bpass_review file
  // AT THE MERGE COMMIT, so a `verdict: pending` there is unfixable by any
  // later commit — the repair is a full merge unwind, which is what it cost on
  // 2026-08-30. This precheck asks the same question one step earlier.
  //
  // It is ADVISORY: it must WARN and still merge. A blocking version would
  // wedge the only path that lands work on main, which is exactly the hazard
  // git_safety_hook.dart's own round-2 review closed for the push-side twin.
  /// Commits a plan-review record for [branch] claiming `bpass: accepted`,
  /// pointing at a review file carrying [verdict] — **onto [branch] itself**,
  /// then returns to `main` leaving main's working tree WITHOUT either file.
  ///
  /// ⚠ The branch-side placement is the whole point, and the first version of
  /// this helper got it wrong (B-pass finding 1). It committed both files onto
  /// `main`, which made all three tests pass against a precheck that was a
  /// no-op in production: the real workflow authors the record on the feature
  /// branch (verified against real history — `docs/plan-reviews/
  /// profile-phase-fixes.md` is absent from `a7a254b8^1`, reachable only via
  /// the branch parent), so a working-tree read on main finds nothing.
  /// A fixture that manufactures a state the workflow never produces asserts
  /// nothing about the workflow. This one reproduces the real shape, which is
  /// what makes the precheck's `git show "$BRANCH:..."` read load-bearing:
  /// revert that read to a working-tree read and these tests go red.
  void writeReviewPairOnBranch(String repo, String branch, String verdict) {
    _run('git', ['checkout', '-q', branch], repo);
    Directory('$repo/docs/plan-reviews').createSync(recursive: true);
    Directory('$repo/docs/reviews').createSync(recursive: true);
    final slug = branch.replaceFirst(RegExp(r'^origin/'), '').replaceAll('/', '-');
    File('$repo/docs/reviews/$slug-review.md')
        .writeAsStringSync('---\nverdict: $verdict\n---\n# review\n');
    File('$repo/docs/plan-reviews/$slug.md').writeAsStringSync(
        '---\nbranch: $branch\nblast_radius: platform\nreview_rounds: 2\n'
        'ground_truth_verified: true\nexisting_code_checked: true\nverdict: converged\nbpass: accepted\n'
        'bpass_review: docs/reviews/$slug-review.md\n---\n# record\n');
    _run('git', ['add', '-A'], repo);
    _run('git', ['commit', '-qm', 'review artifacts for $branch'], repo);
    _run('git', ['checkout', '-q', 'main'], repo);

    // The load-bearing precondition: main must NOT have these files, or the
    // test cannot distinguish a branch-tree read from a working-tree read.
    expect(File('$repo/docs/plan-reviews/$slug.md').existsSync(), isFalse,
        reason: 'setup: the record must live ONLY on the branch — if it is on '
            'main too, a working-tree read would pass and prove nothing');
  }

  test('WARNS before merging when the bpass_review verdict is still pending',
      () {
    final branch = makeFeatureBranch(primary, 'pending-verdict-feature');
    writeReviewPairOnBranch(primary, branch, 'pending');

    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);

    expect(r.exitCode, 0,
        reason: 'ADVISORY — it must warn, never block the merge.\n'
            '${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', contains('verdict: accepted'),
        reason: 'the warning must name what is missing');
    expect('${r.stdout}${r.stderr}', contains('unwinding this merge'),
        reason: 'and must say WHY it matters now rather than later — that is '
            'the whole point of moving the check earlier');
  });

  test('stays SILENT when the bpass_review verdict is accepted', () {
    // The mirror. A precheck that warns on the healthy path is noise, and
    // noise is how a real warning gets skimmed past.
    final branch = makeFeatureBranch(primary, 'accepted-verdict-feature');
    writeReviewPairOnBranch(primary, branch, 'accepted');

    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);

    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', isNot(contains('unwinding this merge')),
        reason: 'an accepted verdict must produce no warning at all');
  });

  // Round-1 review finding 1: the precheck originally warned on ONE of the
  // three shapes the CI gate rejects, and stayed silent on the two likelier
  // operator errors. These two tests pin the missing shapes. Both were
  // confirmed to merge with zero output before the fix.
  test('WARNS when bpass: accepted names NO bpass_review file', () {
    final branch = makeFeatureBranch(primary, 'no-bpass-field-feature');
    _run('git', ['checkout', '-q', branch], primary);
    Directory('$primary/docs/plan-reviews').createSync(recursive: true);
    File('$primary/docs/plan-reviews/$branch.md').writeAsStringSync(
        '---\nbranch: $branch\nblast_radius: platform\nreview_rounds: 2\n'
        'ground_truth_verified: true\nexisting_code_checked: true\nverdict: converged\nbpass: accepted\n'
        '---\n# record with no bpass_review: line\n');
    _run('git', ['add', '-A'], primary);
    _run('git', ['commit', '-qm', 'record without bpass_review'], primary);
    _run('git', ['checkout', '-q', 'main'], primary);

    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
    expect(r.exitCode, 0, reason: 'advisory: ${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', contains('names no'),
        reason: 'the CI gate rejects this shape outright — the precheck that '
            'previews it must not be silent here');
  });

  test('WARNS when bpass_review names a file absent from the branch', () {
    final branch = makeFeatureBranch(primary, 'dangling-bpass-feature');
    _run('git', ['checkout', '-q', branch], primary);
    Directory('$primary/docs/plan-reviews').createSync(recursive: true);
    File('$primary/docs/plan-reviews/$branch.md').writeAsStringSync(
        '---\nbranch: $branch\nblast_radius: platform\nreview_rounds: 2\n'
        'ground_truth_verified: true\nexisting_code_checked: true\nverdict: converged\nbpass: accepted\n'
        'bpass_review: docs/reviews/never-committed-review.md\n---\n# record\n');
    _run('git', ['add', '-A'], primary);
    _run('git', ['commit', '-qm', 'record with dangling bpass_review'], primary);
    _run('git', ['checkout', '-q', 'main'], primary);

    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
    expect(r.exitCode, 0, reason: 'advisory: ${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', contains('does not exist on'),
        reason: 'a typo or an uncommitted review file is the likeliest '
            'operator error of the three, and was the most silent');
  });

  // Round-1 review finding 3: the verdict grep is correctly line-anchored, but
  // the only non-accepted fixture was the literal `pending`, which contains no
  // `accepted` substring — so removing BOTH anchors left all 8 tests green.
  // This pins the anchoring itself, mirroring the CI gate's own
  // `^verdict:\s*accepted\s*$` and its "fabricated acceptance" rationale.
  test('WARNS on a HEDGED verdict that merely contains "accepted"', () {
    final branch = makeFeatureBranch(primary, 'hedged-verdict-feature');
    writeReviewPairOnBranch(primary, branch, 'accepted_pending_signoff');

    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
    expect(r.exitCode, 0, reason: 'advisory: ${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', contains('line-anchored'),
        reason: 'an unanchored match would read `accepted_pending_signoff` as '
            'clean acceptance — exactly the fabricated-acceptance shape the '
            'CI gate anchors against.');
  });

  // Round-2 review P2. `refs/heads/` was added for round-1 finding 4 (a TAG
  // sharing a branch's name silently wins git's ref precedence), and nothing
  // tested it: removing the prefix from both `git show` calls left all 11
  // tests green. This fixture builds the collision.
  test('reads the BRANCH, not a same-named TAG (refs/heads/ disambiguation)',
      () {
    final branch = makeFeatureBranch(primary, 'tag-collision-feature');
    // The BRANCH carries a pending verdict — the precheck must warn about it.
    writeReviewPairOnBranch(primary, branch, 'pending');
    // A TAG of the same name points at a commit whose record says `accepted`.
    // Bare `git show "$BRANCH:..."` resolves the TAG, so a precheck without
    // `refs/heads/` reads the clean record and stays silent about a branch
    // that is in fact about to fail CI.
    _run('git', ['checkout', '-q', '-B', 'tag-src', 'main'], primary);
    Directory('$primary/docs/plan-reviews').createSync(recursive: true);
    Directory('$primary/docs/reviews').createSync(recursive: true);
    File('$primary/docs/reviews/$branch-review.md')
        .writeAsStringSync('---\nverdict: accepted\n---\n# clean\n');
    File('$primary/docs/plan-reviews/$branch.md').writeAsStringSync(
        '---\nbranch: $branch\nbpass: accepted\n'
        'bpass_review: docs/reviews/$branch-review.md\n---\n# record\n');
    _run('git', ['add', '-A'], primary);
    _run('git', ['commit', '-qm', 'decoy accepted record'], primary);
    final tagged = _run('git', ['tag', branch, 'HEAD'], primary);
    expect(tagged.exitCode, 0, reason: 'setup: creating the colliding tag');
    _run('git', ['checkout', '-q', 'main'], primary);
    addTearDown(() => _run('git', ['tag', '-d', branch], primary));

    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);

    expect(r.exitCode, 0, reason: 'advisory: ${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', contains('line-anchored'),
        reason: 'the precheck must read the BRANCH (verdict: pending) and warn '
            '— resolving the same-named TAG instead finds `accepted` and goes '
            'silent about a branch that will fail CI at the merge commit.');
  });

  test('stays SILENT when the branch has no plan-review record', () {
    // Feature-tier branches legitimately have no record. The precheck must
    // not invent a requirement the merge gate itself does not impose.
    final branch = makeFeatureBranch(primary, 'no-record-feature');

    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);

    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', isNot(contains('unwinding this merge')));
  });

  // ─────────────────────────────────────────────────────────────────────────
  // ABSENT-RECORD PRECHECK (OI-181, 2026-09-19).
  //
  // The bpass precheck above starts with `if [ -n "$_REC_CONTENT" ]`, so a
  // branch with NO record at all was the one shape it could never see — and
  // that is the shape that has cost a merge unwind three times (2026-08-30,
  // `dcb94a93` 2026-09-10, `0768a0ce` 2026-09-19). The keystone gate
  // (check_plan_review_record_exists.dart: the merge loop's `tier < account` skip and the
  // 'has no plan-review record' rejection in `_validateRecord`) requires a
  // record iff the branch's blast-radius is >= account; this precheck asks the
  // same question one step earlier, from the three-dot
  // `refs/heads/main...refs/heads/<branch>` range. ADVISORY like its sibling:
  // it warns and still merges.
  //
  // The tests above run WITHOUT the classifier in the fixture (copyScripts
  // copies only safe_merge.sh + _git_lock.sh), so the block is silent for all
  // of them by its own `[ -r ... ]` guards. These three install it.

  /// The absent-record precheck classifies `refs/heads/main...BRANCH`; the
  /// fixture needs the real classifier to do so (copyScripts copies only
  /// safe_merge.sh + _git_lock.sh — see :52-57). Idempotent: a second call is a
  /// no-op. Commits the four files onto the fixture's `main` AND pushes, so
  /// safe_merge.sh's freshness check (`main` == `origin/main`) still passes.
  void installClassifier(String primary) {
    if (File('$primary/scripts/blast_radius_from_diff.dart').existsSync()) return;
    for (final rel in [
      'scripts/blast_radius_from_diff.dart',
      'scripts/blast_radius_content_rules_lib.dart',
      'scripts/_dart_bin.sh',
      'docs/blast_radius.yaml',
    ]) {
      final dst = File('$primary/$rel')..parent.createSync(recursive: true);
      dst.writeAsBytesSync(File('$srcRoot/$rel').readAsBytesSync());
    }
    _run('git', ['add', '-A'], primary);
    _run('git', ['commit', '-q', '-m', 'fixture: classifier'], primary);
    expect(_run('git', ['push', '-q', 'origin', 'main'], primary).exitCode, 0,
        reason: 'setup: main must stay equal to origin/main after installing '
            'the classifier, or safe_merge.sh refuses on freshness');
  }

  /// A branch off main that adds ONE file at [path] and no plan-review record.
  /// Same shape as makeFeatureBranch (:103-110): `-B <name> main` (explicit
  /// start point, never the current HEAD), parameterising only the path.
  String makeBranchAdding(String primary, String name, String path) {
    _run('git', ['checkout', '-q', '-B', name, 'main'], primary);
    File('$primary/$path')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('-- probe\n');
    _run('git', ['add', '-A'], primary);
    _run('git', ['commit', '-qm', 'branch: $name'], primary);
    _run('git', ['checkout', '-q', 'main'], primary);
    return name;
  }

  // docs/plans/strict-tier-ci-first.md: BLOCKING, unlike the prechecks around it.
  test('STRICT: a catastrophic branch without accepted reviews is REFUSED and main does not move; with them it merges', () {
    const path = 'supabase/functions/verify-payment/index.ts';
    String sha(String rev) => (_run('git', ['rev-parse', rev], primary).stdout as String).trim();
    final branch = makeBranchAdding(primary, 'strict-local', path);
    final before = sha('main');
    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
    expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', allOf(contains('no review record'), contains('REFUSED')));
    expect(sha('main'), before);

    final review = '---\nverdict: accepted\nreviewed_commit: ${sha(branch)}\n---\n';
    _run('git', ['checkout', '-q', branch], primary);
    for (final (f, text) in [
      ('docs/plan-reviews/strict-local.md',
          '---\nbranch: strict-local\nbpass: accepted\nbpass_review: docs/reviews/sl.md\nhermes: accepted\nhermes_report: docs/audit/sl.md\n---\n'),
      ('docs/reviews/sl.md', review),
      ('docs/audit/sl.md', review),
    ]) {
      File('$primary/$f')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    }
    _run('git', ['add', '-A'], primary);
    _run('git', ['commit', '-qm', 'reviews'], primary);
    _run('git', ['checkout', '-q', 'main'], primary);
    final ok = _run('sh', ['scripts/safe_merge.sh', branch], primary);
    expect(ok.exitCode, 0, reason: '${ok.stdout}${ok.stderr}');
    _run('git', ['reset', '-q', '--hard', before], primary);
  });

  test('STRICT: when the check itself is missing the merge is REFUSED', () {
    final branch = makeFeatureBranch(primary, 'no-judge');
    final f = File('$primary/scripts/review_binding.dart');
    final text = f.readAsStringSync();
    f.deleteSync();
    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
    f.writeAsStringSync(text);
    expect(r.exitCode, 1, reason: '${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', contains('REFUSED'));
  });

  test('RED PATH: warns when a >= account branch has NO plan-review record',
      () {
    installClassifier(primary);
    // supabase/migrations/** classifies `platform` (the `supabase/migrations/**` rule in docs/blast_radius.yaml).
    final branch = makeBranchAdding(
        primary, 'no-record-platform', 'supabase/migrations/900_probe.sql');
    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
    expect(r.exitCode, 0, reason: 'advisory: ${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', contains('NO plan-review record'),
        reason: 'the keystone gate will fail this merge in CI; the precheck '
            'that previews it must say so BEFORE the merge exists');
    expect('${r.stdout}${r.stderr}', contains('blast-radius=platform'),
        reason: 'the warning names the tier the real classifier computed, so '
            'a reader can check it against docs/blast_radius.yaml');
    expect('${r.stdout}${r.stderr}', contains('unwinding this merge'),
        reason: 'and must say WHY it matters now rather than later');
  });

  test(
      'stays silent for a feature-tier branch with no record even with the '
      'classifier present', () {
    installClassifier(primary);
    final branch = makeBranchAdding(
        primary, 'no-record-feature-classified', 'feature-only.txt');
    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', isNot(contains('NO plan-review record')),
        reason: 'the gate itself requires no record below account tier; a '
            'precheck that warns here is noise, and noise is how a real '
            'warning gets skimmed past');
  });

  test(
      'three-dot: a platform-tier change that landed on MAIN after the branch '
      'was cut does not warn', () {
    installClassifier(primary);
    final branch =
        makeBranchAdding(primary, 'cut-before-main-moved', 'feature.txt');
    File('$primary/supabase/migrations/901_main_only.sql')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('-- landed on main after the cut\n');
    _run('git', ['add', '-A'], primary);
    _run('git', ['commit', '-q', '-m', 'main: migration'], primary);
    expect(_run('git', ['push', '-q', 'origin', 'main'], primary).exitCode, 0,
        reason: 'setup: main must stay equal to origin/main');
    final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect('${r.stdout}${r.stderr}', isNot(contains('NO plan-review record')),
        reason: 'two-dot (`main..branch` compares the two TREES) would report '
            "main's own migration as the branch's change and warn about a "
            'branch that changed one feature-tier file');
  });

  // ── OI-275 batch B2: the advisory mirrors the gate's bare-version-bump exemption ──
  // Before B2 this precheck told the author of a version-bump branch that it needed a
  // plan-review record the keystone gate (then) also demanded; the gate now exempts a
  // merge whose net change is a bare bump (check_plan_review_record_exists.dart,
  // rangeIsVersionBump), and the advisory has to agree or it cries wolf on every release.
  // The CLI it calls is scripts/version_bump_range.dart; every failure to run it falls
  // through to the warning (fail closed).
  group('absent-record precheck vs the version-bump exemption (OI-275 B2)', () {
    /// A pubspec `dart run` accepts (it needs an SDK lower bound; the classifier is invoked
    /// with `dart run` in this checkout) carrying exactly one top-level `version:` line.
    String pubspecWith(String v) => 'name: probe\nenvironment:\n  sdk: ^3.0.0\nversion: $v\n';

    /// Base version files at +36 on main (pubspec.yaml is platform tier, app_constants
    /// account), committed AND pushed so main stays equal to origin/main. Idempotent.
    void installVersionFiles(String primary) {
      if (File('$primary/pubspec.yaml').existsSync()) return;
      File('$primary/pubspec.yaml').writeAsStringSync(pubspecWith('1.0.0+36'));
      File('$primary/.gitignore').writeAsStringSync('.dart_tool/\npubspec.lock\n');
      Directory('$primary/lib/core/constants').createSync(recursive: true);
      File('$primary/lib/core/constants/app_constants.dart').writeAsStringSync(
          "class AppConstants {\n  static const String appVersion = '1.0.0+36';\n}\n");
      _run('git', ['add', '-A'], primary);
      _run('git', ['commit', '-q', '-m', 'fixture: version files'], primary);
      expect(_run('git', ['push', '-q', 'origin', 'main'], primary).exitCode, 0,
          reason: 'setup: main must stay equal to origin/main');
    }

    /// The bump CLI and the two libs it imports. Idempotent; committed and pushed.
    void installBumpCli(String primary) {
      if (File('$primary/scripts/version_bump_range.dart').existsSync()) return;
      for (final rel in const [
        'scripts/version_bump_range.dart',
        'scripts/version_bump_git_lib.dart',
        'scripts/plan_review_record_lib.dart',
      ]) {
        File('$primary/$rel')
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(File('$srcRoot/$rel').readAsBytesSync());
      }
      _run('git', ['add', '-A'], primary);
      _run('git', ['commit', '-q', '-m', 'fixture: bump cli'], primary);
      expect(_run('git', ['push', '-q', 'origin', 'main'], primary).exitCode, 0,
          reason: 'setup: main must stay equal to origin/main');
    }

    /// A branch off main whose ONLY change is the version in both files (plus [extra]
    /// when given). Reads the CURRENT version from main so successive tests chain.
    String makeBumpBranch(String primary, String name, {String? extra}) {
      final cur = RegExp(r'version: 1\.0\.0\+(\d+)')
          .firstMatch(File('$primary/pubspec.yaml').readAsStringSync())!
          .group(1)!;
      final next = '1.0.0+${int.parse(cur) + 1}';
      _run('git', ['checkout', '-q', '-B', name, 'main'], primary);
      File('$primary/pubspec.yaml').writeAsStringSync(pubspecWith(next));
      File('$primary/lib/core/constants/app_constants.dart').writeAsStringSync(
          "class AppConstants {\n  static const String appVersion = '$next';\n}\n");
      if (extra != null) {
        File('$primary/$extra')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('-- extra\n');
      }
      // Explicit paths, never -A: `dart run` in this checkout leaves an ignored .dart_tool.
      _run('git', ['add', 'pubspec.yaml', 'lib/core/constants/app_constants.dart', ?extra], primary);
      _run('git', ['commit', '-qm', 'chore: bump versionCode $next'], primary);
      _run('git', ['checkout', '-q', 'main'], primary);
      return name;
    }

    test('FAIL CLOSED: a bump branch still gets the warning when the bump CLI is not installed', () {
      // Runs BEFORE installBumpCli on purpose: the shared fixture primary never has the
      // CLI at this point, which is exactly "a checkout that predates B2".
      installClassifier(primary);
      installVersionFiles(primary);
      expect(File('$primary/scripts/version_bump_range.dart').existsSync(), isFalse,
          reason: 'setup: this test needs the CLI ABSENT');
      final branch = makeBumpBranch(primary, 'bump-no-cli');
      final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
      expect(r.exitCode, 0, reason: 'advisory: ${r.stdout}${r.stderr}');
      expect('${r.stdout}${r.stderr}', contains('NO plan-review record'),
          reason: 'an advisory that cannot run its exemption check must warn, never go quiet');
      expect('${r.stdout}${r.stderr}', isNot(contains('is a bare version bump')));
    });

    test('a bare version-bump branch gets a NOTE, not the NO-record warning', () {
      installClassifier(primary);
      installVersionFiles(primary);
      installBumpCli(primary);
      final branch = makeBumpBranch(primary, 'bump-bare');
      final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect('${r.stdout}${r.stderr}', contains('is a bare version bump'),
          reason: 'the keystone gate exempts it by content; telling the author otherwise is the '
              'cry-wolf that trains people to skim past the real warning');
      expect('${r.stdout}${r.stderr}', isNot(contains('NO plan-review record')));
    });

    // OI-483: both dart calls of the precheck run through the race retry. The shim fails the FIRST call of the scripts
    // named in FAIL_ONLY with the real shape, then is the real dart. A lost race is silent here (both sites discard
    // stderr), so the outcome text is the observable, and the switched-off twin is what the same race does today.
    ProcessResult precheckWithRace(String branch, String failOnly, {bool off = false}) {
      final shim = File('${tmp.path}/race_shim.sh')
        ..writeAsStringSync('#!/bin/sh\n'
            'for a in "\$@"; do case "\$a" in *.dart) s=\$(basename "\$a");; esac; done\n'
            'case " \$FAIL_ONLY " in *" \$s "*)\n'
            '  if [ ! -e "\$MARK_DIR/\$s" ]; then : > "\$MARK_DIR/\$s"; echo "File not formatted as yaml: ." >&2; exit 254; fi ;;\n'
            'esac\n'
            'exec "\$REAL_DART" "\$@"\n');
      expect(_run('chmod', ['+x', shim.path], tmp.path).exitCode, 0);
      final marks = Directory.systemTemp.createTempSync('race_marks_');
      addTearDown(() => marks.deleteSync(recursive: true));
      final r = runSpawn('sh', ['scripts/safe_merge.sh', branch],
          why: 'safe_merge.sh with a lost race on $failOnly, off=$off',
          workingDirectory: primary,
          extraEnv: {
            'DART_BIN_OVERRIDE': shim.path,
            'FAIL_ONLY': failOnly,
            'MARK_DIR': marks.path,
            'REAL_DART': dartBin(),
            if (off) 'AVYA_DART_RUN_RETRY': '0',
          },
          allowControl: const {'DART_BIN_OVERRIDE', 'AVYA_DART_RUN_RETRY'});
      for (final s in failOnly.split(' ')) {
        expect(File('${marks.path}/$s').existsSync(), isTrue, reason: 'the shim never saw $s, so nothing was proved: ${r.stdout}${r.stderr}');
      }
      return r;
    }

    test('OI-483: a lost race at both dart calls changes nothing: the tier is classified and the bump is still honoured', () {
      installClassifier(primary);
      installVersionFiles(primary);
      installBumpCli(primary);
      final branch = makeBumpBranch(primary, 'bump-race');
      final r = precheckWithRace(branch, 'blast_radius_from_diff.dart version_bump_range.dart');
      final text = '${r.stdout}${r.stderr}';
      expect(r.exitCode, 0, reason: text);
      expect(text, isNot(contains('could not classify')));
      expect(text, contains('is a bare version bump'));
      expect(text, isNot(contains('NO plan-review record')));
    });

    test('OI-483: the twins with the switch off show what each lost race costs today', () {
      installClassifier(primary);
      installVersionFiles(primary);
      installBumpCli(primary);
      final classify = makeBumpBranch(primary, 'bump-race-classify');
      final a = precheckWithRace(classify, 'blast_radius_from_diff.dart', off: true);
      expect('${a.stdout}${a.stderr}', contains('could not classify'));
      final bump = makeBumpBranch(primary, 'bump-race-exempt');
      final b = precheckWithRace(bump, 'version_bump_range.dart', off: true);
      expect('${b.stdout}${b.stderr}', contains('NO plan-review record'), reason: 'fail closed: the exemption is lost, a false warning');
      expect('${b.stdout}${b.stderr}', isNot(contains('is a bare version bump')));
    });

    test('a bump plus ONE other file still gets the warning', () {
      installClassifier(primary);
      installVersionFiles(primary);
      installBumpCli(primary);
      final branch = makeBumpBranch(primary, 'bump-plus-file', extra: 'docs/extra-note.md');
      final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect('${r.stdout}${r.stderr}', contains('NO plan-review record'),
          reason: 'the exemption is all-or-nothing: a third path means the record is required');
      expect('${r.stdout}${r.stderr}', isNot(contains('is a bare version bump')));
    });

    test('MIRROR: a bump branch cut BEFORE main moved on still gets the NOTE (merge-base, not main)', () {
      // The advisory asks about merge-base..tip - what the merge would BRING. Asked about
      // main..tip it would also count everything main gained since the cut (in reverse), call
      // that "not a bump" and cry wolf on exactly the release flow, where main usually has moved.
      installClassifier(primary);
      installVersionFiles(primary);
      installBumpCli(primary);
      final branch = makeBumpBranch(primary, 'bump-main-moved');
      File('$primary/docs/landed-after-the-cut.md')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('main moved on after the branch was cut\n');
      _run('git', ['add', 'docs/landed-after-the-cut.md'], primary);
      _run('git', ['commit', '-qm', 'docs: lands on main after the bump branch was cut'], primary);
      expect(_run('git', ['push', '-q', 'origin', 'main'], primary).exitCode, 0,
          reason: 'setup: main must stay equal to origin/main');
      final r = _run('sh', ['scripts/safe_merge.sh', branch], primary);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect('${r.stdout}${r.stderr}', contains('is a bare version bump'),
          reason: 'main moving on must not turn a bare bump into a warned-about branch');
      expect('${r.stdout}${r.stderr}', isNot(contains('NO plan-review record')));
    });

    test('B-pass F1: a gitlink under a governed path, hidden by a .gitmodules `ignore = all` already on main, still gets the warning', () {
      // Plain `git diff --name-only` omits a gitlink whose submodule says `ignore = all`, so the
      // classifier saw an EMPTY path list for this branch and the advisory stayed silent about a branch
      // the keystone gate (whose path reader passes --ignore-submodules=none) fails in CI. `.gitmodules`
      // is read from the WORKING TREE of the checkout the script runs in (main), so it has to be on main
      // first - which is how a pusher would do it: a feature-tier file lands, then the gitlink follows.
      // LAST in the file on purpose: the merge that follows the advisory leaves both on the shared
      // fixture's main.
      installClassifier(primary);
      const gitlinkPath = 'supabase/migrations/vendor_x';
      File('$primary/.gitmodules').writeAsStringSync(
          '[submodule "$gitlinkPath"]\n\tpath = $gitlinkPath\n\turl = https://example.invalid/x.git\n\tignore = all\n');
      _run('git', ['add', '.gitmodules'], primary);
      _run('git', ['commit', '-qm', 'fixture: gitmodules'], primary);
      expect(_run('git', ['push', '-q', 'origin', 'main'], primary).exitCode, 0,
          reason: 'setup: main must stay equal to origin/main');
      final tip = (_run('git', ['rev-parse', 'main'], primary).stdout as String).trim();

      _run('git', ['checkout', '-q', '-B', 'hidden-gitlink', 'main'], primary);
      final u = _run('git', ['update-index', '--add', '--cacheinfo', '160000,$tip,$gitlinkPath'], primary);
      expect(u.exitCode, 0, reason: 'setup: ${u.stdout}${u.stderr}');
      _run('git', ['commit', '-qm', 'branch: hidden gitlink'], primary);
      _run('git', ['checkout', '-q', 'main'], primary);

      // Setup guard: the attack is REAL - plain git hides the gitlink, the flag reveals it.
      List<String> listed({required bool seeSubmodules}) => (_run('git', [
            'diff',
            '--no-renames',
            if (seeSubmodules) '--ignore-submodules=none',
            '--name-only',
            'refs/heads/main...refs/heads/hidden-gitlink',
          ], primary)
              .stdout as String)
          .split('\n')
          .where((s) => s.trim().isNotEmpty)
          .toList();
      expect(listed(seeSubmodules: false), isEmpty, reason: 'setup: plain `git diff` must hide the gitlink');
      expect(listed(seeSubmodules: true), [gitlinkPath], reason: 'setup: the flag must reveal it');

      final r = _run('sh', ['scripts/safe_merge.sh', 'hidden-gitlink'], primary);
      expect(r.exitCode, 0, reason: 'advisory: ${r.stdout}${r.stderr}');
      expect('${r.stdout}${r.stderr}', contains('NO plan-review record'),
          reason: 'supabase/migrations/** is platform tier; a hidden gitlink there must not make the '
              'advisory silent while the gate fails the merge');
      expect('${r.stdout}${r.stderr}', contains('blast-radius=platform'));
    });
  });
}
