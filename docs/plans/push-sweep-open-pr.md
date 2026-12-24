# Plan: the pre-push contract sweep is skipped when the pushed branch has an open pull request

Branch / worktree `push-sweep-pr`. Founder decision 2026-12-24 (chat): stay public, move work to GitHub's machines, and
"skip the local test re-run before a push when a pull request is open; branches without a pull request keep it".
Blast radius **platform** (`scripts/pre-push.sh`, `CLAUDE.md`). Execution mode (CLAUDE.md §4.12.7): **inline**, one worktree.
Type `perf(process)`, not a bug fix, so no diagnose doc.

## 1. Problem, measured

- `scripts/pre-push.sh:151` runs `contract_sweep.dart --warn-only || true` on every push. Its result can never block a push.
- It selects from `origin/main...HEAD`, so every push of a branch re-runs the whole branch's selection. Dry run on
  2026-12-24, branch `as6-coach-reads-log`: 114 changed files, **584** test files. Recorded run times on the 4-core VPS:
  39 min (206 files, 2026-11-16), 47 min (PR 624) and 72 min (PR 628, three sweeps at once).
- CI runs every one of those files on an open pull request (`test.yml` `unit-test` and `sweep-test`; median 13.6 min over
  93 green PR runs, 2026-12-21..24). Exception: a `test/plan_generator/` file whose inputs the diff does not touch is
  skipped by CI on the PR and runs on the push to `main`. Replayed over the last 60 merges on `main` (both real scripts,
  2026-12-24): CI skipped the sweeps on 12, and on **1** of those (`352a1fde2`) the local sweep would have selected one such
  file (`edit_profile_regen_test.dart`, by name only). Accepted: the local result only warned, `main` runs everything, and a
  red there is a scope miss fixed in `ci_sweep_scope_lib.dart` (CLAUDE.md §4.4 rule 20).
- What is lost, in full: a branch with an open pull request gets no local test run at all, only analyze. The skip rests on
  the pull request existing, not on a CI run having started, so an Actions outage also skips; the merge wrapper catches it.
- `safe_pr_merge.sh` refuses a merge unless the required jobs are green on the head SHA, so nothing lands untested.
- Looked for, not found: a recorded case where the sweep caught something CI did not (closure ledgers, both OI boards; not
  every old push log). Two recorded catches would also have been caught by CI
  (`docs/audit/2026-12-02-hermes-l4d1-coach-signals.md:50`, `docs/audit/2026-12-03_custom_food_values.closure.yaml:50-54`); two
  recorded reds were harness noise (`lock-resolve-3414.closure.yaml:31`, `oi520-enforce-lockfile.closure.yaml:27`).

## 2. Change

1. **`scripts/pre-push.sh`**: move the existing `push_class()` definition and `PUSH_CLASS=` up, unchanged, to directly
   after the unconditional analyze. Add `PUSHED_BRANCHES`: when `PUSH_CLASS` is `BRANCH_ONLY`, the hook's first argument (the
   remote's name) is `origin` and `PRE_PUSH_FULL` is not `1`, the names (third field without
   `refs/heads/`) of the updated, non-deleted refs, separated by one space (a ref name cannot contain a space); otherwise
   empty. The sweep line gains `--pushed-branches "$PUSHED_BRANCHES"`. Analyze stays first and unconditional; the
   `--warn-only || true` tokens stay.
2. **`scripts/contract_sweep.dart`**: after the two existing env guards, when `--pushed-branches` is non-empty and
   `CONTRACT_SWEEP_ALWAYS` is not `1`, ask for each branch
   `gh pr list --head=<b> --state=open --limit=20 --json=number,baseRefName,isCrossRepository`. `main` becomes `async`.
   - **No shell**: `Process.start` with `runInShell: false`, so a branch name is one argument whatever it contains. A shell is
     used only when `--gh-bin` names a `.bat` (the Windows test stub).
   - **One deadline of 20 s for all branches together** (`--gh-timeout-ms` for tests). At the deadline the child gets
     `SIGKILL` and the runner goes on WITHOUT waiting for its output to close (a grandchild may hold the pipe); `exit()` ends it.
   - Child environment: the parent's, taken from the existing `Platform.environment` alias in `main` (the manifest test pins
     two such reads in this file), minus `GIT_*`, plus `GH_PROMPT_DISABLED=1`. Not `_spawnEnv()`, which carries the flutter
     zone and the nested flag.
   - `--dry-run` never asks gh: it always shows the selection.
3. **`scripts/contract_sweep_lib.dart`**: the decision is a pure function over `branch -> gh stdout or null`:
   **skip only when every pushed branch has at least one open PR that is not from a fork and whose base is `main` or
   `develop`** (the two bases `test.yml` runs for). A null (gh missing, not signed in, offline, timeout, non-zero exit),
   unparseable output, an empty map or one branch without such a PR means: run the sweep as today, and print why.
4. Skipping prints one line naming the PR number(s) and that CI is the check; exit 0.

What does NOT change: a push to `main`/`develop`, a tag, a mixed or malformed push, a delete, the selection arms, the
fallback, the full-suite rule (a delete-only push now starts no sweep, both rounds' F6), `CONTRACT_SWEEP_SKIP`, `CONTRACT_SWEEP_NESTED`. A push to another remote, or to a URL, keeps the
sweep: it does not update the pull request.

**First push of a branch** (no PR can exist yet): the sweep still runs. The rule text says how to make it cheap without
an exception: push the plan or first docs commit and open the PR then; prose under `docs/plans/` selects no test
(`isDocLike`), so that push runs nothing and every later push is covered.

**A PR with a merge conflict** gets no CI run on GitHub. The sweep is still skipped: the branch must be synced before it
can merge, and the merge wrapper wants green on the head SHA. The skip line says so.

Kill switch: `CONTRACT_SWEEP_ALWAYS=1` restores the old behaviour for a push.

## 3. Not in scope, with reason

- Serialising the remaining sweeps with the suite lock: after this change only PR-less branches sweep.
- The hard-fail flip of OI-220: its entry is updated to say it now concerns PR-less branch pushes and `main` pushes only.
- Running chosen tests on GitHub on demand: change 2 of the founder's list, its own plan and branch.

## 4. Tests (each new guard is mutated once, CLAUDE.md §4.4 rule 21)

- `contract_sweep_lib_test.dart`: decision table: one PR to main; to develop; to another base; fork only; fork plus own;
  two branches with one missing; null; not JSON; JSON of the wrong shape; empty list; empty map.
- `contract_sweep_e2e_test.dart` (real runner, stub `flutter` + stub `gh`): skip spawns no flutter; no PR runs it; gh
  exit 1 runs it; a gh whose grandchild keeps the pipe open past the limit runs it, with the wall time asserted near the
  limit; a branch named `x;touch${IFS}pwned` creates no file and arrives as one argument; `CONTRACT_SWEEP_ALWAYS=1` and
  `--dry-run` do not call gh; no `--pushed-branches` never calls gh. The gh stub is spawned by the runner, so no new raw
  `Process` call appears in `test/`.
- `pre_push_branch_push_skip_e2e_test.dart` (real hook; its stub `dart` starts to record its arguments, and the test reads
  the `contract_sweep.dart` line only): the argument for one branch, two branches, main, a tag, main mixed with a branch, a
  delete, a delete plus an update, empty stdin, another remote, a URL, `PRE_PUSH_FULL=1`.
- `contract_sweep_wired_test.dart`: the live line carries `--pushed-branches`.
- `spawn_env_manifest_test.dart`: `CONTRACT_SWEEP_ALWAYS` classified as stripped.

## 5. Docs

`CLAUDE.md` §0 pre-push bullet (one clause); `docs/architecture/hooks.md` pre-push bullet and sweep row (its test and mutant
counts too); the header of `pre-push.sh`, of the runner and of `contract_sweep_wired_test.dart`; OI-220 on the board; memory `feedback_contract_sweep_skip_on_review_pushes`.

## 6. Rollout

The installed hooks are copies shared by every worktree. After the merge: `sh scripts/setup-hooks.sh` from the primary
worktree. A worktree whose `contract_sweep.dart` predates this change ignores the unknown argument (`_arg` looks up by
name), so an old branch keeps today's behaviour until it syncs with main.

Success: a push of a branch with an open PR spends no time in the sweep; read from the first three pushes after the
install. Abort: any push to `main`/`develop` that skips the sweep, or a skip without an open PR.

## 7. Review log

Round 1 (context-blind, 2026-12-24): 0 P0, 2 P1 in one finding (F1: the limit could hang on a grandchild; a shell saw the
branch name), 3 P2 (F2 remote ignored, F3 environment alias count, F4 plan-generator files), 2 P3. All adopted; F4 answered by
the replay in section 1.

Round 2 (context-blind, on the revised text, mechanisms proved by probe): 0 P0, 0 P1, 2 P2 (the manifest scan reads an indexed
write as a read; the hook's first argument must be read at top level), 4 P3; **converged**. All adopted, F6 included.

## 8. Mutations

20 on the final code, run 2026-12-24. 19 turned a named test red. One
survived, "gh started in a shell": on Linux Dart quotes the arguments, so nothing observable changes; it is now pinned by
source in `contract_sweep_wired_test.dart`. The code review ran 14 of its own; three survived (the environment and the page size of
the `gh` call) and are now held by the e2e, which also holds the `--repo` its first finding led to. Measured on the real GitHub: a branch with an open pull request skips in 1.3 s.
