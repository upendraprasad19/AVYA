// test/scripts/plan_review_record_gate_e2e_test.dart
//
// END-TO-END gate test: builds real merge commits in a throwaway repo and runs
// `check_plan_review_record_exists.dart` against them, asserting exit codes.
//
// WHY this exists in addition to plan_review_record_lib_test.dart:
// the pure-helper tests are what MISSED round-2 review's P0-1. The first draft
// end-anchored the branch regex, which rejected this repo's dominant merge
// convention (`Merge branch 'X' — <description>`, 49 of 174 merges on main) and
// would have reddened main on the very next merge. Every pure test passed,
// because they only ever exercised the ` into Y` suffix. Only executing the
// real gate against a real merge commit surfaced it. See
// feedback_source_grep_false_confidence.md — the same class, one level up:
// unit-testing a helper certifies the helper, not the gate.
//
// ENV SCRUBBING IS LOAD-BEARING. Run inside `pre-commit`, a test that spawns
// its own git repo inherits GIT_DIR / GIT_WORK_TREE, which override BOTH
// `workingDirectory:` and `-C <path>` — the child git would operate on the REAL
// repo and every assertion here would be meaningless (or destructive).
// feedback_mistake_git_hook_env_leak. We pass a filtered environment with
// includeParentEnvironment: false so no GIT_* can leak in.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/spawn.dart';

/// Parent environment minus anything git-related, so a surrounding hook cannot
/// redirect the child git at the real repository.
// Scrubbing is now done by the shared spawn helper (`runSpawn`); the history of
// why each family is stripped:
  // GIT_*  — a surrounding git hook exports GIT_DIR / GIT_WORK_TREE, which
  //          override BOTH `workingDirectory:` and `-C <path>`, so the child
  //          git would operate on the REAL repo (feedback_mistake_git_hook_env_leak).
  //
  // GITHUB_* — added 2026-07-28 after this file went RED in CI while green
  //          locally. The gate's range-base resolution falls back to parsing
  //          `GITHUB_EVENT_PATH`, and in CI that payload is real: its `before`
  //          names a commit on the ACTUAL repo, which does not exist in this
  //          throwaway one. The gate then correctly reported
  //          "supplied but unresolvable" and hard-failed — the right behaviour
  //          on a bogus base, triggered by an input the test never meant to
  //          give it. Each test re-supplies the GITHUB_* keys it actually wants
  //          via `extra:`, so the spawned gate sees only what the scenario
  //          declares. Hermetic by construction rather than by luck.

ProcessResult _run(String exe, List<String> args, String cwd,
    {Map<String, String>? extra}) {
  return runSpawn(exe == 'dart' ? dartBin() : exe, args,
      why: 'plan-review-record gate e2e: $exe ${args.join(' ')}',
      workingDirectory: cwd,
      extraEnv: extra ?? const <String, String>{},
      // GITHUB_REF / GITHUB_REPOSITORY_OWNER / PUSH_BEFORE are set on purpose.
      allowControl: (extra ?? const <String, String>{}).keys.toSet(),
      runInShell: true);
}

void main() {
  late Directory tmp;
  late String repo;

  /// stdout + stderr of the most recent [mergeAndRunGate] run, so a test can
  /// assert WHY the gate answered as it did and not only that it did.
  var lastGateOut = '';

  /// Repo root of the code under test (the test's own working directory).
  final srcRoot = Directory.current.path;

  setUpAll(() {
    tmp = Directory.systemTemp.createTempSync('keystone_gate_e2e_');
    repo = tmp.path;

    // Isolated repo. `-c` flags keep it independent of global git config.
    _run('git', ['init', '-q', '-b', 'main', '.'], repo);
    _run('git', ['config', 'user.email', 'test@example.invalid'], repo);
    _run('git', ['config', 'user.name', 'Test'], repo);
    _run('git', ['remote', 'add', 'origin',
        'git@github.com:upendraprasad19/AVYA.git'], repo);

    // Verify the isolation actually took, rather than assuming it.
    final top = _run('git', ['rev-parse', '--show-toplevel'], repo);
    final resolved = (top.stdout as String).trim();
    if (!resolved.toLowerCase().contains('keystone_gate_e2e_')) {
      throw StateError(
          'ENV LEAK: throwaway git resolved to "$resolved", not the temp repo. '
          'GIT_DIR/GIT_WORK_TREE scrubbing failed — aborting rather than '
          'running assertions against the real repository.');
    }

    // The gate + its relative imports (the closure is pinned by
    // test/contracts/plan_review_gate_harness_copies_imports_test.dart, so none can be missed).
    Directory('$repo/scripts').createSync(recursive: true);
    for (final f in const [
      'check_plan_review_record_exists.dart',
      'plan_review_record_lib.dart',
      'blast_radius_content_rules_lib.dart',
      'version_bump_git_lib.dart',
      'blast_radius_tier_lib.dart',
      'review_binding_lib.dart',
      'merge_scope_lib.dart',
    ]) {
      File('$srcRoot/scripts/$f').copySync('$repo/scripts/$f');
    }

    // Real tier registry, so blast-radius resolution matches production.
    Directory('$repo/docs/plan-reviews').createSync(recursive: true);
    File('$srcRoot/docs/blast_radius.yaml')
        .copySync('$repo/docs/blast_radius.yaml');

    // Baseline commit on main.
    File('$repo/seed.txt').writeAsStringSync('seed\n');
    _run('git', ['add', '-A'], repo);
    _run('git', ['commit', '-qm', 'seed'], repo);
  });

  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {/* best effort on Windows file locks */}
  });

  /// Builds `branchName` off main touching ONE path, merges it back with
  /// `subject`, and returns the gate's exit code.
  ///
  /// [touchPath] defaults to pubspec.yaml, a PLATFORM-tier path
  /// (docs/blast_radius.yaml). [withBpass] false writes a record that is otherwise
  /// valid but carries no `bpass:` — which only a platform-or-above change needs.
  int mergeAndRunGate(String branchName, String subject,
      {bool withRecord = true,
      String? recordBranchField,
      String touchPath = 'pubspec.yaml',
      bool withBpass = true,
      bool withReuseCheck = true,
      bool withHermes = false,
      List<String> extraTouch = const [],
      void Function()? afterReview,
      List<String> gateArgs = const []}) {
    _run('git', ['checkout', '-q', '-B', branchName, 'main'], repo);
    if (touchPath == 'pubspec.yaml') {
      File('$repo/pubspec.yaml')
          .writeAsStringSync('name: probe\n# $branchName\n');
    } else {
      File('$repo/$touchPath')
        ..createSync(recursive: true)
        ..writeAsStringSync('// probe $branchName\n');
    }
    // A MIXED diff: further paths on the same branch (the gate must take the MAX tier across all of them).
    for (final extra in extraTouch) {
      File('$repo/$extra')
        ..createSync(recursive: true)
        ..writeAsStringSync('// probe $branchName\n');
    }
    _run('git', ['add', '-A'], repo);
    _run('git', ['commit', '-qm', 'change on $branchName'], repo);

    // A strict change carries its record and reviews on ITS branch, and both reviews name the commit they approved.
    final reviewed = (_run('git', ['rev-parse', 'HEAD'], repo).stdout as String).trim();
    if (!withHermes) _run('git', ['checkout', '-q', 'main'], repo);

    final slug = branchName.replaceAll('/', '-');
    final recFile = File('$repo/docs/plan-reviews/$slug.md');
    if (withRecord) {
      recFile.writeAsStringSync('''
---
branch: ${recordBranchField ?? branchName}
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
${withReuseCheck ? 'existing_code_checked: true\n' : ''}verdict: converged
${withBpass ? 'bpass: accepted\nbpass_review: docs/reviews/probe.md\n' : ''}${withHermes ? 'hermes: accepted\nhermes_report: docs/audit/probe-hermes.md\n' : ''}---
''');
      Directory('$repo/docs/reviews').createSync(recursive: true);
      File('$repo/docs/reviews/probe.md')
          .writeAsStringSync(withHermes ? '---\nverdict: accepted\nreviewed_commit: $reviewed\n---\n' : 'verdict: accepted\n');
      if (withHermes) {
        Directory('$repo/docs/audit').createSync(recursive: true);
        File('$repo/docs/audit/probe-hermes.md')
            .writeAsStringSync('---\nverdict: accepted\nreviewed_commit: $reviewed\n---\n');
      }
      _run('git', ['add', '-A'], repo);
      _run('git', ['commit', '-qm', 'record'], repo);
    } else if (recFile.existsSync()) {
      recFile.deleteSync();
      _run('git', ['add', '-A'], repo);
      _run('git', ['commit', '-qm', 'drop record'], repo);
    }

    if (afterReview != null) {
      afterReview();
      _run('git', ['add', '-A'], repo);
      _run('git', ['commit', '-qm', 'after the review'], repo);
    }
    _run('git', ['checkout', '-q', 'main'], repo);
    _run('git', ['merge', '--no-ff', '-q', branchName, '-m', subject], repo);

    final r = _run('dart', ['scripts/check_plan_review_record_exists.dart', ...gateArgs], repo,
        extra: {
          'GITHUB_REF': 'refs/heads/main',
          'GITHUB_REPOSITORY_OWNER': 'upendraprasad19',
        });
    lastGateOut = '${r.stdout}\n${r.stderr}';
    return r.exitCode;
  }

  test('REGRESSION P0-1: the repo\'s em-dash merge convention PASSES', () {
    // Verbatim shape of 904e6961, the merge immediately before this batch.
    final code = mergeAndRunGate('emdash-branch',
        "Merge branch 'emdash-branch' — never cancel a main run; cache gradle");
    expect(code, 0,
        reason: 'an end-anchored branch regex rejects every descriptive merge '
            'subject this repo writes, reddening main on the next merge');
  });

  test('a platform change with NO record still FAILS (gate not defanged)', () {
    final code = mergeAndRunGate('no-record-branch',
        "Merge branch 'no-record-branch' — description here",
        withRecord: false);
    expect(code, 1,
        reason: 'relaxing the subject regex must not weaken the requirement');
  });

  test('a record whose reviewer did not confirm "Existing code checked" FAILS, by name', () {
    final code = mergeAndRunGate('no-reuse-check',
        "Merge branch 'no-reuse-check' - probe",
        withReuseCheck: false);
    expect(code, 1, reason: lastGateOut);
    expect(lastGateOut, contains('existing_code_checked must be true'));
  });

  test('REGRESSION P1-2: a crafted "\' of x\'" suffix cannot bypass the gate',
      () {
    // Unconditionally passing this shape let ANY subject ending `' of x'` exit 0
    // before blast-radius was computed.
    final code = mergeAndRunGate('craft-branch',
        "Merge branch 'craft-branch' of x", withRecord: false);
    expect(code, 1,
        reason: 'only a same-branch sync of main may pass as a remote sync');
  });

  test('a genuine `git pull` sync of main PASSES', () {
    final code = mergeAndRunGate('sync-probe',
        "Merge branch 'main' of git@github.com:upendraprasad19/AVYA.git",
        withRecord: false);
    expect(code, 0,
        reason: 'syncing main with its own remote is not a feature landing');
  });

  // OI-321 / blast-radius-clean-orphan-media (2026-10-11): supabase/functions/clean-orphan-media/** is catastrophic.
  // The classifier and the commit-time review gate each have a test of their own for that rule; THIS gate keeps a
  // PRIVATE copy of the registry reader that nothing else can import, and it is the one that demands `hermes: accepted`
  // at the merge. Real registry (copied above), real gate, a probe path inside the directory.
  test('catastrophic path (clean-orphan-media/): a platform-grade record WITHOUT hermes FAILS', () {
    final code = mergeAndRunGate('co-media-no-hermes',
        "Merge branch 'co-media-no-hermes' - probe",
        touchPath: 'supabase/functions/clean-orphan-media/zz_probe.ts');
    expect(code, 1, reason: lastGateOut);
    expect(lastGateOut, contains('catastrophic requires hermes: accepted'),
        reason: 'it must fail for the hermes rule, not for some other defect');
  });

  test('catastrophic path (clean-orphan-media/): the same diff WITH an accepted hermes report PASSES (control)', () {
    final code = mergeAndRunGate('co-media-with-hermes',
        "Merge branch 'co-media-with-hermes' - probe",
        touchPath: 'supabase/functions/clean-orphan-media/zz_probe.ts',
        withHermes: true);
    expect(code, 0, reason: lastGateOut);
  });

  // blast-radius-data-deleting-paths (2026-10-12): rolling-context/** and _shared/purge_user_storage*.ts are catastrophic.
  // Same reason as above: this gate's registry reader is private, and it is the one that demands `hermes: accepted`.
  test('catastrophic path (rolling-context/): a platform-grade record WITHOUT hermes FAILS', () {
    final code = mergeAndRunGate('rolling-no-hermes',
        "Merge branch 'rolling-no-hermes' - probe",
        touchPath: 'supabase/functions/rolling-context/zz_probe.ts');
    expect(code, 1, reason: lastGateOut);
    expect(lastGateOut, contains('catastrophic requires hermes: accepted'),
        reason: 'it must fail for the hermes rule, not for some other defect');
  });

  test('catastrophic path (rolling-context/): the same diff WITH an accepted hermes report PASSES (control)', () {
    final code = mergeAndRunGate('rolling-with-hermes',
        "Merge branch 'rolling-with-hermes' - probe",
        touchPath: 'supabase/functions/rolling-context/zz_probe.ts',
        withHermes: true);
    expect(code, 0, reason: lastGateOut);
  });

  test('catastrophic path (_shared/purge_user_storage.ts): a platform-grade record WITHOUT hermes FAILS', () {
    final code = mergeAndRunGate('purge-no-hermes',
        "Merge branch 'purge-no-hermes' - probe",
        touchPath: 'supabase/functions/_shared/purge_user_storage.ts');
    expect(code, 1, reason: lastGateOut);
    expect(lastGateOut, contains('catastrophic requires hermes: accepted'),
        reason: 'it must fail for the hermes rule, not for some other defect');
  });

  // ── strict-tier-ci-first (2026-12-27): the reviews must cover the exact code that landed ──
  const strictPath = 'supabase/functions/rolling-context/zz_probe.ts';

  test('STRICT: code committed after the accepted reviews FAILS, though the record is complete', () {
    final code = mergeAndRunGate('strict-late', "Merge branch 'strict-late' - probe",
        touchPath: strictPath,
        withHermes: true,
        afterReview: () => File('$repo/$strictPath').writeAsStringSync('// unreviewed\n'));
    expect(code, 1, reason: lastGateOut);
    expect(lastGateOut, contains('do not cover the exact code that landed'));
    expect(lastGateOut, contains(strictPath));
  });

  test('STRICT: a record edited after the reviews PASSES', () {
    final code = mergeAndRunGate('strict-notes', "Merge branch 'strict-notes' - probe",
        touchPath: strictPath,
        withHermes: true,
        afterReview: () => File('$repo/docs/notes.md').writeAsStringSync('notes strict-notes\n'));
    expect(code, 0, reason: lastGateOut);
  });

  test('STRICT: a branch merge whose SUBJECT reads like a sync of main FAILS (decided by content)', () {
    for (final args in const [<String>[], ['--strict-only']]) {
      final code = mergeAndRunGate('strict-spoof${args.length}',
          "Merge branch 'main' of git@github.com:upendraprasad19/AVYA.git",
          touchPath: strictPath, withRecord: false, gateArgs: args);
      expect(code, 1, reason: '$args: $lastGateOut');
      expect(lastGateOut, isNot(contains('remote-sync merge of main; not a landing')));
    }
  });

  test('STRICT: a real sync of main that brings strict code PASSES', () {
    // Local main has a commit of its own; the remote's main (the range base) holds landed strict code.
    _run('git', ['checkout', '-q', '-B', 'remote-main', 'main'], repo);
    File('$repo/$strictPath')
      ..createSync(recursive: true)
      ..writeAsStringSync('// landed on the remote\n');
    _run('git', ['add', '-A'], repo);
    _run('git', ['commit', '-qm', 'landed strict'], repo);
    final base = (_run('git', ['rev-parse', 'HEAD'], repo).stdout as String).trim();
    _run('git', ['checkout', '-q', 'main'], repo);
    File('$repo/local_note.txt').writeAsStringSync('local\n');
    _run('git', ['add', '-A'], repo);
    _run('git', ['commit', '-qm', 'local note'], repo);
    _run('git', ['merge', '--no-ff', '-q', 'remote-main', '-m',
        "Merge branch 'main' of git@github.com:upendraprasad19/AVYA.git"], repo);
    for (final args in const [<String>[], ['--strict-only']]) {
      final r = _run('dart', ['scripts/check_plan_review_record_exists.dart', ...args], repo, extra: {
        'GITHUB_REF': 'refs/heads/main',
        'GITHUB_REPOSITORY_OWNER': 'upendraprasad19',
        'PUSH_BEFORE': base,
      });
      expect(r.exitCode, 0, reason: '$args: ${r.stdout}${r.stderr}');
      expect(r.stdout, contains('remote-sync merge of main; not a landing'));
    }
  });

  test('--strict-only: a platform merge without a record passes, a strict one does not', () {
    expect(
        mergeAndRunGate('only-platform', "Merge branch 'only-platform'", withRecord: false, gateArgs: const ['--strict-only']), 0,
        reason: lastGateOut);
    expect(
        mergeAndRunGate('only-strict', "Merge branch 'only-strict'",
            touchPath: strictPath, withRecord: false, gateArgs: const ['--strict-only']),
        1,
        reason: lastGateOut);
  });

  // The gate must judge a MIXED diff by its MAX tier, not by the first or the last path it happens to read. `git diff`
  // lists paths in byte order, so a root-level feature file `aa_...` sorts BEFORE `supabase/...` and `zz_...` AFTER it:
  // a "first path wins" or a "last path wins" gate would see `feature`, pass the record, and let a catastrophic change
  // through without hermes. Both neighbours are in the one diff so that either mutant fails it.
  test('catastrophic path MIXED with feature files sorting before AND after it: still FAILS for hermes (max tier)', () {
    final code = mergeAndRunGate('mixed-no-hermes',
        "Merge branch 'mixed-no-hermes' - probe",
        touchPath: 'supabase/functions/rolling-context/zz_probe.ts',
        extraTouch: const ['aa_feature_probe.txt', 'zz_feature_probe.txt']);
    expect(code, 1, reason: lastGateOut);
    expect(lastGateOut, contains('catastrophic requires hermes: accepted'),
        reason: 'it must fail for the hermes rule, not for some other defect');
  });

  test('REGRESSION: a record naming a DIFFERENT branch is rejected', () {
    final code = mergeAndRunGate('slug-collision', "Merge branch 'slug-collision'",
        recordBranchField: 'some-other-branch');
    expect(code, 1,
        reason: 'the record must vouch for the branch actually being merged');
  });

  // OI-282 (diagnose f2c8a5). The keystone must treat a change to ONLY a
  // sync-engine file as platform, i.e. demand `bpass: accepted`, which an
  // account-tier change does not need. Arms over one record shape, so the ONLY
  // variable is the tier the real registry (copied into the throwaway repo)
  // assigns the touched file: an engine file without bpass is rejected FOR THAT
  // REASON, the same engine file with bpass passes, and an account-tier file
  // without bpass passes. The rejection arms cover each KIND of rule the batch
  // added, because the keystone has its own copy of the glob engine: an exact
  // path, a nested exact path, the `sync_domains/**` directory glob, and an exact
  // path outside the services layer that must beat the `lib/shared/repositories/**`
  // account rule below it.
  //
  // The control is a file under lib/features/ai_coach/**, which the registry
  // classifies account by a directory rule of its own. It is deliberately NOT an
  // engine import (workout_write_service.dart was the first choice, and it is
  // one: by its own words it could count under the boundary and stays account
  // only on a cost cap, so revising the cap would have turned this arm red for a
  // reason that has nothing to do with the keystone).
  group('OI-282 — a sync-engine-only change is judged platform', () {
    test('an engine-file-only merge whose record lacks bpass: accepted is '
        'REJECTED, because of the tier', () {
      final code = mergeAndRunGate(
          'engine-no-bpass', "Merge branch 'engine-no-bpass' — probe",
          touchPath: 'lib/core/services/sync_queue.dart', withBpass: false);
      expect(code, 1,
          reason: 'sync_queue.dart is platform in docs/blast_radius.yaml, so '
              'the record must carry bpass: accepted. Exit 0 means the keystone '
              'computed account — the OI-282 hole.');
      expect(lastGateOut, contains('blast-radius=platform requires bpass: accepted'),
          reason: 'rejected, but not for the tier: a different failure (a record '
              'shape error, a missing field) would make this test pass without '
              'proving anything about the engine file. Gate said:\n$lastGateOut');
    });

    test('a nested engine file (day_swap/day_swap_rules.dart) is judged '
        'platform too', () {
      final code = mergeAndRunGate(
          'engine-nested-no-bpass', "Merge branch 'engine-nested-no-bpass' — probe",
          touchPath: 'lib/core/services/day_swap/day_swap_rules.dart',
          withBpass: false);
      expect(code, 1);
      expect(lastGateOut, contains('blast-radius=platform requires bpass: accepted'),
          reason: 'the keystone has its own copy of the glob engine; an exact '
              'path inside a subdirectory must resolve there too. Gate said:\n'
              '$lastGateOut');
    });

    test('a file under the sync_domains/** directory glob is judged platform '
        'too', () {
      final code = mergeAndRunGate('engine-domain-no-bpass',
          "Merge branch 'engine-domain-no-bpass' — probe",
          touchPath: 'lib/core/services/sync_domains/coach_sync_domain.dart',
          withBpass: false);
      expect(code, 1);
      expect(lastGateOut, contains('blast-radius=platform requires bpass: accepted'),
          reason: 'sync_domains/** is the one WILDCARD rule this batch added: '
              'prove the keystone\'s own copy of the glob engine resolves it. '
              'Gate said:\n$lastGateOut');
    });

    test('a promoted merge hosted OUTSIDE the services layer is judged platform '
        'too', () {
      final code = mergeAndRunGate('engine-repo-no-bpass',
          "Merge branch 'engine-repo-no-bpass' — probe",
          touchPath: 'lib/shared/repositories/user_repository.dart',
          withBpass: false);
      expect(code, 1);
      expect(lastGateOut, contains('blast-radius=platform requires bpass: accepted'),
          reason: 'user_repository.dart (mergeCloudProgress) must beat the '
              'lib/shared/repositories/** account rule that sits below its own '
              'rule in the registry. Gate said:\n$lastGateOut');
    });

    test('the same engine-only merge WITH bpass: accepted PASSES', () {
      final code = mergeAndRunGate(
          'engine-with-bpass', "Merge branch 'engine-with-bpass' — probe",
          touchPath: 'lib/core/services/sync_queue.dart');
      expect(code, 0,
          reason: 'the record is valid and carries bpass: accepted. If this '
              'fails, the REJECTED test above was failing for a reason other '
              'than the missing bpass. Gate said:\n$lastGateOut');
    });

    test('control: the same record shape on an account-tier file with no engine '
        'edge PASSES', () {
      final code = mergeAndRunGate(
          'account-no-bpass', "Merge branch 'account-no-bpass' — probe",
          touchPath: 'lib/features/ai_coach/zz_keystone_control.dart',
          withBpass: false);
      expect(code, 0,
          reason: 'account tier needs a record but not bpass: accepted. If this '
              'fails, the REJECTED test above proves nothing about the tier. '
              'Gate said:\n$lastGateOut');
    });
  });

  group('Unit 3b — one-record-one-landing (advisory NOTE)', () {
    /// Lands `branchName` on main TWICE: first with a full valid record,
    /// then again (new pubspec.yaml content, so there is something to land)
    /// with the record touched only when [touchRecordOnSecondLanding]. Both
    /// runs use a fresh `-B` checkout, so the second landing's branch starts
    /// from the post-first-merge tip -- a real re-landing, not a rebase.
    ({int exitCode, String out}) mergeTwice(
        String branchName, {required bool touchRecordOnSecondLanding}) {
      final slug = branchName.replaceAll('/', '-');
      final recFile = File('$repo/docs/plan-reviews/$slug.md');

      void writeValidRecord() {
        recFile.writeAsStringSync('''
---
branch: $branchName
blast_radius: platform
review_rounds: 2
ground_truth_verified: true
existing_code_checked: true
verdict: converged
bpass: accepted
bpass_review: docs/reviews/probe-$slug.md
---
''');
        Directory('$repo/docs/reviews').createSync(recursive: true);
        File('$repo/docs/reviews/probe-$slug.md')
            .writeAsStringSync('verdict: accepted\n');
      }

      // First landing.
      _run('git', ['checkout', '-q', '-B', branchName, 'main'], repo);
      File('$repo/pubspec.yaml')
          .writeAsStringSync('name: probe\n# $branchName v1\n');
      _run('git', ['add', '-A'], repo);
      _run('git', ['commit', '-qm', 'change on $branchName v1'], repo);
      _run('git', ['checkout', '-q', 'main'], repo);
      writeValidRecord();
      _run('git', ['add', '-A'], repo);
      _run('git', ['commit', '-qm', 'record for $branchName v1'], repo);
      _run('git', ['merge', '--no-ff', '-q', branchName,
          '-m', "Merge branch '$branchName' — first landing"], repo);

      // Second landing: fresh branch off the NEW main tip, genuinely
      // different content so there is something to commit.
      _run('git', ['checkout', '-q', '-B', branchName, 'main'], repo);
      File('$repo/pubspec.yaml')
          .writeAsStringSync('name: probe\n# $branchName v1\n# $branchName v2\n');
      _run('git', ['add', '-A'], repo);
      _run('git', ['commit', '-qm', 'change on $branchName v2'], repo);
      _run('git', ['checkout', '-q', 'main'], repo);
      if (touchRecordOnSecondLanding) {
        writeValidRecord(); // re-written verbatim is still a no-op diff...
        recFile.writeAsStringSync(
            recFile.readAsStringSync().replaceFirst(
                'review_rounds: 2', 'review_rounds: 3'), // ...so actually change a field.
        );
        _run('git', ['add', '-A'], repo);
        _run('git', ['commit', '-qm', 'record for $branchName v2'], repo);
      }
      _run('git', ['merge', '--no-ff', '-q', branchName,
          '-m', "Merge branch '$branchName' — second landing"], repo);

      final r = _run('dart', ['scripts/check_plan_review_record_exists.dart'],
          repo, extra: {
            'GITHUB_REF': 'refs/heads/main',
            'GITHUB_REPOSITORY_OWNER': 'upendraprasad19',
          });
      return (exitCode: r.exitCode, out: '${r.stdout}${r.stderr}');
    }

    test('a re-landing with an UNCHANGED record prints the advisory NOTE, '
        'but does not block the merge', () {
      final r = mergeTwice('reuse-stale', touchRecordOnSecondLanding: false);
      expect(r.out, contains('NOTE (possible stale reuse)'),
          reason: 'the second landing reused the first landing\'s record '
              'byte-for-byte -- this must be surfaced.\n${r.out}');
      expect(r.out, contains('reuse-stale'));
      expect(r.exitCode, 0,
          reason: 'this check is advisory-only for now (§4.11 soft-rollout) '
              '-- it must never block a merge on its own.\n${r.out}');
    });

    test('a re-landing with an UPDATED record does NOT print the NOTE', () {
      final r = mergeTwice('reuse-fresh', touchRecordOnSecondLanding: true);
      expect(r.out, isNot(contains('NOTE (possible stale reuse)')),
          reason: 'the record was genuinely modified for the second landing '
              '-- flagging it would be a false positive that erodes trust in '
              'the advisory.\n${r.out}');
      expect(r.exitCode, 0);
    });

    test('a FIRST landing of a brand-new branch name never prints the NOTE',
        () {
      final code = mergeAndRunGate(
          'brand-new-branch', "Merge branch 'brand-new-branch'");
      expect(code, 0);
      // Re-run standalone (mergeAndRunGate discards stdout) to inspect text.
      final r = _run('dart', ['scripts/check_plan_review_record_exists.dart'],
          repo, extra: {
            'GITHUB_REF': 'refs/heads/main',
            'GITHUB_REPOSITORY_OWNER': 'upendraprasad19',
          });
      expect(r.stdout, isNot(contains('possible stale reuse')));
    });
  });
}
