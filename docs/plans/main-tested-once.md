# Plan: a push to `main` does not test again what its pull request already tested

Branch / worktree `main-tested-once`. Founder decision 2026-12-24 (chat): change 3 of the CI offload list; changes 1 and 2 are
`docs/plans/push-sweep-open-pr.md` and `docs/plans/remote-tests.md`. Blast radius **platform** (`.github/workflows/test.yml`). Execution mode (§4.12.7):
**inline**. Type `perf(ci)`.

## 1. Measured

| | |
|---|---|
| Last 80 merges on `main`, up to `c1694cb27` | on 77 the first parent is an ancestor of the pull request's head, the merge commit's tree EQUALS the head's tree, and a pull request run of `test.yml` on that head was green. `land_pr.sh` syncs before it merges, so this is the normal case |
| One `main` run (`c1694cb27`) | 91 job minutes, 15 minutes wall clock. Core shards 47, sweeps 32, build check 4, Supabase 2.5, Deno 2, analyze 2, audit gates 1.5, plan-review record 1 |
| Share of `main` runs in all CI minutes | 29% over the last month |

What it buys while the repository is public: free runners, at most 20 jobs at once for the account, are shared by three sessions, and a `main` answer in
minutes. When it is private: about 57 to 88 of 91 minutes per merge.

## 2. The rule

A push to `main` counts as **tested** when ALL of these hold; anything else, any error and any unreadable answer means "test everything", as today.

1. The event is `push` on `refs/heads/main`, the pushed commit M has exactly two parents, and `github.event.before` is its first parent P1 (a push of several commits is not judged).
2. P1 is an ancestor of the second parent P2, and `M^{tree}` equals `P2^{tree}`.
3. GitHub lists exactly one merged pull request for M (`GET repos/{r}/commits/{M}/pulls`; asked again once after 10 seconds when empty) with `merge_commit_sha` = M, `base.ref` = `main`, `head.sha` = P2 and this repository as its head repository.
4. The checks on P2 are green by the SAME function that allowed the merge: `evaluateCheckRuns` of `safe_pr_merge_lib.dart` over `commits/{P2}/check-runs`. No second definition of green. That the CORE ran follows from the required check `Unit Tests`: its job demands `success` of both matrices.

**Why 2 proves it.** A pull request run tests the merge of the base tip B at that moment with P2. `main` only moves forward (force pushes are off, merge commits only: read from GitHub 2026-12-24), so B is P1 or an ancestor of P1, hence an ancestor of P2,
so merging B into P2 changes nothing: the tested tree is P2's tree, which is M's tree. Nothing about time or about which run came last is needed. Known hole, accepted: a pull request moved to `main` from another base after its run, whose old green checks then answer for P2; `test.yml` answers
only `main` and `develop`, no `develop` branch exists, and rule 2 still demands that P2 holds the latest `main`.

**The sweeps** (`sweep-test`) have a scope step on a pull request, so a green run may have skipped them. They count as tested only when the core does AND every sweep leg of P2 (all n of the N its name `n/N` states, none missing) has its test step `success`, read as `land_pr` prints its
`sweeps:` line. Otherwise they run on `main`, as today; that keeps `main` the backstop for a scope miss. `sweeps=true` with `core=false` cannot be returned.

## 3. What is built

1. `scripts/ci_already_tested_lib.dart` (pure): `decideTested(...)` over the parents, the trees, the ancestor answer, the pull list, the check runs and the sweep step conclusions; returns `core` and `sweeps` with a reason.
2. `scripts/ci_already_tested.dart`: git + `gh api` (`GH_TOKEN: ${{ github.token }}`); prints exactly two lines `core=true|false`, `sweeps=true|false`, the reason on stderr and in the job summary on EVERY path; always exits 0;
   one 60 second limit for everything. Started with plain `dart` (no build-hooks line).
3. `test.yml`: a new job `already-tested` (`Already tested?`): `if: github.event_name == 'push' && github.ref == 'refs/heads/main'`, `continue-on-error: true` (its own failure must not make `main` red), permissions `contents`, `actions`, `checks` and `pull-requests: read`, 5 minutes,
   checkout of `scripts/` only with the whole commit graph but no old files (`fetch-depth: 0`, `filter: tree:0`, sparse), the pinned Flutter for its Dart (the runner has none), no `pub get`. The variable reaches the script through `env:`.
   The step reads the script's output into a shell variable and answers from the WHOLE text: exactly `core=true` + `sweeps=true`, or exactly `core=true` + `sweeps=false`; anything else is `false` twice; both outputs are written once, by the last command.
   - `unit-test`: `needs: already-tested`, `if: ${{ !cancelled() && needs.already-tested.outputs.core != 'true' }}`; `sweep-test` the same with `sweeps`.
   - `unit-tests-gate`: `needs` gains `already-tested`, its `if:` gains `&& needs.already-tested.outputs.core != 'true'`; its script is not touched. With the core skipped, a red sweep leg still makes the run red by itself, and no reader on `main` asks for this job by name.
   - **Everything else runs on `main` as today**: `analyze`, `audit-gates`, `plan-review-record`, `supabase-tests`, `deno-edge-functions`, `build-check`. The first review showed why: two of them are pinned to carry no condition, and the Deno and Gradle caches
     that every pull request reads are written only by `main`. They are 12 of the 91 minutes.
   On a pull request `already-tested` is skipped at once and its outputs are empty, so every job runs as today; `!cancelled()` is what lets a job run after a skipped or failed `needs`.
4. A repository variable `CI_ALWAYS_TEST_MAIN` = `1` turns the rule off without a commit.
5. Texts that would become false: CLAUDE.md §0 (CI bullet) and §4.4 rule 20, `docs/architecture/hooks.md` (matrices and gate), `.claude/commands/build-apk.md` with its `.opencode` mirror
   (Gate 3.5, `--from-green`: "CI ran these on this content", by the pull request). The line in `safe_pr_merge_lib.dart` about a pull request BEHIND its base ("Main CI re-runs in full") stays true: rule 2 fails there.

Gain per merge: 47 of 91 minutes when the sweeps were out of scope, 79 when they ran; the answer on `main` comes in about 5 minutes and not 15. Cost: when the rule says no (3 of 80), the matrices start about a minute later.

## 4. What must not change

- `safe_pr_merge.sh` judges P2, never M. The new check appears there as `skipped`; it joins `skippedOkJobs`, the list of push-only jobs, as the MIRROR test (`safe_pr_merge_lib_test.dart`) asks of every new job.
- A run with skipped jobs ends `success`, which is what `reconcile_ci.dart`, Gate 3.5 and `--from-green` read (every pull request run shows it today with its skipped plan-review record).
- Accepted loss: `main` no longer repeats the Dart tests hours after the pull request, so a test that rots with the clock shows on the next pull request instead. Several run every day; no nightly run is added.
- Not adopted from the review: writing the tested tree into the pull request run and comparing it. Rule 2 derives the same from git alone, and one more step on every pull request is one more thing to break.

## 5. Tests

`ci_already_tested_lib_test.dart` (each condition broken alone gives `false`; a fork, a red, running or cancelled check, no required check, two pulls, a squash, a commit pushed by hand, several commits in one push, one sweep leg skipped or missing, sweeps never without
core); `ci_already_tested_e2e_test.dart` (real git, stub `gh`: garbage, a hang, exit 1, no gh, the empty first answer, the variable); `ci_unit_test_matrix_shape_test`, whose pins change to the exact new text and are not loosened: for each of the two matrix jobs its expression set, its list of `if:` lines (exactly the new one; for
the sweeps also the scope condition) and the test "nothing can turn a red shard green" (the only condition allowed is an output of `already-tested` compared `!= 'true'`); for the gate its `needs`, `if` and expression set; new: the whole new job (expression set, permissions, `continue-on-error`,
the event condition), its shell step RUN under sh and bash with a stub `dart` (both lines, one, none, garbage, a stray line, a failing dart), and that the six other jobs name `already-tested` nowhere; the MIRROR test of `safe_pr_merge_lib_test`.
Untouched and green: `ci_lockfile_enforced_test`, `ci_integration_job_on_pr_test`, `ci_workflow_concurrency_test`, `ci_local_indexes_steps_test`. Each condition mutated once, with `remote_mutants.sh`: its first real use.

## 6. Landing

First, GitHub's own behaviour is shown, not assumed: a throwaway workflow on this pull request (removed before the merge) with the same `needs`, `if`, `continue-on-error` and outputs, in four cases: the first job skipped, saying true, saying false, and failing.
`.github/` change: `--allow-workflow-change`. The merge of this pull request is the first push judged by the rule: read its `main` run by hand (which jobs were skipped, conclusion `success`, summary line), then the next two merges.
Way back: the variable, then a revert.

Shown on GitHub, run 51548244915 of the throwaway workflow (pull request 640), conclusion `success`:

| The first job | Test legs | Gate |
|---|---|---|
| skipped (a pull request) | both ran | ran, green |
| said `core=true` | skipped | skipped |
| said `core=false` | both ran | ran, green |
| failed, with `continue-on-error` | both ran | ran, green |

## 7. Review log

Round 1 (2026-12-24): 0 P0, 2 P1 (tests that pin `analyze` and `supabase-tests` without conditions; sweeps without core turns the gate red), 5 P2 (cold caches, the new job turning `main` red, texts, drift, the proof), P3s. All adopted
except the tree annotation (section 4); its proposal to reuse `evaluateCheckRuns` replaced the run lookup.
Round 2 (2026-12-24): rule found sound; 2 P1 (the pins of the shape test not listed, how the two lines become outputs), 6 P2 (leg count, the MIRROR list, what proves the core, old checks of another base, the delay), P3s. All adopted; GitHub's semantics, which it could not quote,
are shown by the throwaway workflow of section 6.

## 8. Mutations

29 on the final code, run on GitHub 2026-12-24 (`sh scripts/remote_mutants.sh`, its first real use; run 51560632414): `result: all-caught`, 16 minutes, nothing on the VPS.
Two in the workflow (the job's minutes, one right removed) were run here: one test red each. The code review's 24 are in its own file.
