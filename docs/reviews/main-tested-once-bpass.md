---
reviewed_at: 2026-12-24T14:49:24+05:30
staged_against: 0b89c47e219513231541864328e049c220ac6d8f
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [guard_without_its_mirror, function_exception_swallow, blast_radius_mismatch, test_green_for_wrong_reason, doc_vs_code, ci_semantics]
findings_count: 6
verdict: accepted
---

# Code Review — main-tested-once (pull request 640, head 0b89c47e2)

Summary: no P0 and no P1 found. I tried to build a wrong skip (main green, some test never ran on that content) through
the parents, the tree, the pull list, the check runs, the sweep legs, re-runs, cancelled attempts and the light checkout, and
could not. The rule (first parent of the merge is main's old tip AND is inside the branch head AND the trees are equal) is
sound for a main that only moves forward. What I found are test gaps in the guard and two places where the text or the
trust list does not match the code.

## Finding 1 — P2 — guard_without_its_mirror
- **file:line:** scripts/safe_pr_merge_lib.dart:285 (isCiConfigPath); scripts/ci_already_tested.dart, scripts/ci_already_tested_lib.dart (new)
- **claim:** the merge wrapper makes a pull request that edits CI configuration need `--allow-workflow-change`, because its green checks ran its OWN version of the judge. Its list is `.github/`, `scripts/ci/`, `supabase/local/`. The new decision rule lives in `scripts/ci_already_tested*.dart` and is built on `evaluateCheckRuns` / `sweepsWord` (`safe_pr_merge_lib.dart`, `land_pr_lib.dart`). A pull request that edits those files (for example makes the script print `core=true` without asking, or loosens the ancestor test) passes the wrapper without the flag, and the very push of its merge is judged by the edited script (main checks out M, the edited tree). Before this change a weakened judge could only affect a merge decision; now it can also remove the tests of the merge itself. Pull request 640 itself needed the flag only because it edits test.yml.
- **verification:** read `isCiConfigPath` (line 285-286) and `scripts/ci_already_tested.dart` line 20-21 imports; no test pins the paths of the decision script as CI config (grep `isCiConfigPath` in test/scripts/safe_pr_merge_lib_test.dart). I did not run a wrapper against such a pull request.
- **suggested-fix:** add `scripts/ci_already_tested`, `scripts/ci_already_tested_lib.dart`, and the two files whose functions it imports (`safe_pr_merge_lib.dart`, `land_pr_lib.dart`) to `isCiConfigPath` (or name them in a second list), with a test per path.
- **status:** fixed: the script and the two libraries it judges with are CI configuration for the merge wrapper; a test per path.

## Finding 2 — P2 — test_green_for_wrong_reason
- **file:line:** scripts/ci_already_tested.dart:51 (and test/scripts/ci_already_tested_test.dart, "the command" group)
- **claim:** the ancestor test is `exitCode == 0` and fails closed today, but nothing proves it. Mutant M14 (`exitCode != 1`, so exit 128 "object missing / not a commit" counts as "is an ancestor") leaves all 188 tests green. The fixtures only produce exit 0 and exit 1. This is the one guard whose wrong answer is "tested" in the second-worst way (main moved after the test), and in a treeless clone git can answer 128 for a parent it cannot read.
- **verification:** mutant M14, run: All tests passed.
- **suggested-fix:** one e2e case where the second parent is not in the repository (or `merge-base` fails with 128) expecting `no`; keep `== 0`.
- **status:** fixed: a `git` that answers 128 to the ancestor question gives `no`; the mutant is red.

## Finding 3 — P3 — test_green_for_wrong_reason
- **file:line:** scripts/ci_already_tested.dart:77; .github/workflows/test.yml:43, 45-49
- **claim:** three properties the plan states are not pinned by any test: (a) the default 60 second limit (mutant M15, default 6000000 ms, green: tests always pass `--limit-ms`); (b) the job's `timeout-minutes: 5` (mutant M25, 50, green); (c) the token rights: removing `checks: read` (mutant M24) stays green, the test only asserts "no write". With a right missing the job still ends green (the script prints `false` twice, `continue-on-error`), so the feature would be silently dead on main and nobody would see it except in the run summary. (a) and (b) can turn a bounded one-minute delay of every test job into an unbounded one.
- **verification:** mutants M15, M24, M25 each left all tests green.
- **suggested-fix:** pin the default limit (a source-grep of the literal is enough), pin `timeout-minutes: 5`, pin the exact permission set `{contents, actions, checks, pull-requests}: read`.
- **status:** fixed: the limit, the job's five minutes and the four rights are pinned; the three mutants are red.

## Finding 4 — P3 — doc_vs_code
- **file:line:** CLAUDE.md:164 (section 4.4 rule 20); docs/plans/main-tested-once.md section 3 item 5
- **claim:** the plan lists "CLAUDE.md section 0 (CI bullet) and section 4.4 rule 20" as texts that would become false; the diff changes only the section 0 bullet. Rule 20 still says the blocking gate is "CI on `main`" and "Failing tests on `main` are P0" without saying that a merge's unit tests may now have run on its pull request only. Not false, but the plan's own list is not done.
- **verification:** `git diff origin/main...HEAD -- CLAUDE.md` shows one line changed.
- **suggested-fix:** one clause in rule 20, or strike rule 20 from the plan's list with the reason.
- **status:** fixed: rule 20 names the exception and points at §0.

## Finding 5 — P3 — guard_without_its_mirror
- **file:line:** scripts/land_pr_lib.dart:284-291 vs scripts/safe_pr_merge_lib.dart:226-236
- **claim:** `sweepLegJobIds` takes the highest check-run id per leg including CANCELLED attempts, while `evaluateCheckRuns` (the "green" the rule trusts) ignores cancelled attempts and uses the latest non-cancelled one. The two can name different attempts of one leg. I could not make this give a wrong `sweeps=true`: a cancelled attempt's test step reads as not `success`, which gives `unknown` or `skipped` (sweeps run on main). So it errs to "run", but the two are not the same definition of "the latest", which the plan claims ("no second definition of green"). With the default `filter=latest` of the check-runs API a cancelled newest attempt hides the older one anyway, which makes evaluateCheckRuns refuse.
- **verification:** read both functions; no test builds a leg with a cancelled newer attempt.
- **suggested-fix:** a test with a cancelled newer attempt of one leg expecting `sweeps=false`; or document the direction in the lib comment.
- **status:** accepted: the two readings can only differ after a cancelled attempt, and then the sweeps run once more. No wrong skip is possible, as the finding says.

## Finding 6 — P3 — blast_radius_mismatch
- **file:line:** .github/workflows/test.yml:56-60, 62-66 (Already tested?)
- **claim:** every unit-test shard now waits for this job (`needs: already-tested`) on every push to main: checkout of the whole history, Flutter set-up (cache miss on a fresh runner is minutes) and up to 60 s of script, 5 minutes at most. When it is slow or fails, the cost is the delay of the matrices, never a wrong skip; the plan states "about a minute". If the Flutter cache is cold the delay can be the full 5 minutes before the tests start, and the only visible sign is the job's duration. Verified separately: the light checkout is fine (below). A `dart-lang/setup-dart` or the already-cached SDK of the matrices would not need a Flutter download for a script that imports no Flutter.
- **verification:** run of the script in a real clone (see below): 5.4 s for the script itself.
- **suggested-fix:** none required; consider lowering the job timeout to 3 minutes, or reading the first merges' durations after landing (the plan already says to read them).
- **status:** accepted, and measured at landing: the first real durations are read on this pull request's own merge (plan section 6).

## What I verified (no finding)
- Light checkout reproduced with a real clone: `git clone --filter=tree:0 --no-checkout`, `sparse-checkout set scripts`, full history, PR branch scripts, no `pub get`. `dart scripts/ci_already_tested.dart` with GITHUB_REPOSITORY, GITHUB_SHA, PUSH_BEFORE set by hand, read-only `gh`, on real merges: b9ad79774 (pull request 636, before c1694cb27) answered `core=true sweeps=false` ("sweeps: skipped (out of scope)") in 5.4 s; c1694cb27 with a wrong before answered `false`/`false` ("more than one commit was pushed"). All imports resolve (only `dart:` and relative scripts). `git rev-parse X^{tree}` DOES lazy-fetch a missing tree from the promisor remote (with lazy fetch disabled it fails), so the step needs the checkout's persisted credentials and network; both are present in the job, and a failure only produces `false`.
- Real GitHub shapes: `commits/{M}/pulls` for M = b9ad79774 returns exactly one pull request (636) with merged_at, merge_commit_sha = M, base main, head sha = second parent, head repo = this repository; `commits/{P2}/check-runs` returned 17 runs (core, sweeps, gate, others), total_count equal.
- Branch protection has no required checks, strict true (the wrapper is the only control, unchanged).
- Shell step under bash -e: the output is exactly one of three strings; a failing or absent dart gives `false`. Pins: ran under sh and bash by the shape test.
- `needs` / `if` / `continue-on-error`: matches the plan's recorded run; shape-test pins verified by mutants.
- Pins in ci_unit_test_matrix_shape_test.dart: each changed pin was UPDATED to the exact new text, none loosened (diff read line by line). The new "no job but ... depends on it" test and the step behaviour test run.
- Text checks: hooks.md, CLAUDE.md section 0, build-apk.md (and the .opencode mirror) say what the code does (core and gate skipped, sweeps skipped only when every leg ran, everything else always, the variable). reconcile_ci.dart and Gate 3.5 read the run conclusion, which is `success` with skipped jobs.

## Mutants (own clone of the head, tests: ci_already_tested_test, ci_unit_test_matrix_shape_test, safe_pr_merge_lib_test, 188 tests; TZ=Asia/Kolkata)
| # | Mutant | Tests reddened |
|---|---|---|
| M1 | lib: drop the `before != parents.first` check | 2 |
| M2 | lib: drop the tree equality | 3 |
| M3 | lib: drop the fork check | 2 |
| M4 | lib: ignore `green.ok` | 2 |
| M5 | lib: sweeps true without `allSweepLegsPresent` | 1 |
| M6 | workflow: sweep-test reads the `core` output | 2 |
| M7 | workflow: gate loses the already-tested condition | 3 |
| M8 | script: check runs of the first parent, not the second | 1 |
| M9 | script: drop the content problem return | 2 |
| M10 | workflow: drop `continue-on-error` | 1 |
| M11 | workflow: shell step uses grep instead of the exact answer | 2 |
| M12 | safe_pr_merge_lib: drop `Already tested?` from skippedOkJobs | 1 |
| M13 | script: drop the second ask when the list is empty | 1 |
| M14 | script: `--is-ancestor` exit != 1 counts as ancestor | 0 (Finding 2) |
| M15 | script: default limit 6000000 ms | 0 (Finding 3) |
| M16 | lib: drop `merge_commit_sha` comparison | 1 |
| M17 | lib: drop base ref check | 1 |
| M18 | lib: drop head sha check | 1 |
| M19 | safe_pr_merge_lib: drop total_count check | 2 |
| M20 | workflow: job also runs on pull requests (event condition removed) | 1 |
| M21 | lib: drop the merged_at check | 1 |
| M23 | land_pr_lib sweepsWord: accept any non-null step conclusion | 0 (equivalent: only a non-success set can reach "skipped", and `evaluateCheckRuns` has already refused a failed leg) |
| M24 | workflow: remove `checks: read` | 0 (Finding 3) |
| M25 | workflow: job timeout 50 | 0 (Finding 3) |

## What I did NOT check
- No real workflow run: no push, no start of a run. The behaviour of GitHub with a failed or timed-out `continue-on-error` job's outputs after a later post-step failure is taken from the plan's recorded run only.
- Whether `actions/checkout@v7` with `filter`, `fetch-depth: 0` and `sparse-checkout` together behave as my manual clone does (I used plain git commands, not the action).
- Tests that read git history, the merge commit or `origin/main` and so could differ between a pull request's merge ref and main (not run here; tree equality is the only equality shown).
- The cost side (minutes saved) and the first real merges after landing.
- Force pushes, branch protection changes and two merges within seconds were reasoned from the code (first parent must equal the push's `before`; a cancelled pending run never judges), not exercised on GitHub.
- The full suite and the other jobs of test.yml.
- Memory, skills, and other documents not in the diff.

## Founder triage notes
Triaged by the session that owns the branch, 2026-12-24: four fixed, two accepted with their reason.

## Tuning entry
- **2026-12-24** - blast-radius platform - 6 findings (0 P0, 0 P1, 2 P2, 4 P3); 0 false_alarm; tuning: none (a guard whose wrong answer is "tested" needs a mutant for every non-zero git exit, not only 0 and 1).
