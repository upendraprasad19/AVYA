# Plan: the strictest tier is tested on GitHub before its review

Branch / worktree `strict-tier-ci-first`. Founder decision 2026-12-27 (chat). Blast radius **platform** (gates, merge
wrappers, CI workflow, CLAUDE.md). Execution mode (§4.12.7): **inline**, one worktree, single writer.
Type: `feat(process)`, not a bug fix. "Strict" below means blast-radius `catastrophic`, by path or by content.

## 1. Today (read at fa08c0d2f)

- `scripts/check_code_review_pass_exists.dart` (pre-commit) refuses the COMMIT of a strict staged diff without a staged
  `docs/reviews/<staged-diff-hash>-review.md` with `verdict: accepted`. So CI cannot see the code before the review, and
  §4.12.8 sends the batch to a local full suite: 77 to 116 min (logged) against 13 to 16.5 min for the last 20 green PR runs.
- `scripts/check_plan_review_record_exists.dart` runs only on a push to `main`, after the merge. `_validateRecord` checks
  that the cited bpass and Hermes files exist and are accepted; it never compares them with the merged code.
- `scripts/land_pr.dart` `_recordGate` replays that gate before merging. `scripts/safe_pr_merge.dart` does not.
- `scripts/safe_merge.sh` only WARNS about records. A raw `gh pr merge` has no hook. `main` has no required checks.
- In `2d8902114` two code commits follow the last commit that touched a review file. Nothing noticed.
- `live-integration.yml` runs with live secrets on every PR push that touches `supabase/migrations/**`,
  `supabase/functions/**` or two ledgers. All 17 strict merges since 2026-12-01 touch those paths.

## 2. The rule

The accepted code review and the accepted Hermes report of a strict landing each carry, in their frontmatter,
`reviewed_commit: <40 hex>`: the commit the reviewer's verdict covers. The landing is allowed only when nothing but
records and clean merges of main came after that commit.

For base tip `M` and PR head `H`:

1. **Tier.** Merged tree `T = git merge-tree --write-tree M H`. Paths = `M^{tree}..T` (two-dot, `--no-renames -z
   --ignore-submodules=none`). Tier = max over the registry at `M` and at `T`, plus the SECURITY DEFINER content rule read
   at `T`. Below strict: the check passes and says nothing more. A conflicted merge still has a tree: the tier is read from
   it, and only a strict one is refused. A missing registry on both sides, an unknown tier name, `merge-tree` exit above 1 or
   any git failure: refuse. `merge.renames` and `merge.directoryRenames` are pinned with `-c`.
2. **Record.** `docs/plan-reviews/<slug>.md` at `H` names the branch, has `bpass: accepted` and `hermes: accepted`, and
   cites both files; each exists at `H` with a line-anchored `verdict: accepted` and a `reviewed_commit` (frontmatter only).
3. **Binding**, for each of the two files with its own `R`:
   - `R` is a commit and an ancestor of `H`.
   - For every commit `C` in `R..H ^M` (the full walk, not first-parent):
     - one parent: each changed path is a RECORD path;
     - two parents: `merge-tree --write-tree C^1 C^2` (line 1 of its output) is compared with `C^{tree}`; each differing
       path is a RECORD path.
       A conflicted merge-tree still writes a tree (exit 1); a path resolved by hand then differs. Exit above 1: refuse;
     - zero, or three and more parents: refuse.
   - An unreviewed sibling branch merged in is covered: its own commits are in the range and are judged one by one.
     `-s ours` is covered: the tree differs from the clean merge.

**RECORD path** (one rule, no exceptions, for ordinary commits and merges alike): a regular file, tier `feature` in the
registries of BOTH `M` and `T`, that is under `docs/` or `backups/`, or ends in `.md`. Everything else counts as code,
tests and `docs/blast_radius.yaml` (platform) included.

Why this is enough: such a file can land on `main` today in a PR of its own without any review, so a stricter rule here would
protect nothing. Why not narrower: over the merges since 2026-11-20 the conflicted files are mostly records (issue boards 148,
`sot_registry.yaml` 40, `naming_conventions.md` 14), and the sync resolver fully solves only 2 of those 40 registry conflicts;
a person resolves the rest. Rounds 1 to 4 tried two lists, a resolver-equality rule and an exception for migration drafts;
each exception produced the next finding, so they are gone.

**A fix after the review** (the normal case: findings are fixed): commit the fix, have a seat read the delta
`reviewed_commit..new`, write its result into the review file, set `reviewed_commit` to the new commit. Both files need it.
**The apply commit of a migration** that moves or edits SQL is such a change too; it needs its own review file today as well.
An identical move of a draft is no exception: the reviewer compares the two files byte for byte and moves the value.
**Rebase or amend after the review** makes `R` a non-ancestor: refused, re-review or re-point the same way.

Git runs with `GIT_NO_REPLACE_OBJECTS=1`. The two files are distinct, bpass under `docs/reviews/`, Hermes under `docs/audit/`.

**Why not `computeMergeScope`:** it grades a path that equals neither side, so a file git combined cleanly from two edits
counts as new. The task asks for that merge to be allowed. Over the last 150 merges, `merge-tree` reproduced 84 exactly;
most of the listed rest differ only in `docs/` records (issue boards, registries). The few that touch `lib/` or `test/` are
the ones that must be looked at again.

**What it proves:** which code was signed off. Not that the reviewer read it well. Same trust as the hash-named file today.
A gate-input record (registry, ledger) can still change after the review, exactly as it can land alone without one.

## 3. Units, in commit order

**U1. `scripts/review_binding_lib.dart`** (pure decisions, git injected) **+ `scripts/review_binding.dart`** (CLI:
`--base <rev> --head <rev> --branch <name>`; exit 0 fine or below strict, 1 refused, 2 could not judge; the last line is
`binding: not-strict | ok | refused | unreadable`). No `check_` prefix on purpose: it needs arguments and must not enter the
pre-commit and CI gate loops. So no Gate 33 entry and no `test.yml` edit; it is still broken on purpose and tested.

**U2. The merge block.**
- `safe_pr_merge.dart`: fetch the PR's base branch and `refs/pull/<n>/head`, require the fetched head to equal the head
  whose checks were read, run the binding check in-process, combine it with the other decisions. Every failure refuses.
  A test-only `--git-dir-for-tests` seam, never forwarded by `safe_pr_merge.sh` (same rule as `--gh`). Prints the binding word.
  For a strict PR that changes a live-contract path, `Live integration tests` must be `success` on the head, not skipped.
- `check_plan_review_record_exists.dart`: the merge loop runs the same check for a strict merge with
  `M = <sha>^1`, `H = <sha>^2`, and also requires the merge commit itself to equal the clean merge outside record paths.
  It sits after the version-bump skip. The sync skip (`remoteSyncMerge` of `main`) is decided today by the commit subject,
  which the author writes; for a strict merge it now counts only when `<sha>^2` is an ancestor of the range base (content).
  Otherwise the merge is judged like any landing. This covers land_pr's replay, and reports a merge made with
  GitHub's button. (All 150 last merges ON `main` equal the clean merge; the 84 of 150 in section 2 are the last merges of any kind, mostly
  syncs of main into a branch.)
- `safe_push.sh`: `main` or `develop` may be a destination only as the plain branch argument, checked out, with its tip at
  HEAD. Names are compared as short names (`refs/heads/main` is `main`). An extra argument that holds a `:`, names either branch, or is `--all`, `--mirror` or `--branches` is refused (no
  caller uses one). For the plain form the range `<tip from ls-remote, fetched>..HEAD` is judged by the gate with a new
  `--strict-only` flag: it reports only strict landings, merged or direct, and it also runs for `develop`. A strict failure
  refuses the push and prints how to take the local merge back. This closes fast-forward and cherry-pick landings, which run
  no commit hook. `safe_push.sh` is not a hook file.
- `land_pr.dart`: outside `--ci-only`, for a strict PR with live-contract paths, the live check is an extra REQUIRED job of
  `classifyCheckRuns`: missing or queued is `pending`; skipped is red at once, with the hint to push the accepted reviews. The
  job is NOT added to `_namedJobs`, so a red live check still refuses a lower-tier PR as today. The path list is pinned to the
  `&contract` anchor of the workflow by a test.
- `safe_merge.sh`: refuses on exit 1 or 2 when the target is `main` or `develop`.
- `git_safety_hook.dart`: denies a statement that starts with `gh ... pr merge` and names the wrapper. No escape hatch.
- `isCiConfigPath` gains the two U1 files, `check_plan_review_record_exists.dart`,
  `plan_review_record_lib.dart`, `blast_radius_content_rules_lib.dart`, `version_bump_git_lib.dart`, `safe_pr_merge.dart`,
  `safe_pr_merge.sh`, `land_pr.dart`, `land_pr.sh`, `safe_push.sh`, `safe_merge.sh`: a PR that edits the judge needs `--allow-workflow-change`.

**U3. The live run waits for the review.** `live-integration.yml` gets a first job without secrets that runs the U1 CLI on a
pull request (`decide`, itself `if: github.event_name == 'pull_request'`; base = `HEAD^1` of the merge checkout, head = the
payload's head sha). `run=true` for `not-strict` and `ok`, `run=false` for `refused`. `unreadable` fails the job, for any
tier: the tier is then unknown. Today a failed checkout there is red too, and a re-run clears it. `live-tests` needs
that output on a pull request:
`if: ${{ !cancelled() && (github.event_name != 'pull_request' || (needs.decide.result == 'success' && needs.decide.outputs.run == 'true' && <today's guard>)) }}`.
A failed or silent decision never runs live. The branch name reaches the script through `env:`, never inside `run:`.
`decide` runs with `fetch-depth: 0` and has no secret. Schedule, dispatch and push are unchanged; a dispatch on the branch
also satisfies the required check, for a PR whose file list is too long for GitHub's path filter. So a draft starts no live run and is not red for a
migration that is not applied yet; the push of the accepted reviews starts one, and U2 requires it.

**U4. The commit check is relaxed** (only after U1 to U3 are in the same branch). `check_code_review_pass_exists.dart`: for a
strict diff without an accepted review, exit 0 with a NOTE when HEAD is a symbolic ref `refs/heads/<x>`, `<x>` is not
`main` or `develop`, and `git config branch.<x>.reviewFirst` is exactly `false`. Unset, `true`, unreadable, or a detached
HEAD (a rebase): blocked as today, and the message names the two choices. Read with `--local --get`. So nobody pushes a security fix by forgetting. The pre-commit loop hides the output of a passing gate, so `safe_commit.sh` prints the note after the
commit when the new commit's `Blast-radius:` trailer says catastrophic. No installed hook file changes.

**U5. The choice.** Once per strict branch: `reviewFirst false` = no open security weakness, GitHub tests first;
`reviewFirst true` = the change fixes an open weakness, and today's rule stays for that branch: local full suite, review of the staged diff, then commit and push. After that commit a second, records-only
commit adds `reviewed_commit`. The tool cannot recognise a security fix; the session chooses. Branch and PR names and the
commit message must not describe the weakness (§1).

**U6. `land_pr.sh --ci-only`** needs no code change: it reads neither the record nor the binding. A test pins that a strict
draft without a review ends `ci-green` and calls no merge, also with the live check skipped.

**U7. Texts** (each PR updates what it changes). Platform-tier texts (root CLAUDE.md, `*-detail.md`) are written BEFORE the review:
after it they count as code; update-docs says so. CLAUDE.md §4.12.3 and §4.12.8 (numbers kept), process-invariants-detail.md, hooks.md, code-review and
hermes-pass skills (new field, review after `ci-green`), `run_full_suite.sh` header, blast_radius.yaml (the U1 files are
platform; the workflow is already), gate_test_ledger.yaml, GATE_INDEX (generated), pre-commit.sh gate counts only if a gate
script pins them. Also: `supabase/migrations/CLAUDE.md` (the row on the apply commit), update-docs SKILL.md:107, the header of
blast_radius.yaml, the header of the commit gate, and the context budget (`--record`). `docs/sot_registry.yaml` LAST, after a sync: PR 704 and PR 705 edit other entries of that file.

**U8. Existing tests that change meaning.** Strict fixtures of the commit gate (`merge_scope_gate_e2e`,
`review_gate_staged_content...`, `review_gate_hash_raw_bytes`, the `blast_radius_*` tests that run it) keep today's
expectations because `reviewFirst` is unset there; this is the first thing to run after U4. `plan_review_record_gate_e2e` and
`gate_input_family_e2e` strict controls gain `reviewed_commit`. `safe_pr_merge_e2e` and `land_pr_e2e` get a real local
remote. `ci_integration_job_on_pr_test` pins the new `if:`. No expectation is loosened.

## 4. Tests (each red when its protection is removed)

Real git repositories in temp folders, control variables scrubbed (`runSpawn`), fake `gh`.

| # | Case | Expected |
|---|---|---|
| 1 | strict, no review, feature branch | commit passes with note; `safe_pr_merge` and the `land_pr` replay refuse (PR A: the commit is made without the hook) |
| 2 | accepted reviews, then one code line | refused |
| 3 | accepted reviews, then a clean merge of main, both sides editing one strict file | allowed |
| 4 | same, with a hand-made conflict resolution in strict code | refused |
| 5 | bpass bound, Hermes missing / not accepted / without `reviewed_commit` | refused |
| 6 | SECURITY DEFINER in a plainly named migration | as 1 and 2 |
| 7 | direct strict commit on `main`, on `develop`, detached, even with `reviewFirst false`; `x/main` is a feature branch; linked worktree | blocked / relaxed |
| 8 | account and platform PR | the check ran and said `not-strict`; merged as today |
| 9 | unreviewed sibling branch merged after the review | refused |
| 10 | `-s ours` merge of main | refused |
| 11 | rename out of a strict path; registry relaxed in the same PR | still strict |
| 12 | accepted reviews, then only records, also `sot_registry.yaml`; a merge whose registry conflict was resolved by hand | allowed |
| 12a | after the reviews: `docs/blast_radius.yaml`, a platform `.md`, a test file | refused |
| 12b | apply commit that moves a draft into `supabase/migrations/`, unchanged or edited, value not moved | refused |
| 12b2 | a record path turned into a symlink or a gitlink; a record path the PR itself lowered to `feature` | refused |
| 12c | fix after the review, then `reviewed_commit` moved in both files / in one only | allowed / refused |
| 13 | git failure, unrelated histories, missing registry, short or unknown `reviewed_commit`, `R` rebased away | refused |
| 13b | branch behind main, main changed a strict file | judged on the merged tree |
| 13c | local merge of an unbound strict branch whose subject reads like a sync of main | refused, in CI mode and `--strict-only` |
| 13e | real sync merge of main that carries strict code | passes, in CI mode and `--strict-only` |
| 13d | account branch with a conflict in `safe_merge.sh` | as today |
| 14 | `reviewFirst` true, unset, garbage; branch names with slash and dot | blocked as today / key found |
| 15 | `safe_merge.sh` with an unbound strict branch | refused, main unchanged |
| 16 | strict PR with backend paths, live job skipped / missing; account PR with a red live job | refused |
| 16b | `land_pr`: live check missing or queued after all else is green | keeps waiting |
| 17 | live workflow shape: decision job has no secret; only a pull request can skip; a failed decision never runs live | pinned with broken copies |
| 18 | raw `gh pr merge` denied; the words inside a commit message are not | pinned |

PR A carries every row except 7, 14, 17 and the commit half of 1 and 6, which come with PR B.

Then the breaks run on GitHub (`remote_mutants.sh`), since there will be more than five.

| 19 | criss-cross, `-X theirs`, octopus after the review; revert of a main commit | judged by content: refused when code differs |
| 20 | `safe_push.sh` of an unbound strict range to `main`, by fast-forward, `HEAD:main`, `+x:main`, `refs/heads/main`, `--all` | refused; plain account push unchanged |

## 5. Order and transition

- **Two PRs** (three review rounds each found new material points; §4.12.1 says ship the smallest converged piece):
  **PR A = U1 + U2 with their tests and texts**, on this branch. It only adds refusals; the commit check stays as it is, so
  it is safe alone. **PR B = U3 to U7**, on its own branch, only after PR A is on `main`, with its own plan review and record.
- Between the two, a strict branch keeps today's order (local suite, review, commit) and adds `reviewed_commit` in a second,
  records-only commit. The live run is not skipped by anything in PR A, so U2's live requirement is met as today.
- A strict branch already in progress needs `reviewed_commit` in its two review files once it syncs. Land after
  `summary-no-guess`, or ask the founder. All sessions are told.
- An old worktree has the old commit check AND the old wrapper: it cannot create an unreviewed strict commit, but its
  `safe_pr_merge.sh` could merge another branch's PR without the block. The gate on `main` then goes red. Rule text: merge
  only from the branch's own, synced worktree.

## 6. Stated limits

- GitHub's merge button and `gh api` can still merge; the gate on `main` reports it afterwards. A required status check
  would close this, but it would also hold every other PR to a job that does not exist for it today.
- The push of the accepted reviews starts a second CI run, as any push does.
- git 2.38 or newer is needed (VPS 2.43); an older git refuses.

- The live decision runs the PR's own script and a hand-started run skips it. It saves live runs; it is no security boundary
  against someone with push rights, who can edit the workflow today as well.
- A strict branch that conflicts with main is refused by `safe_merge.sh`: sync it in its own worktree first.
- A merged branch that is kept and reused keeps its `reviewFirst`; deleting the branch deletes the value.
- After a merge by GitHub's button the red gate on `main` also stops `/build-apk --from-green`.

## 7. Review rounds

- **Round 1 (`harden`, no P0).** Folded: CLI renamed so no gate loop runs it (F1); existing tests listed (F2, U8); exact `if:`
  (F3); two path lists instead of one (F4, F9); procedure for fixes and apply commits (F5); `safe_push.sh` to main (F6); the
  choice is mandatory (F7); land_pr waits for the live check (F8); directories and distinct files (F10); replace objects,
  branch name through `env:`, rebase wording (F11); more texts (F12). Not taken: an append-only `reviewed_commit` (a fix after
  the review must move it) and a separate content marker for the note (`blast_radius_from_diff.dart:159` already applies the
  SECURITY DEFINER rule).
- **Round 2 (`harden`, no P0, one P1).** Folded: the subject-based sync skip (P1-1); refspec forms and stale base of
  `safe_push.sh` (P2-1); conflict on a lower tier (P2-2); size ledger and draft location (P2-3); `decide` event, base and head
  (P2-4); the judges as CI configuration (P2-5); schema snapshot tied to the ledger (P2-6); P3-1 to P3-7 as text or tests.
  Not taken: `sot_registry.yaml` and `naming_conventions.md` as missing from MERGE-RECORD; both are in `kResolvableFiles`.
- **Round 3 (`harden`, no P0, no P1; the reviewer of round 2 on the folds).** Closed: P1-1, P2-1, P2-2, P2-4, P3-2. It
  confirmed the point not taken. Folded: a merge commit may carry a record edit only where git had a conflict, and resolver
  files must equal the resolver's result (P2-A); identical move of a migration draft (P2-B); P3-A to P3-C. Split into PR A
  and PR B.
- **Round 4 (`harden`, PR A only: one P2, no P0 or P1).** PR A is safe alone and depends on nothing in PR B. The P2 was again in
  an exception (a draft already on `main`, never reviewed, moved by an otherwise bound PR). Measured the resolver-equality rule
  the round could not finish: 2 of 40. Both exceptions and both lists replaced by the one RECORD rule; tests split per PR.
- **Round 5 (`converged`, PR A).** No P0 to P2. Folded: the wording points; the CLI uses the first-match tier function of the
  gate itself, moved to a shared library, not a new copy.
