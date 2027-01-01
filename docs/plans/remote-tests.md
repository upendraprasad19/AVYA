# Plan: deliberate breaks (mutants) on GitHub's machines

Branch / worktree `remote-tests`. Founder decision 2026-12-24 (chat): the repository stays public until just before the store
launch, and work moves from the VPS and the laptop to GitHub's free machines. This is change 2; change 1 is
`docs/plans/push-sweep-open-pr.md`. Blast radius **platform** (a workflow). Execution mode (§4.12.7): **inline**. Type `feat(process)`.

## 1. Why this is the third design

Two review rounds found 5 and then 6 serious faults in a tool that snapshots an uncommitted work tree onto a throwaway public
branch: what it publishes, index state, cleanup across sessions, a hook exemption. CLAUDE.md §4.12.1: a unit that keeps
producing them is too large. The need was measured again with change 1 in place:

| Local work today | After change 1 |
|---|---|
| A wide test run of a draft (7,059 to 9,826 tests, on the VPS) | commit on the branch, push, and the pull request's CI runs the core suite, and the plan-generator sweeps when the diff touches their inputs, in about 14 minutes. No new tool: `land_pr.sh <pr> --ci-only`, permitted since 2026-11-11 |
| Deliberate breaks, 59 to 84 per step, each a local test run | nothing on GitHub does this: **this plan** |
| One or two test files while writing code; a draft the pre-commit gates still refuse | stays local |

**Prerequisite:** change 1 (`push-sweep-pr`) merged and its hook installed; without it a push of a large branch costs 39 to 72 minutes.
Nothing uncommitted is ever sent, so the snapshot, the `rt/` branches, the hook exemption, the content scan and the cleanup are gone.

## 2. What is built

1. **`.github/workflows/mutants.yml`**. Triggers: `workflow_dispatch` on the BRANCH (`ref` = the pushed branch, so run and caches belong to it), input `spec` only (JSON
   text); and `pull_request` limited to `paths:` of this workflow, `scripts/run_mutants*` and `test/fixtures/mutants/**`, which runs the fixed self-test spec (item 5). So the workflow is
   proven on its own pull request, before it is on `main`. `permissions: contents: read`; no secret; the input reaches scripts through `env` only.
   Each shard job equals a CI core shard up to the test command: Flutter `'3.41.4'`, `flutter pub get`, `dart run scripts/build_local_indexes.dart`, workflow-level
   `TZ: Asia/Kolkata`, `--exclude-tags golden`. Job limit 60 minutes. Report uploaded with `if: always()`, one name per shard, kept 3 days.
2. **The spec**: `{"tests": ["test/..._test.dart", ...], "mutants": [{"name", "file", "from", "to"}, ...]}`. One test list for all mutants; 1 to 90 mutants with unique names; at most 60,000 bytes;
   `from` differs from `to` and occurs exactly once in `file`; `file` under `lib/` or `scripts/`, ending in
   `.dart`, `.sh` or `.py` (a known comment token), and not `scripts/run_mutants*`. Anything else refuses the whole spec before a job starts.
3. **`scripts/run_mutants.dart`** + pure `scripts/run_mutants_lib.dart`. `plan` prints the shard matrix: one shard per 15 mutants, at most 6. `run --shard i/n` does, in order: the tests on the
   unbroken code; the **control** (ONE test run with a comment line, in each file's own comment token and line ending, appended to EVERY file this shard will break); then each mutant: write, compile check, test,
   restore the exact bytes, compare them. The compile check is `dart analyze` (errors only) on the broken `.dart` file and on every Dart file that names it in an `import`, `export` or `part` line, so a changed signature shows, and `sh -n` / `python3 -m py_compile` for a script: a test that SPAWNS a broken
   script fails like any other, so the test report alone cannot tell. TypeScript is refused: a Flutter test can only read its text. The report is rewritten after every mutant, so a job that dies loses one mutant, not all.
   **It refuses to run unless `GITHUB_ACTIONS=true`** (tests pass `--allow-here` in their own throwaway repository): it never edits a session's work tree. A
   test run is stopped at three times the unbroken run plus a minute, at most 10 minutes; it is killed with its children: flutter is started through `setsid`, so the child leads its own group, and the kill is `kill -KILL -- -<pid>` (without `setsid` it
   would hit the runner's own group; without `--` the tester survives; both probed). A shard starts a mutant only when three such runs and 3 minutes still fit before minute 55, and marks the rest `not-run`, so it
   ends by itself before the 60 minute limit; a job GitHub cancels would leave a "cancelled" check that holds the merge back until a later run of the same name.
4. **`sh scripts/remote_mutants.sh <spec.json>`** (over `scripts/remote_mutants.dart`): refuses unless HEAD is the pushed tip of its branch, the work tree is clean and the repository is public.
   Starts the run (`gh api --input`, JSON body, `return_run_details: true`; without a run id it looks for a dispatch run on this branch and commit that was not in the list read before the call, 2 minutes at most; none or more than one is `error`), waits, downloads,
   prints one line per mutant and the last line `result: all-caught|not-all-caught|error`. Exit 0 / 1 / 4 / 2 refused.
5. **The self-test spec** `test/fixtures/mutants/selftest.json`: one mutant each that is caught, survives, and does not compile, against a small existing library. The pull request job checks
   the three verdicts and is red when one differs. Which of the two runs is decided by the event name, never by an empty input: an empty dispatch is refused.

**How a test is identified:** suite path (from the `suite` event) + test name + its index among equal names. The unbroken run's passed set holds hidden entries too, because a failing
`setUpAll` is reported as `(setUpAll)` and its tests then appear nowhere.

| Verdict | When | Proof? |
|---|---|---|
| `caught` | complete report, it compiles, at least one COUNTED test failed, failed again when its file ran a second time, and passed when that file ran on the restored code | yes |
| `did-not-compile` | the compile check fails, or a suite's first entry is exactly `loading <its path>` with an error, whatever else failed | no |
| `survived` | complete report, no counted test failed so; prints failures that were not counted, tests that failed only once, tests that fail on the restored code too, and tests missing against the unbroken run | no |
| `timed-out` / `not-run` / `no-test-ran` | killed / out of time / every test skipped | no |

A test is **counted** when it passed (not skipped) on the unbroken code in the same job AND passed in the control. A test that reacts to a mere comment is printed as "reacts to any edit" and never
proves anything.

A report is complete when it ends with the `done` event; lines that are not JSON (flutter's own chatter) are skipped. **`error` for the whole run**: the unbroken code is not green; no counted test is left; the control does not compile; a shard report is missing; or the names in all reports are not exactly the names in the spec. `all-caught` needs every name `caught`.

**The merge wrapper judges every check on the head commit** (`safe_pr_merge_lib.dart:231-257`). A finished mutants job is therefore always green and carries its verdict in the report only (the
self-test excepted); a run still going holds a merge back until it ends, which is right. `run` exits 0 for every verdict and
also when it could not work: the report then carries the reason and the last line is `error`.

## 3. Also in this batch

- `.claude/commands/build-apk.md:499` and its mirror `.opencode/command/build-apk.md:503` read the newest run on `main` of ANY workflow; today the nightly live run can already answer for
  "Test & Analyze", in both directions. Both gain `--workflow "Test & Analyze"`; the pin covers every `gh run list` in the file. A bug fix: diagnose doc.
- `scripts/check_ci_flutter_version.dart` reads only `test.yml` today; it is EXTENDED to every workflow file, with its own mutation proof.

## 4. Landing, and rules after the first use

The pull request changes `.github/`, so the wrapper refuses it without `--allow-workflow-change`, given after the diff has been read and the self-test is green. A
`pull_request` workflow runs from the merge commit, so the self-test runs although the file is not on `main` yet.

First use on the branch itself, once the workflow is on `main`: the 20 mutants of change 1 (`docs/plans/push-sweep-open-pr.md` section 8), whose local verdicts are known. Then, in a docs-only
pull request: CLAUDE.md §4.3, §4.4 rule 21 and §4.12.8 (wide runs through the pull request, more than 5 breaks through `remote_mutants.sh`), the brief preamble and
code-review SKILL.md (reviewers hand over a spec, never edit a shared worktree).

## 5. Limits, stated

Spec and logs are public, like the branch. 20 jobs at once per account, shared with CI. On a private repository the script refuses. A mutants run is never accepted as CI. Deno and SQL
tests are not covered. The GitHub login on the VPS needs the `workflow` permission to push the workflow file (present on 2026-12-24).

## 6. Tests (each guard mutated once)

- `run_mutants_lib_test.dart`: spec refusals, shard plan, identity (same name in two files, twice in one file), the verdict table over REAL recorded flutter 3.41.4 reports: failing `setUpAll`,
  compile error beside a passing file, all skipped, truncated; a counted, an uncounted and a once-only failure; a real test named "loading ...".
- `run_mutants_e2e_test.dart` (throwaway repository, stub `flutter`, `runSpawn`, file-level `@Timeout`): order; exact bytes back for CRLF and non-ASCII files; refusal outside GitHub; a timeout
  leaves no grandchild; a spawned script that does not parse is `did-not-compile`; the time budget; a control in every file to be broken; report valid after a crash between two mutants.
- `remote_mutants_e2e_test.dart` (stub `gh`): each refusal, no run id, missing shard, a name missing from the reports.
- `mutants_workflow_shape_test.dart`: triggers, read-only, no `secrets.`, no `${{ }}` inside `run:`, no job named like a required check, the CI-equal steps compared with `test.yml`'s own.
- Registrations: `spawn_env_manifest_test` (`GITHUB_ACTIONS` is known; the spec's name is new), `docs/blast_radius.yaml` platform for the workflow and four scripts,
  `docs/naming_conventions.md` ("mutant", "control"). `ci_lockfile_enforced_test`, `ci_integration_job_on_pr_test` stay green.

## 7. Review log

Rounds 1 and 2 (2026-12-24) reviewed the snapshot design; their findings on dispatch typing, the build gate and registrations are adopted here, the rest went with the design.
Round 3 (first on this design): 0 P0, 5 P1 (setUpAll, equal test names, an empty list as all-caught, the merge wrapper, CI-equal setup), 8 P2, 3 P3; all adopted. Cut on its
advice: the per-mutant test list, the shard input, local use of the runner, the paid switch.
Round 4 (second on this design, report formats and kill mechanics proved by probe): 0 P0, 3 P1 (shard cap, a broken spawned script counted as caught, the workflow-change flag), 5 P2, 3 P3; all adopted;
the `unstable` row is folded into `survived`. A workflow without a Flutter step passes the version gate.
Re-check of the folded text by the same reviewer: F1 to F11 settled; one new P1 (the control covered only the first file) and two P2 (importers not analysed, the time budget), all three
adopted with its own fixes; **converged**.

## 8. Mutations

56 on the final code, run 2026-12-24 in a separate clone, one at a time, each confirmed in the file: 19 in `run_mutants_lib.dart`, 11 in `run_mutants.dart`, 12 in
`remote_mutants.dart` and its wrapper, 4 in the version gate, 7 in the workflow, 3 in the build command. All 56 turned at least one test red.
The self-test spec with the real Flutter gave the three expected verdicts in 100 seconds on the VPS.

After the code review (two ways to a false `caught` shown with the real Flutter: a test that fails by chance, and one that fails once it has run a few times), the
run on the restored code and the other folds got 17 mutants of their own: all 17 turned at least one test red. What is left: a test that fails by chance with probability p is still taken as
proof with p² × (1 - p); at 1 in 100 that is 1 in 10,000 per mutant.
