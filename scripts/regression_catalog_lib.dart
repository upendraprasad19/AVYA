// scripts/regression_catalog_lib.dart
//
// Pure parsing logic for check_regression_catalog.dart, split out so it's
// unit-testable without needing a real docs/diagnoses/INDEX.md on disk or a
// `flutter test` invocation. Named WITHOUT the `check_` prefix, matching
// every other gate's `_lib.dart` companion in this directory (e.g.
// worktree_guard_lib.dart, plan_review_record_lib.dart) -- pre-commit.sh's
// bounded-parallel gate runner globs literally `scripts/check_*.dart` and
// `dart run`s each match with no arguments; a `check_`-prefixed lib file
// with no `main()` would be swept into that loop and fail as a bogus gate.
// See test/scripts/regression_catalog_lib_test.dart.

import 'dart:io' show Platform;

/// Extracts every distinct test-file path referenced by an INDEX.md row
/// dated on/after [cutoff].
///
/// The "Test path" column is free text (mirrors a diagnose-doc's
/// `regression_test_planned` field), so a single row's cell routinely holds
/// several comma/period-separated paths plus prose annotations in parens --
/// e.g. `test/a_test.dart, test/b_test.dart (NEW, round-2).` This scans for
/// every `test/**.dart` / `test/**.sql` TOKEN in the row instead of trying
/// to capture the whole cell as one path -- prose and punctuation around
/// each token are simply not matched. A stray space right after a path
/// separator (a known typo shape in a couple of historical entries, e.g.
/// `test/contracts/ foo_test.dart`) is normalized away first so the token
/// regex still finds it.
Set<String> extractRecentTestPaths(String indexContent, DateTime cutoff) {
  final testPaths = <String>{};
  final rowDatePattern = RegExp(r'^\|\s*(\d{4}-\d{2}-\d{2})\s*\|');
  final pathToken = RegExp(r'test/[A-Za-z0-9_/]+\.(?:dart|sql)');
  for (final line in indexContent.split('\n')) {
    final rowMatch = rowDatePattern.firstMatch(line);
    if (rowMatch == null) continue;
    final date = DateTime.tryParse(rowMatch.group(1)!);
    if (date == null || date.isBefore(cutoff)) continue;
    if (!line.contains('test/')) continue; // e.g. "n/a" rows, no token to find
    final normalized = line.replaceAll(RegExp(r'/[ \t]+'), '/');
    for (final m in pathToken.allMatches(normalized)) {
      testPaths.add(m.group(0)!);
    }
  }
  return testPaths;
}

/// `.sql` regression paths aren't Dart tests -- `flutter test` cannot
/// "load" them. Splits an extracted path set into the Dart paths (runnable
/// via `flutter test`) and the `.sql` paths (existence-checked only; each
/// runs against live Postgres via its own dedicated harness, not this gate).
///
/// A cited `.dart` path that is not a `_test.dart` file (a shared harness or
/// helper a diagnose doc names alongside its tests) goes to [helperPaths]:
/// existence-checked only, never handed to `flutter test`, which fails to load
/// a file with no `main` (2026-09-28, the day-swapper merge commit, where the
/// doc a9d3f6 cited `sync_domain_skip_harness.dart`).
({List<String> dartPaths, List<String> sqlPaths, List<String> helperPaths})
    splitDartAndSqlPaths(
  Iterable<String> paths,
) {
  final dartPaths = <String>[];
  final sqlPaths = <String>[];
  final helperPaths = <String>[];
  for (final p in paths) {
    if (p.endsWith('.sql')) {
      sqlPaths.add(p);
    } else if (p.endsWith('_test.dart')) {
      dartPaths.add(p);
    } else {
      helperPaths.add(p);
    }
  }
  return (dartPaths: dartPaths, sqlPaths: sqlPaths, helperPaths: helperPaths);
}

/// The prefixes of the repo-owned (and git / GitHub-owned) control-variable families a
/// spawned child must not inherit. See [scrubbedChildEnvironment].
const List<String> childEnvStrippedPrefixes = <String>[
  'GIT_',
  'GITHUB_',
  'CONTRACT_SWEEP_',
  'PRE_COMMIT_',
  'PRE_PUSH_',
  'DISCIPLINE_HOOK_',
  'MINT_OI_',
  'MINT_MIG_',
];

/// Exact (case-insensitive) names stripped from a child: operator escape hatches,
/// secrets and build inputs the repo's scripts read, and device selectors.
const List<String> childEnvStrippedNames = <String>[
  'PUSH_BEFORE',
  'ALLOW_RAW_GIT',
  'ALLOW_MAIN_COMMIT',
  'FOUNDER_APPROVED_NO_VERIFY',
  'REUSE_GATE_APPROVED',
  'SUPABASE_ACCESS_TOKEN',
  'SUPABASE_ACCESS_TOKEN_FITNESS',
  'SUPABASE_SERVICE_ROLE_KEY',
  'SUPABASE_URL',
  'SUPABASE_ANON_KEY',
  'RAZORPAY_KEY_ID',
  'USDA_API_KEY',
  '_SKIP_RENDER_CHECK',
  'ANDROID_DEVICE_ID',
  // OI-482: the git hooks' kill switch for the dart-run retry (scripts/_dart_bin.sh). EXACT name: no other AVYA_* name is stripped.
  'AVYA_DART_RUN_RETRY',
  // The one-local-full-suite lock's nesting marker (scripts/_suite_lock.sh): a child inheriting it would skip the
  // lock, so the lock's own tests would pass vacuously under scripts/run_full_suite.sh. EXACT name.
  'AVYA_SUITE_LOCK_HELD',
  // The session that runs the tests: a child inheriting it would record fixture commits as that session's (c4e19b).
  'CLAUDE_CODE_SESSION_ID',
  // main-tested-once: the repository variable that makes a push to main test everything (scripts/ci_already_tested.dart)
  'CI_ALWAYS_TEST_MAIN',
  // Test fixture / report re-record switches: a child inheriting one would rewrite a fixture.
  'RECORD_GENERATOR_GOLDEN',
  'RECORD_LIBRARY_REFERENCE',
  'RECORD_LIBRARY_REFERENCE_IDS',
  'WRITE_CORE_LIST_REPORT',
  'WRITE_SESSION_BUDGET_REPORT',
  'WRITE_REST_BY_TYPE_REPORT',
  // Unit 2B: the day-floor kill-switch fixture's recorder (test/plan_generator/day_floor_kill_switch_test.dart).
  'RECORD_DAY_FLOOR_HASHES',
  // OI-599: the food-type parity fixture's writer (test/contracts/server_diet_filter_parity_test.dart).
  'RECORD_DIET_FILTER_FIXTURE',
  // OI-702: the target-derivation characterisation fixture's recorder (test/contracts/target_inputs_characterisation_test.dart).
  'RECORD_TARGET_INPUTS_FIXTURE',
  // AS5c-2: every profile instead of the sample, and the shares in build/ (test/train/volume_step_share_test.dart).
  'RECORD_VOLUME_STEP_SHARE',
  'RECORD_COACH_EXIT_REQUESTS',
  // Generator step 1A: the plan audit's output directory (a child would write 4,608 plans there).
  'PLAN_AUDIT_OUT',
  // t108: the plan audit's physique focus (a child would audit focus plans under a no-focus label).
  'PLAN_AUDIT_FOCUS',
  // Unit 3A: the plan audit's kill-switch keys (a child would audit a switch-off world under an ON label).
  'PLAN_AUDIT_DISABLE',
  // Unit 1B-F: the injured and focus grid dumps' output directories (hours of plan generation in a child).
  'INJURED_GRID_OUT',
  'FOCUS_GRID_OUT',
  // Generator step 4 (OI-53): the history simulation dump's output directory (a child would write 1,728 x 2 plans)
  // and its scenario filter (a child would run a narrowed simulation under the full label).
  'HISTORY_SIM_OUT',
  'HISTORY_SIM_SCENARIOS',
  // OI-348 Landing 1a-ii: the random-schedule test's seed count (a child would run a narrowed or a
  // much longer convergence test under the same label; test/sync/nutrition_slot_convergence_random_test.dart).
  'NSLOT_SEEDS',
];

/// Variables read by an EXTERNAL tool (not by any repo script), stripped because a
/// spawned git fixture otherwise takes its author identity from them (diagnose
/// d9e4b1). Hand-listed: no scan of the repo's own scripts can see an external reader.
const List<String> childEnvExternalReaders = <String>['EMAIL'];

/// The environment to hand the child `flutter test`, with git's hook variables
/// removed.
///
/// WHY THIS EXISTS. This gate runs ONLY on merge commits, i.e. always as a child
/// of the `pre-commit` hook — and git exports `GIT_DIR`, `GIT_WORK_TREE` and
/// `GIT_INDEX_FILE` into every hook. Those override BOTH `workingDirectory:` and
/// `-C <path>`, so a test that builds its OWN throwaway git repo is silently
/// redirected at the real repository (feedback_mistake_git_hook_env_leak). The
/// real repo is mid-merge at that moment, so those tests fail on state that has
/// nothing to do with the change under review.
///
/// Measured, not theorised (2026-08-13, merging supabase-http-fix): the walk
/// reported 9 failures across git_safety_hook_integration_test.dart,
/// review_gate_staged_content_not_working_tree_test.dart and
/// blast_radius_content_rule_wired_all_scripts_test.dart. The same three files
/// run standalone against the same mid-merge repo: 38/38 PASS. Re-running one of
/// them with `GIT_DIR`/`GIT_INDEX_FILE` exported reproduces the failures exactly.
/// The gate was manufacturing false failures on every conflicted merge.
///
/// `GITHUB_*` and `PUSH_BEFORE` are scrubbed too, matching the hermetic contract
/// the gate-e2e family already shares (test/contracts/gate_e2e_env_hermetic_test.dart)
/// — one of the affected files reads `GITHUB_EVENT_PATH` (diagnose c3f8e1).
///
/// `ALLOW_RAW_GIT` and `FOUNDER_APPROVED_NO_VERIFY` are scrubbed for a DIFFERENT
/// reason, and it is the reason 4f2a9e missed them (diagnose d81f3c). The vars
/// above are set by a MACHINE — git exports `GIT_*` into every hook, Actions
/// exports `GITHUB_*` into every job — so they are easy to enumerate by asking
/// "what does the runner set?". These two are set by the OPERATOR, on the
/// command line, and specifically when they are about to run the merge that
/// invokes this gate. `scripts/git_safety_hook.dart:126-127` reads both and
/// treats either as permission to allow a raw `git commit` / `git push`, so a
/// leak does not merely misdirect the child: it inverts the assertion.
/// `git_safety_hook_integration_test.dart` asserts the hook DENIES, and under a
/// leak the hook correctly allows — the test fails while both halves behave as
/// designed, which reads as a code regression whose obvious remedy is
/// `--no-verify`. Measured 2026-08-30, merging `oi150-phase-merge`: 3 assertions
/// failed that way; dropping the var from the parent shell made the same merge
/// pass with the catalog reporting 64 recent tests green.
///
/// Everything else — PATH above all — is preserved: the child still has to find
/// `flutter`.
///
/// This is the ONE canonical scrub. `git_safety_hook_integration_test.dart`
/// delegates here rather than keeping the second, narrower copy it used to
/// carry, because two lists that must agree are the drift class this repo
/// tracks — and they had already drifted: that copy stripped the three `GIT_*`
/// names only, so it leaked both hatches straight into the hook under test even
/// when this function was never involved.
///
/// 2026-10-06 (diagnose in docs/diagnoses/2026-10-06-spawn-test-env-leak-*.md): the
/// list below was extended from the three families above to EVERY environment
/// variable the repo's own scripts read as a control switch, because a spawned test
/// that inherits one is inverted or skipped by it (class 2.56, fifth instance:
/// `contract_sweep_e2e_test.dart` inherited `CONTRACT_SWEEP_NESTED=1` from the very
/// sweep that ran it and 5 of its 7 tests failed). The lists are exported so
/// `test/contracts/spawn_env_manifest_test.dart` can check them against a scan of
/// what the scripts actually read (two-way) instead of trusting this hand-kept copy.
/// Repo-owned families are matched by PREFIX; everything else by EXACT name (class
/// 2.56's rule: never widen an exact name to a prefix, `SUPABASE_` is not ours).
/// `DART_BIN_OVERRIDE` is deliberately NOT here: the merge walk's child contains tests
/// that read it from their own process environment to find dart.
Map<String, String> scrubbedChildEnvironment(Map<String, String> parent) {
  final env = Map<String, String>.from(parent);
  env.removeWhere((k, _) => isChildControlVariable(k));
  return env;
}

/// The zone a gate's `flutter test` child runs in, off Windows. CI pins `TZ: Asia/Kolkata` at
/// workflow level and pre-push pins it for its own suite; this is the same zone.
const String catalogTestTimeZone = 'Asia/Kolkata';

/// Sets the zone of a gate's `flutter test` child in [env] (the catalog walk below and
/// `scripts/contract_sweep.dart`).
///
/// Off Windows: `TZ` is pinned to [catalogTestTimeZone] (OI-459).
///
/// On Windows: every spelling of `TZ` is REMOVED and the child runs in the machine's own
/// zone (diagnose d0b7e4). The C runtime Dart uses there cannot read an IANA name:
/// measured 2026-11-28 on an India-time machine, no `TZ` gave a +330 minute offset and
/// `TZ=Asia/Kolkata` gave 0, so the pin ran the tests in UTC and failed date tests on a
/// clean tree. A Windows machine that is not on India time runs them in its own zone.
void applySuiteZone(Map<String, String> env, {required bool isWindows}) {
  if (isWindows) {
    env.removeWhere((k, _) => k.toUpperCase() == 'TZ');
  } else {
    env['TZ'] = catalogTestTimeZone;
  }
}

/// The environment for the catalog walk's `flutter test` child: the canonical scrub
/// ([scrubbedChildEnvironment]) PLUS the zone rule of [applySuiteZone]. [isWindows]
/// defaults to this machine; tests pass it so both branches run on every platform.
///
/// Why the pin lives HERE and not in `safe_commit.sh` / `land_pr.sh`: the walk runs from
/// the pre-commit hook on a merge commit, and the hook fires for EVERY way of making one
/// (those two wrappers, `safe_merge.sh`, a plain `git merge`). A wrapper-level export
/// covers only the wrappers; the spawn site covers all of them.
///
/// Why it matters: the VPS runs UTC and the suite's date-boundary tests assume IST. The
/// two zones name different calendar dates between 18:30 and 24:00 UTC, so the walk
/// passes in the VPS's morning and fails in its evening with no code change (PR #204's
/// landing failed 6 tests that way; the same files passed under `TZ=Asia/Kolkata`).
/// [scrubbedChildEnvironment] itself must keep passing `TZ` through unchanged: other
/// callers (git_safety_hook_integration_test, test/helpers/spawn.dart) share it.
Map<String, String> catalogChildEnvironment(Map<String, String> parent, {bool? isWindows}) {
  final env = scrubbedChildEnvironment(parent);
  applySuiteZone(env, isWindows: isWindows ?? Platform.isWindows);
  return env;
}

/// True when [name] is one the scrub removes (case-insensitive: Windows environment
/// names are). The one decision point both [scrubbedChildEnvironment] and the spawn
/// helper's `extra:` guard (test/helpers/spawn.dart) use, so the two cannot disagree.
bool isChildControlVariable(String name) {
  final u = name.toUpperCase();
  return childEnvStrippedPrefixes.any(u.startsWith) ||
      childEnvStrippedNames.contains(u) ||
      childEnvExternalReaders.contains(u);
}

/// Splits [paths] into groups whose joined length stays under [maxChars].
///
/// `Process.run(..., runInShell: true)` goes through cmd.exe on Windows, which
/// rejects a command line over 8191 characters with "The syntax of the command
/// is incorrect." The 30-day window held 145 test paths (8099 characters before
/// the `cmd /c` wrapper), so every merge commit on Windows failed the catalog
/// walk with no test actually red. One `flutter test` call per group keeps the
/// walk covering every path.
List<List<String>> chunkPathsByCommandLength(
  Iterable<String> paths, {
  int maxChars = 6000,
}) {
  final chunks = <List<String>>[];
  var current = <String>[];
  var length = 0;
  for (final p in paths) {
    if (current.isNotEmpty && length + p.length + 1 > maxChars) {
      chunks.add(current);
      current = <String>[];
      length = 0;
    }
    current.add(p);
    length += p.length + 1;
  }
  if (current.isNotEmpty) chunks.add(current);
  return chunks;
}
