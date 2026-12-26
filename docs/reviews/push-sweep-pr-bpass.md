---
reviewed_at: 2026-12-24T13:35:34+05:30
staged_against: 97e9d76dcc99c9fc8ceb9adbeeb2102ec223f7c7
blast_radius: platform
reviewer: claude-sonnet-via-skill
lens_set: [writer_reader_drift, function_exception_swallow, blast_radius_mismatch, secrets_in_tree, unawaited_no_error_sink, guard_without_its_mirror, doc_code_drift, test_discrimination]
findings_count: 5
verdict: accepted
---

# Code Review (B-pass) — push-sweep-pr (pull request 636)

Diff reviewed: `git diff origin/main...HEAD` at 97e9d76dc (13 files). Fresh clone of the branch, `TZ=Asia/Kolkata`, targeted
tests only. Result in one line: no P0, P1 or P2 found. I could not make the skip fire wrongly through any of the paths
the brief listed; the five findings below are P3 (a latent edge, three protections no test pins, stale prose).

Checked and found sound (so the reader knows the ground covered):
- Wrong-skip routes, each traced in code and, where cheap, run: fork PR with the same branch name (`isCrossRepository`
  must be exactly `false`, absent counts as fork); closed or merged PR (`--state=open`); draft PR (not excluded, and
  `test.yml` has no draft condition, so CI does run on a draft: consistent); PR into another base (only `main`/`develop`,
  which are exactly `test.yml`'s `pull_request.branches`); several refs (every branch must pass, one `null` or
  one empty list runs); other remote or URL or no argument (`PUSH_REMOTE` must equal `origin`; empty runs); tag, delete
  mixed, `main`/`develop` (class is OTHER or the delete line is filtered, `PUSHED_BRANCHES` empty); force push (same ref
  list); `PRE_PUSH_FULL=1` (empty list); gh missing, non-zero, empty, non-JSON, wrong shape, `null`, `[7]`, `{}` (all run);
  more than 20 PRs (cannot find own, runs).
- Real GitHub, from my clone with its origin pointed at the project URL: `--pushed-branches=push-sweep-pr` skips in 1.4 s and
  names `#636`; adding a branch with no PR runs the sweep; `--gh-timeout-ms 1` runs it.
- The installed hook is a plain copy of `pre-push.sh` (`setup-hooks.sh:263`), so `$1` is forwarded by git unchanged.
- awk in the hook uses only `NF`, `~`, `sub`, concatenation with a parenthesised ternary: POSIX awk and gawk both take it.
  `$1` is read at top level, not in a function. `${1:-}` is safe under `set -u`.
- stdin: `PUSH_REFS=$(cat)` is read once, before analyze; the runner closes gh's stdin and never reads the hook's.
- `main` is `async`; `exit(0)` after `stdout.writeln` printed in the real run above; the killed-child path does not await the
  pipe; the `catchError` handlers sit on every detached future.
- Related tests I ran besides the five of this change: `hook_gate_placement_test`, `blast_radius_content_rule_wired_all_scripts_test`,
  `pre_push_blast_radius_failsafe_test`, `pre_push_analyze_always_e2e_test`, `pre_push_matches_ci_invocation_test`,
  `blast_radius_stdin_usage_lib_test`, `suite_lock_e2e_test`, `hooks_dart_run_retry_e2e_test`: 101 tests, all green after
  `push_class` moved above the sweep.

## Finding 1 — P3 — guard_without_its_mirror
- **file:line:** scripts/contract_sweep.dart:87-100 (the `gh` argument list and `ghEnv`)
- **claim:** the lookup asks "does the repository gh resolves have an open PR with this head name", not "does the repository this push goes to". The two differ when `GH_REPO` / `GH_HOST` is set in the pusher's environment (the parent environment is passed through whole), or when gh's own remote precedence (`upstream` before `origin`) picks another remote than the one named `origin`. The unsafe direction needs a SAME-repo (`isCrossRepository == false`) open PR with the same branch name in the other repository, so it is very unlikely; the likely outcomes are an error or an empty list, which run the sweep. Not a defect today, a latent edge.
- **verification:** read the argument list: no `--repo`. Not reproduced with a wrong-repo skip (no second repository to hand).
- **suggested-fix:** pass `--repo <owner/name>` parsed from the pushed URL (the hook's second argument) or drop `GH_REPO` / `GH_HOST` from `ghEnv`; if neither is wanted, state the assumption in hooks.md.
- **status:** fixed: gh is told the repository `origin` pushes to (`--repo`, from `git remote get-url --push origin`); without such a remote gh is not asked and the sweep runs. Two e2e tests; both mutants red.

## Finding 2 — P3 — test_discrimination
- **file:line:** scripts/contract_sweep.dart:83-84 (`GIT_` removal, `GH_PROMPT_DISABLED`), :91 (`--limit=20`)
- **claim:** three protections the plan describes have no test that reddens when they go. Mutants M6 (the `GIT_*` removal deleted), M9 (`GH_PROMPT_DISABLED=1` deleted) and M7 (`--limit=20` to `--limit=1`) all left the five-file set fully green. `--limit=1` is the interesting one: with a fork PR listed first, the own PR would fall outside the page and the sweep would run (safe direction), but nothing proves the number. The e2e stub gh records its argv and could assert the env and the limit.
- **verification:** mutants M6, M7, M9 below, `grep -c` confirmed each one applied (one line changed), 0 tests reddened in 60 (mutant run) each.
- **suggested-fix:** extend the gh stub in `contract_sweep_e2e_test.dart` to also log `GIT_DIR` (set it in the child env) and `GH_PROMPT_DISABLED`, and assert `--limit=20` in the argv check next to `--state=open`.
- **status:** fixed: the e2e holds `--limit=20`, the empty `GIT_DIR` and `GH_PROMPT_DISABLED=1`; the three surviving mutants are red now.

## Finding 3 — P3 — doc_code_drift
- **file:line:** docs/architecture/hooks.md (the sweep row at the end of the §7 table; the new sentence "`contract_sweep_e2e_test.dart` (7 ...)" plus "the e2e (6)")
- **claim:** the row says `contract_sweep_e2e_test.dart (7` and adds 6 for the new group, i.e. 13; the file has 16 `test(` calls (10 on `origin/main`, so the old figure was already stale, and 6 were added). `contract_sweep_lib_test` (10 plus 4 = 14 on disk) and `contract_sweep_wired_test` (3) match. Plan section 5 also promises the header of `pre-push.sh` is updated; the header comment block (lines 1-30) still says nothing of the skip (only the comment above the sweep line changed).
- **verification:** `grep -cE "^\s*test\(" <file>` on each file and on `git show origin/main:<file>`: lib 10 to 14, e2e 10 to 16, wired 2 to 3, branch-push e2e 25 on disk.
- **suggested-fix:** write 16 (or drop the totals and keep only the added counts); add one line to the `pre-push.sh` header or drop that item from plan section 5.
- **status:** fixed: hooks.md names the files without totals; the `pre-push.sh` header says when the sweep is skipped.

## Finding 4 — P3 — doc_code_drift
- **file:line:** CLAUDE.md:40 (pre-push bullet) and docs/audit/open_issues.md:3125 (OI-220 note)
- **claim:** CLAUDE.md says the sweep is "skipped when every pushed branch has an open PR". The code skips only for a push to the remote named `origin`, a non-fork PR, a base of `main` or `develop`, and a gh answer within 20 s. hooks.md says this exactly; the root file, which loads every session, drops it, so a reader may expect a skip for a PR into another base or a push to another remote. The OI-220 note lists "a branch without one, `main`/`develop` pushes and tags only" and leaves out other remotes, PRs into other bases, fork-only PRs, gh trouble and `PRE_PUSH_FULL=1`.
- **verification:** compared both sentences with `decidePushSweep` and the `PUSHED_BRANCHES` condition in `pre-push.sh`.
- **suggested-fix:** add "into main/develop, pushed to origin" to the CLAUDE.md clause and "or any case the runner cannot prove" to the OI-220 note. Wording only.
- **status:** fixed: CLAUDE.md names `origin` and the two bases; the OI-220 note points at the full list in hooks.md.

## Finding 5 — P3 — guard_without_its_mirror
- **file:line:** scripts/contract_sweep.dart:125-135 (the skip branch)
- **claim:** the mirror of "an open PR exists" is "a CI run on this head exists", and nothing local checks it: a conflicted PR (documented), an Actions outage, or a PR whose workflow run was cancelled by a later push (`cancel-in-progress` is on for PRs) leaves the pushed head with no local run and no finished CI run. The plan states this and names `safe_pr_merge.sh` (green on the head SHA, fail-closed) as the stop, so this is an accepted residual, listed so the founder reads it as such. I did not test `safe_pr_merge.sh` itself.
- **verification:** `.github/workflows/test.yml` triggers (`pull_request` to `main`/`develop`, default activity types, no draft or path filter) and concurrency block read in full.
- **suggested-fix:** none required; optionally have the skip line print the PR URL so a conflicted PR is visible at once.
- **status:** accepted residual, as the plan states: `safe_pr_merge.sh` refuses a head without a finished green run.

## Mutants run (my own; the plan's section 8 names no per-mutant list, only "gh in a shell")

Four test files per run (lib 14, runner e2e 16, hook e2e 25, wired 3 = 58 `test(` calls, 60 run). Counts are reds out of 60. The unmutated five-file run (those four plus `spawn_env_manifest_test`) was 90 green.

| # | Mutant | Reds |
|---|---|---|
| M1 | lib: drop the `isCrossRepository == false` condition | 1 |
| M2 | lib: drop the `ciPullRequestBases.contains(baseRefName)` condition | 1 |
| M3 | lib: a branch without a qualifying PR does `continue` instead of returning run | 5 |
| M4 | runner: accept gh output whatever its exit code | 1 |
| M5 | runner: `CONTRACT_SWEEP_ALWAYS` no longer consulted | 1 |
| M6 | runner: `GIT_*` variables no longer removed from gh's environment | 0 (survived) |
| M7 | runner: `--limit=20` to `--limit=1` | 0 (survived) |
| M8 | runner: `--state=open` to `--state=all` | 1 |
| M9 | runner: `GH_PROMPT_DISABLED=1` removed | 0 (survived) |
| M10 | runner: the 20 s limit per branch instead of one for all | 1 |
| M11 | hook: remote name `origin` no longer required | 1 |
| M12 | hook: deleted branches also handed over | 1 |
| M13 | hook: `PRE_PUSH_FULL=1` no longer empties the list | 1 |
| M14 | runner: `--dry-run` also asks gh | 1 |

14 mutants, 11 reddened, 3 survived (Finding 2). Each was applied by exact one-occurrence replacement (the script refuses a
count other than 1) and reverted with `git checkout` in my own clone; `git status` there was clean afterwards.

## Not checked
- Behaviour on Windows / Git-for-Windows (`gh.exe` lookup with `includeParentEnvironment: false`, the .bat stub path, awk flavour there): read, not run.
- A real wrong-repo case for Finding 1 (no second repository).
- `scripts/safe_pr_merge.sh` and the "needs it green" claim; whether CI really runs every file the sweep would select (the plan's replay of 60 merges: not repeated).
- The plan's 20 mutants (not listed in the plan, so not rerun) and the plan-review record's claims.
- The full suite, `flutter analyze` of the whole project, the pre-commit gate loop.
- gh behaviour with SSO-protected or enterprise hosts, rate limits, an expired token mid-push (all reasoned to "exit non-zero, runs").
- Whether `setup-hooks.sh` copies the new `pre-push.sh` correctly after merge (rollout step in plan section 6).

## Founder triage notes
Triaged by the session that owns the branch, 2026-12-24: all five closed as noted; nothing rejected.

## Tuning entry
- **2026-12-24** - blast-radius platform - 5 findings; 0 false_alarm; tuning: none (3 of 14 own mutants survived on env and argument details of the new gh call: when a diff adds an external-command call, add a stub that logs its environment and argv and mutate each argument).
