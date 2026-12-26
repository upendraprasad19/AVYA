---
reviewed_at: 2026-12-25T14:50:00+05:30
staged_against: a2e568d0cdbe7ef7ad82d032a080fddf555379c2
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [workflow_semantics, cache_scope_poisoning, contract_test_soundness, mutation_gaps, doc_false_statements, missing_input]
findings_count: 4
verdict: accepted
verdict_note: accepted by the author under the founder's delegation (2026-12-16), every finding terminal
---

# Code Review (B-pass) - OI-722, Build Check (APK) Gradle copy

Diff read: dac5fb29b..a2e568d0c (test.yml, two tests, plan, plan-review record, diagnose doc). Overall: **no P0, no P1, no P2**. The workflow does what the plan says; the 4f168d2 PR run (51758752471) ran the shipped shape green: both restores matched setup-java's copies by restore key, both saves were skipped on the PR. Four P3 findings, all about the guard being narrower than it could be.

## Tuning entry

- **2026-12-25** - blast-radius platform - 4 findings; 0 false_alarm; tuning: for a workflow that saves a cache, ask which events carry `github.ref == main` (push, pull_request_target, workflow_run, schedule, dispatch), and mutate the ORDER of steps against checkout, not only the text of the steps.

## Findings

### 1. P3 - save guard rests on `github.ref` alone
- **file:line:** .github/workflows/test.yml:807, :815; test/contracts/ci_gradle_cache_test.dart (the `if` pin)
- **claim:** On `pull_request_target`, `workflow_run`, `schedule` and `workflow_dispatch` runs of the default branch, `github.ref` is `refs/heads/main`. Today test.yml has none of these (grep: no `pull_request_target`/`workflow_run` in any workflow), so nothing is exposed. But the one thing that keeps a pull request out of main's cache scope is this string, and a later trigger added to `on:` (a plausible one: `pull_request_target` for labels) would let PR-controlled code (checked out by that trigger) write into main's scope, which a main run then restores through `gradle-caches-`.
- **how checked:** break 5 below (added `pull_request_target:` to `on:`): both tests stay green.
- **fix:** `if: github.event_name == 'push' && github.ref == 'refs/heads/main' && steps.<id>.outputs.cache-hit != 'true'`, and the test pins it. Cheap, and the concurrency comment already says the run on `main` is the push.
- **status:** fixed. `github.event_name == 'push' &&` in both conditions, said in the comment, pinned.

### 2. P3 - nothing pins the restores AFTER checkout
- **file:line:** test/contracts/ci_gradle_cache_test.dart:97-108 ("main alone saves...")
- **claim:** `hashFiles(...)` reads the workspace when the step starts. Both restores moved above `actions/checkout` hash nothing, the key becomes the constant `gradle-caches-flutter3.41.4-java17-` and a plugin bump again leaves the key unchanged: the OI-722 fault, back, with every test green. The test only orders restore < build < save.
- **how checked:** break 2 (both restore steps moved above checkout): 11/11 pass.
- **fix:** `expect(at(restoreName), greaterThan(at('actions/checkout...')))` (find the checkout step by `uses`).
- **status:** fixed. The test asks for both restores after the checkout; the break is red.

### 3. P3 - other ways to get a copy nobody reads, or one that anybody writes, are not pinned
- **file:line:** test/contracts/ci_gradle_cache_test.dart (whole file), test/contracts/ci_workflow_concurrency_test.dart:83-95
- **claim:** Each of these keeps the 11 tests green: (a) a third step `actions/cache@v6` (restore+post save, no `main` condition) on the same path (break 1; the concurrency regex only counts `cache/restore|save@`); (b) `enableCrossOsArchive: true` on a restore step: GitHub's version hash changes, so no stored copy matches any more, and the step still reports success (break 3); (c) `GRADLE_USER_HOME` set in the job: the cached path is no longer where Gradle writes (break 6); (d) `runs-on` changed to `ubuntu-24.04-arm` (break 4; the path is hard-coded `/home/runner`, and the setup-java copy carries `Linux-x64`). Cache v3 instead of v6 also passes (break 7); that is deprecated on GitHub, but the test only compares the two versions with each other, which I leave to the author.
- **how checked:** breaks 1, 3, 4, 6, 7 below, each 11/11 green.
- **fix:** in the second file: no `uses` starting `actions/cache@` in the job; `enableCrossOsArchive` absent from the four cache steps; no `env` key at job level and no `GRADLE_USER_HOME` in the workflow; `job['runs-on'] == 'ubuntu-latest'` with a line saying the path and the setup-java copy's name depend on it.
- **status:** fixed. The test pins the inputs of the four steps, that there are only these four, the machine and that nobody sets GRADLE_USER_HOME; breaks 1, 3, 4 and 6 are red. The major version of the action (break 7) is not pinned: GitHub itself refuses `@v3`, and a bump may rightly change it.

### 4. P3 - two pins tied to things that may rightly change, without saying so
- **file:line:** test/contracts/ci_workflow_concurrency_test.dart:86-92; test/contracts/ci_gradle_cache_test.dart:101-105
- **claim:** (a) The concurrency regex needs `uses: actions/cache/(restore|save)@vN`, then `with:`, then `path: |` as the FIRST key of `with`, then the literal `/home/runner/.gradle/caches`. Reordering `with` keys (`key:` first) or a `~/.gradle/caches` spelling, both valid, turns it red with a message about "re-downloading the whole graph", which points away from the cause. The comment above it does not say the order matters. (b) The Gradle-cache test finds the build step by the literal name `Build debug APK (validates compilation)`; a rename makes `at()` return -1 and the failure reads `Expected: a value greater than <0>` with no hint. (The second file does carry a note for the `cf40b4dc` pin, good.)
- **how checked:** read; (a) reasoned from the regex, not run.
- **fix:** one comment line in each, and `reason:` on the `greaterThan(0)`.
- **status:** fixed. Both messages say what has to follow.

## Breaks (my own copy of test.yml, one at a time, put back by copy; both test files, 11 tests)

| # | Break | Result |
|---|---|---|
| 1 | third step `actions/cache@v6` on the caches path, saves on every ref | green (not caught) |
| 2 | both restore steps moved above checkout (hash of nothing) | green (not caught) |
| 3 | `enableCrossOsArchive: true` on the caches restore | green (not caught) |
| 4 | `runs-on: ubuntu-24.04-arm` | green (not caught) |
| 5 | `pull_request_target:` added to `on:` | green (not caught) |
| 6 | job `env: GRADLE_USER_HOME: /tmp/gradle-home` | green (not caught) |
| 7 | restore/save `@v3` instead of `@v6` | green (not caught) |
| 8 | `if: github.event_name == 'push'` on a restore step | red (caught, 1 test) |
| 9 | `if: always() && ...` on a save step | red (caught, 1 test) |

(Baseline 11/11 green. Nine breaks, one under the limit; the breaks the plan lists were not repeated.)

## Seat notes

- **G1** Read as GitHub runs it. Fork PR: restore only (read of main's scope is allowed), saves skipped, no secret needed. Manual run: test.yml has no `workflow_dispatch`; if one is added on main the exact-key rule still holds. `develop` push: restores main's copies, never saves (documented, fine). Re-run of a failed job: ref and key are recomputed, a failed build never reaches a save, an exact hit skips the save. Main run cancelled mid-job: `cancel-in-progress` is false on main; a manual cancel leaves no save and no half copy (upload commits at the end), the next run restores the older copy. `cache-hit` is `'false'` or unset on a restore-key hit/miss, so `!= 'true'` is right; `cache-primary-key` is an output of `cache/restore`. `path: |` with a single line parses to one path. hashFiles runs after checkout in the shipped order. Run 51758752471 (the shipped shape, on the PR) confirms both restore-key fallbacks and both saves skipped. Findings 1 and 2 are the only gaps in the workflow itself.
- **G2** grep over the repo: no other workflow, script or test uses setup-java's `cache:`; `mutants.yml` and `live-integration.yml` use flutter-action's own cache only. The old name `setup-java caches gradle` survives only in history documents (closed_issues.md:4061, closure yaml, a 2026-10-21 diagnose, plans) and in two commit-message strings in tests. Other tests that read test.yml (`ci_lockfile_enforced_test`, `ci_unit_test_matrix_shape_test`, `ci_integration_job_on_pr_test`, `mutants_workflow_shape_test`, `check_ci_flutter_version.dart`) read other jobs or the flutter pin; the job-section reader there looks at jobs lines at 1-2 spaces only. The PR run at 4f168d2 was green. The `yaml` package the new test imports is not in pubspec.yaml (only in pubspec.lock); `mutants_workflow_shape_test` and `scripts/blast_radius_from_diff.dart` already do the same.
- **G3** Nine breaks, table above; 7 of 9 not caught (findings 1 to 3), finding 4 is about what may change. The plan's own list of breaks I did not repeat.
- **G4** A pull request cannot write a copy a main run reads: the save is on `github.ref == main`, a PR run's cache scope is `refs/pull/N/merge`, a branch workflow run is scoped to the branch, and main reads only main's scope plus nothing else. Who can write main's scope: any run with `github.ref == main`: test.yml push (the one save), `live-integration.yml` (push to main, schedule; no Gradle step), `mutants.yml` (dispatch on main; no Gradle step). No `pull_request_target` or `workflow_run` in any workflow (grep). Fork PR: cannot write. The repository is public, so keys and sizes are readable by anyone, but no secret enters a cache (the `.env` is in the workspace, not under `~/.gradle`). Residual: finding 1.
- **G5** Statements checked and true: the cache date 2026-11-21 04:50:15Z and 3,014 MB (API: 3,160,977,433 B); patrol merge `eecb4360f` 2026-11-21 10:38 IST = 05:08 UTC (18 minutes later); `cache: 'gradle'` at old line 752, setup-java at 744; 4 red jobs, all 429 on `ktor-bom-3.2.2.pom` (jobs 159987860853, 159923355937, 159742563234, 159717747666, the last failure at 08:05 UTC); trial table (197 lines, 0 lines; the "old" build has no io.ktor/ktor-bom file in its copy, the "new" one has them); cache store 51 copies / 5.95 GB now. No false statement found. Two imprecisions, not false: the plan says the trial was "two builds with the prefix gradle-try-", but only run 51756856457's build saved (its second build, 51757860782, matched exactly, so it did not); and the diagnose symptom window starts 16:02 UTC although the first red job started 21:23 UTC on 12-24. The OI-722 entry in open_issues.md still describes the older one-line fix (`cache-dependency-path`); it is the open issue's text, to be closed with the merge.

Not done: counted the 66 builds myself (took the plan's number; only the four red jobs checked); ran any test other than the two files; checked the first run on `main` (cannot be known before the merge: whether the save step packs a 2.6 GB copy without error, and the 10 GB store with the new ~3 GB copy); read the setup-java v6 source, relied on the logs of the trial and of run 51758752471 instead; ran break 10 (limit).
